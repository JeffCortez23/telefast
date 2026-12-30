use std::sync::Arc;
use std::time::Duration;

use base64::Engine as _;
use base64::engine::general_purpose::URL_SAFE_NO_PAD;
use grammers_client::client::PasswordToken;
use grammers_client::{InvocationError, SignInError};
use grammers_session::Session;
use grammers_session::types::{PeerInfo, UpdateState, UpdatesState};
use grammers_tl_types as tl;
use tokio::sync::watch;

use crate::backend::{BackendState, on_authorized};
use crate::model::{AuthState, BackendEvent};

/// Spawn the QR login loop (`auth.exportLoginToken`) with full handling of:
/// - `LoginToken::MigrateTo` (DC migration error 303 + `auth.importLoginToken`)
/// - `SESSION_PASSWORD_NEEDED` (2FA SRP password flow)
/// - Automatic token refresh on expiration
pub fn spawn_qr_login(state: Arc<BackendState>) {
    tokio::spawn(async move {
        state.cancel_qr().await;
        let (cancel_tx, mut cancel_rx) = watch::channel(false);
        *state.qr_cancel.lock().await = Some(cancel_tx);

        state
            .events
            .send(BackendEvent::AuthStateChanged(AuthState::Connecting));

        loop {
            if *cancel_rx.borrow() {
                return;
            }

            let req = tl::functions::auth::ExportLoginToken {
                api_id: state.config.api_id,
                api_hash: state.config.api_hash.clone(),
                except_ids: Vec::new(),
            };

            let res = state.client.invoke(&req).await;
            match res {
                Ok(tl::enums::auth::LoginToken::Token(tok)) => {
                    let b64 = URL_SAFE_NO_PAD.encode(&tok.token);
                    let url = format!("tg://login?token={b64}");
                    state
                        .events
                        .send(BackendEvent::AuthStateChanged(AuthState::QrReady {
                            url,
                            expires_at: i64::from(tok.expires),
                        }));

                    // Wait ~2s before checking login status again, or abort immediately if cancelled.
                    tokio::select! {
                        _ = tokio::time::sleep(Duration::from_secs(2)) => {}
                        _ = cancel_rx.changed() => {
                            if *cancel_rx.borrow() {
                                return;
                            }
                        }
                    }
                }
                Ok(tl::enums::auth::LoginToken::MigrateTo(mig)) => {
                    tracing::info!("QR login requires DC migration to DC {}", mig.dc_id);
                    state
                        .events
                        .send(BackendEvent::AuthStateChanged(AuthState::QrMigrating));

                    match complete_qr_dc_migration(&state, mig.dc_id, mig.token).await {
                        Ok(MigrationOutcome::Authorized) => {
                            on_authorized(state).await;
                            return;
                        }
                        Ok(MigrationOutcome::Needs2Fa) => {
                            return;
                        }
                        Ok(MigrationOutcome::Retry) => {
                            tokio::time::sleep(Duration::from_millis(500)).await;
                        }
                        Err(err) => {
                            tracing::warn!("QR DC migration failed: {err}");
                            state.toast(format!("QR DC migration failed: {err}"), true);
                            tokio::time::sleep(Duration::from_secs(2)).await;
                        }
                    }
                }
                Ok(tl::enums::auth::LoginToken::Success(success)) => {
                    if let Err(err) = finish_raw_authorization(&state, success.authorization).await
                    {
                        tracing::warn!("Failed to finalize QR login: {err}");
                    }
                    on_authorized(state).await;
                    return;
                }
                Err(err) if err.is("SESSION_PASSWORD_NEEDED") => {
                    if transition_to_2fa(&state).await {
                        return;
                    }
                    tokio::time::sleep(Duration::from_secs(2)).await;
                }
                Err(InvocationError::Rpc(err)) if err.code == 303 => {
                    if let Some(new_dc) = err.value {
                        let new_dc = new_dc as i32;
                        tracing::info!("ExportLoginToken redirected to DC {new_dc}");
                        switch_home_dc(&state, new_dc).await;
                    }
                }
                Err(err) => {
                    tracing::warn!("ExportLoginToken error: {err}");
                    state.toast(format!("QR login error: {err}"), true);
                    tokio::select! {
                        _ = tokio::time::sleep(Duration::from_secs(3)) => {}
                        _ = cancel_rx.changed() => {
                            if *cancel_rx.borrow() {
                                return;
                            }
                        }
                    }
                }
            }
        }
    });
}

