use std::path::Path;

use serde::{Deserialize, Serialize};

use crate::model::{AccountInfo, AccountSlot};
use crate::paths::AppPaths;

/// On-disk registry of configured TeleFast account slots (`data_dir/accounts.json`).
///
/// Slot `0` always maps to the root `telefast.session` and `archive.db` so existing
/// single-account installs upgrade to multi-account seamlessly with zero data loss.
#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct AccountsStore {
    pub active_slot_id: u32,
    pub slots: Vec<AccountSlot>,
}

impl Default for AccountsStore {
    fn default() -> Self {
        Self {
            active_slot_id: 0,
            slots: vec![AccountSlot {
                slot_id: 0,
                user_id: 0,
                name: "Primary Account".to_owned(),
                username: None,
                phone: None,
                avatar_path: None,
                active: true,
            }],
        }
    }
}

impl AccountsStore {
    /// Load from disk or create a default single-slot store pointing to slot `0`.
    #[must_use]
    pub fn load(paths: &AppPaths) -> Self {
        let file = paths.accounts_file();
        if let Ok(raw) = std::fs::read_to_string(&file)
            && let Ok(mut parsed) = serde_json::from_str::<Self>(&raw)
            && !parsed.slots.is_empty()
        {
            parsed.normalize(paths);
            return parsed;
        }
        let mut def = Self::default();
        def.normalize(paths);
        let _ = def.save(paths);
        def
    }

    /// Persist atomically to `accounts.json`.
    pub fn save(&self, paths: &AppPaths) -> std::io::Result<()> {
        let file = paths.accounts_file();
        if let Some(parent) = file.parent() {
            std::fs::create_dir_all(parent)?;
        }
        let tmp = file.with_extension("json.part");
        let body = serde_json::to_string_pretty(self).unwrap_or_else(|_| "{}".to_owned());
        std::fs::write(&tmp, body)?;
        if std::fs::rename(&tmp, &file).is_err() {
            let _ = std::fs::copy(&tmp, &file);
            let _ = std::fs::remove_file(&tmp);
        }
        Ok(())
    }

    /// Ensure `active_slot_id` matches an existing slot and refresh avatar file existence.
    pub fn normalize(&mut self, paths: &AppPaths) {
        if !self.slots.iter().any(|s| s.slot_id == self.active_slot_id) {
            self.active_slot_id = self.slots.first().map_or(0, |s| s.slot_id);
        }
        for slot in &mut self.slots {
            slot.active = slot.slot_id == self.active_slot_id;
            if slot.user_id != 0 {
                let av = paths.avatar_path(slot.user_id);
                slot.avatar_path = av.exists().then_some(av);
            }
        }
    }

    /// Update metadata for the active slot once MTProto authorizes `AccountInfo`.
    pub fn update_active_info(&mut self, info: &AccountInfo, paths: &AppPaths) {
        let active_id = self.active_slot_id;
        if let Some(slot) = self.slots.iter_mut().find(|s| s.slot_id == active_id) {
            slot.user_id = info.id;
            slot.name = info.display_name();
            slot.username = info.username.clone();
            slot.phone = info.phone.clone();
            slot.avatar_path = info
                .avatar_path
                .clone()
                .or_else(|| {
                    let av = paths.avatar_path(info.id);
                    av.exists().then_some(av)
                });
            slot.active = true;
        }
        self.normalize(paths);
        let _ = self.save(paths);
    }

    /// Allocate and activate a new empty slot for signing into an additional Telegram account.
    pub fn add_slot(&mut self, paths: &AppPaths) -> u32 {
        // Reuse an empty unauthorized auxiliary slot if one already exists.
        if let Some(existing) = self
            .slots
            .iter()
            .find(|s| s.slot_id != 0 && s.user_id == 0)
            .map(|s| s.slot_id)
        {
            self.active_slot_id = existing;
            self.normalize(paths);
            let _ = self.save(paths);
            return existing;
        }

        let next_id = self
            .slots
            .iter()
            .map(|s| s.slot_id)
            .max()
            .unwrap_or(0)
            .saturating_add(1);
        let acc_dir = paths.account_dir(next_id);
        let _ = std::fs::create_dir_all(&acc_dir);

        self.slots.push(AccountSlot {
            slot_id: next_id,
            user_id: 0,
            name: format!("Account {}", self.slots.len() + 1),
            username: None,
            phone: None,
            avatar_path: None,
            active: true,
        });
        self.active_slot_id = next_id;
        self.normalize(paths);
        let _ = self.save(paths);
        next_id
    }

    /// Switch the active slot if `slot_id` exists. Returns `true` if changed.
    pub fn switch_to(&mut self, slot_id: u32, paths: &AppPaths) -> bool {
        if self.active_slot_id == slot_id {
            return false;
        }
        if !self.slots.iter().any(|s| s.slot_id == slot_id) {
            return false;
        }
        self.active_slot_id = slot_id;
        self.normalize(paths);
        let _ = self.save(paths);
        true
    }

    /// Remove an account slot and delete its local session/archive files.
    /// Guarantees at least one slot remains. Returns `(removed, switched_active)`.
    pub fn remove_slot(&mut self, slot_id: u32, paths: &AppPaths) -> (bool, bool) {
        if self.slots.len() <= 1 {
            return (false, false);
        }
        let Some(pos) = self.slots.iter().position(|s| s.slot_id == slot_id) else {
            return (false, false);
        };
        self.slots.remove(pos);
        if slot_id == 0 {
            remove_if_exists(&paths.session_file_for(0));
            remove_if_exists(&paths.archive_db_for(0));
        } else {
            let _ = std::fs::remove_dir_all(paths.account_dir(slot_id));
        }
        let was_active = self.active_slot_id == slot_id;
        if was_active {
            self.active_slot_id = self.slots.first().map_or(0, |s| s.slot_id);
        }
        self.normalize(paths);
        let _ = self.save(paths);
        (true, was_active)
    }
}

fn remove_if_exists(path: &Path) {
    if path.exists() {
        let _ = std::fs::remove_file(path);
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn accounts_store_lifecycle_add_switch_remove() {
        let tmp = std::env::temp_dir().join(format!(
            "telefast_acc_test_{}",
            jiff::Timestamp::now().as_nanosecond()
        ));
        let paths = AppPaths::from_roots(
            tmp.join("cfg"),
            tmp.join("data"),
            tmp.join("cache"),
            tmp.join("dl"),
        );
        paths.ensure_dirs().expect("ensure dirs");

        let mut store = AccountsStore::load(&paths);
        assert_eq!(store.active_slot_id, 0);
        assert_eq!(store.slots.len(), 1);

        let info0 = AccountInfo {
            id: 1001,
            first_name: "Alice".to_owned(),
            last_name: String::new(),
            username: Some("alice".to_owned()),
            phone: None,
            avatar_path: None,
        };
        store.update_active_info(&info0, &paths);

        let slot1 = store.add_slot(&paths);
        assert_eq!(slot1, 1);
        assert_eq!(store.active_slot_id, 1);
        assert_eq!(store.slots.len(), 2);

        assert!(store.switch_to(0, &paths));
        assert_eq!(store.active_slot_id, 0);

        let (removed, switched) = store.remove_slot(1, &paths);
        assert!(removed);
        assert!(!switched);
        assert_eq!(store.slots.len(), 1);

        let _ = std::fs::remove_dir_all(&tmp);
    }
}