enum MigrationOutcome {
    Authorized,
    Needs2Fa,
    Retry,
}

async fn switch_home_dc(state: &BackendState, new_dc: i32) {
    if let Ok(old_dc) = state.session.home_dc_id()
        && old_dc != new_dc
    {
        state.sender_handle.disconnect_from_dc(old_dc);
    }
    if let Err(err) = state.session.set_home_dc_id(new_dc).await {
        tracing::warn!("Failed to persist new home DC {new_dc}: {err}");
    }
}

async fn complete_qr_dc_migration(
    state: &BackendState,
    target_dc: i32,
    token: Vec<u8>,
) -> Result<MigrationOutcome, InvocationError> {
    switch_home_dc(state, target_dc).await;

    let import_req = tl::functions::auth::ImportLoginToken { token };
    match state.client.invoke_in_dc(target_dc, &import_req).await {
        Ok(tl::enums::auth::LoginToken::Success(success)) => {
            let _ = finish_raw_authorization(state, success.authorization).await;
            Ok(MigrationOutcome::Authorized)
        }
        Ok(tl::enums::auth::LoginToken::MigrateTo(next)) => {
            tracing::info!("Chained QR DC migration to DC {}", next.dc_id);
            switch_home_dc(state, next.dc_id).await;
            let retry = state
                .client
                .invoke_in_dc(
                    next.dc_id,
                    &tl::functions::auth::ImportLoginToken { token: next.token },
                )
                .await;
            match retry {
                Ok(tl::enums::auth::LoginToken::Success(s)) => {
                    let _ = finish_raw_authorization(state, s.authorization).await;
                    Ok(MigrationOutcome::Authorized)
                }
                Err(err) if err.is("SESSION_PASSWORD_NEEDED") => {
                    if transition_to_2fa(state).await {
                        Ok(MigrationOutcome::Needs2Fa)
                    } else {
                        Ok(MigrationOutcome::Retry)
                    }
                }
                Ok(_) => Ok(MigrationOutcome::Retry),
                Err(err) => Err(err),
            }
        }
        Ok(tl::enums::auth::LoginToken::Token(_)) => Ok(MigrationOutcome::Retry),
        Err(err) if err.is("SESSION_PASSWORD_NEEDED") => {
            if transition_to_2fa(state).await {
                Ok(MigrationOutcome::Needs2Fa)
            } else {
                Ok(MigrationOutcome::Retry)
            }
        }
        Err(err) => Err(err),
    }
}

/// Fetch SRP 2FA parameters via `account.getPassword`, store `PasswordToken`,
/// and prompt the user for their 2FA password with the hint.
async fn transition_to_2fa(state: &BackendState) -> bool {
    match state
        .client
        .invoke(&tl::functions::account::GetPassword {})
        .await
    {
        Ok(raw_pw) => {
            let pw: tl::types::account::Password = raw_pw.into();
            let hint = pw.hint.clone();
            let token = PasswordToken::new(pw);
            *state.password_token.lock().await = Some(token);
            state
                .events
                .send(BackendEvent::AuthStateChanged(AuthState::PasswordInput {
                    hint,
                }));
            true
        }
        Err(err) => {
            tracing::warn!("account.getPassword failed: {err}");
            state.toast(format!("Failed to load 2FA parameters: {err}"), true);
            false
        }
    }
}

/// Cache self peer & update state after raw `auth.Authorization` (from QR login).
async fn finish_raw_authorization(
    state: &BackendState,
    auth: tl::enums::auth::Authorization,
) -> Result<(), InvocationError> {
    if let tl::enums::auth::Authorization::Authorization(a) = auth {
        if let tl::enums::User::User(u) = a.user {
            let _ = state
                .session
                .cache_peer(PeerInfo::User {
                    id: u.id,
                    auth: u
                        .access_hash
                        .map(grammers_session::types::PeerAuth::from_hash),
                    bot: Some(u.bot),
                    is_self: Some(true),
                })
                .await;
        }
        if let Ok(tl::enums::updates::State::State(st)) = state
            .client
            .invoke(&tl::functions::updates::GetState {})
            .await
        {
            let _ = state
                .session
                .set_update_state(UpdateState::All(UpdatesState {
                    pts: st.pts,
                    qts: st.qts,
                    date: st.date,
                    seq: st.seq,
                    channels: Vec::new(),
                }))
                .await;
        }
    }
    Ok(())
}

/// Request an SMS / in-app Telegram verification code for `phone`.
pub async fn request_phone_code(state: Arc<BackendState>, phone: String) {
    state.cancel_qr().await;
    let trimmed = phone.trim().to_owned();
    if trimmed.is_empty() {
        state.toast("Please enter your phone number with country code", true);
        return;
    }

    match state
        .client
        .request_login_code(&trimmed, &state.config.api_hash)
        .await
    {
        Ok(token) => {
            *state.phone_token.lock().await = Some(token);
            state
                .events
                .send(BackendEvent::AuthStateChanged(AuthState::CodeInput {
                    phone: trimmed,
                }));
            state.toast("Verification code sent to your Telegram app", false);
        }
        Err(err) => {
            tracing::warn!("request_login_code failed: {err}");
            state.toast(format!("Could not send code: {err}"), true);
        }
    }
}

/// Submit verification code received via Telegram / SMS.
pub async fn submit_phone_code(state: Arc<BackendState>, code: String) {
    let trimmed = code.trim().to_owned();
    if trimmed.is_empty() {
        state.toast("Enter the verification code", true);
        return;
    }

    let token_guard = state.phone_token.lock().await;
    let Some(token) = token_guard.as_ref() else {
        state.toast("Login session expired. Request a new code.", true);
        state
            .events
            .send(BackendEvent::AuthStateChanged(AuthState::PhoneInput));
        return;
    };

    let result = state.client.sign_in(token, &trimmed).await;
    drop(token_guard);

    match result {
        Ok(_user) => {
            *state.phone_token.lock().await = None;
            on_authorized(state).await;
        }
        Err(SignInError::PasswordRequired(pw_token)) => {
            *state.phone_token.lock().await = None;
            let hint = pw_token.hint().map(str::to_owned);
            *state.password_token.lock().await = Some(pw_token);
            state
                .events
                .send(BackendEvent::AuthStateChanged(AuthState::PasswordInput {
                    hint,
                }));
        }
        Err(SignInError::InvalidCode) => {
            state.toast("Invalid verification code. Please try again.", true);
        }
        Err(SignInError::SignUpRequired) => {
            state.toast(
                "Account not registered. Sign up using an official Telegram mobile app first.",
                true,
            );
        }
        Err(err) => {
            tracing::warn!("sign_in failed: {err}");
            state.toast(format!("Sign-in failed: {err}"), true);
        }
    }
}

/// Submit 2FA cloud password (works for both QR and phone logins).
pub async fn submit_2fa_password(state: Arc<BackendState>, password: String) {
    let Some(pw_token) = state.password_token.lock().await.take() else {
        state.toast("2FA session expired. Please restart sign-in.", true);
        spawn_qr_login(state);
        return;
    };

    match state
        .client
        .check_password(pw_token, password.as_bytes())
        .await
    {
        Ok(_user) => {
            on_authorized(state).await;
        }
        Err(SignInError::InvalidPassword(retry_token)) => {
            *state.password_token.lock().await = Some(retry_token);
            state.toast("Incorrect 2FA password. Please try again.", true);
        }
        Err(err) => {
            tracing::warn!("check_password failed: {err}");
            state.toast(format!("2FA verification failed: {err}"), true);
        }
    }
}
