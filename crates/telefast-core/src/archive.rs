use std::path::Path;

use anyhow::{Context, Result};
use libsql::{Builder, Connection, Database, params};
use tokio::sync::Mutex;

use crate::backend::sync_state::SyncState;
use crate::model::{AccountInfo, ChatFolder, ChatMessage, DialogSummary, UserSettings, WarmBootData};

const KEY_SETTINGS: &str = "user_settings";
const KEY_ACCOUNT: &str = "account_info";
const KEY_SYNC_STATE: &str = "sync_state";
const ARCHIVE_SCHEMA_VERSION: i64 = 2;

/// Local SQLite WAL persistence layer powered by `libsql`.
///
/// Enables instant `<1ms` WarmBoot startup and `<1ms` chat switching before any
/// MTProto network round-trip completes.
pub struct Archive {
    _db: Database,
    conn: Mutex<Connection>,
    /// Dedicated SQLite WAL reader connection so `<1ms` chat switching (`load_messages`)
    /// never blocks behind background `upsert_dialogs` / `upsert_messages` write transactions.
    read_conn: Mutex<Connection>,
}

impl Archive {
    /// Open or create the SQLite WAL archive at `path`.
    pub async fn open(path: &Path) -> Result<Self> {
        if let Some(parent) = path.parent() {
            std::fs::create_dir_all(parent).with_context(|| {
                format!("Failed to create archive parent dir {}", parent.display())
            })?;
        }
        let db = Builder::new_local(path)
            .build()
            .await
            .with_context(|| format!("Failed to open archive database {}", path.display()))?;
        let conn = db
            .connect()
            .context("Failed to connect to archive database")?;

        // Enable WAL mode for concurrent reads and fast non-blocking writes.
        let _ = conn.query("PRAGMA journal_mode = WAL;", ()).await;
        let _ = conn.execute("PRAGMA synchronous = NORMAL;", ()).await;
        let _ = conn.execute("PRAGMA temp_store = MEMORY;", ()).await;
        let _ = conn.execute("PRAGMA busy_timeout = 5000;", ()).await;

        let current_version: i64 = {
            let mut rows = conn.query("PRAGMA user_version;", ()).await?;
            match rows.next().await? {
                Some(row) => row.get::<i64>(0).unwrap_or(0),
                None => 0,
            }
        };

        if current_version != ARCHIVE_SCHEMA_VERSION {
            tracing::info!(
                "Migrating local archive.db schema from v{current_version} to v{ARCHIVE_SCHEMA_VERSION}"
            );
            let tx = conn.transaction().await?;
            tx.execute("DROP TABLE IF EXISTS messages", ()).await?;
            tx.execute("DROP TABLE IF EXISTS dialogs", ()).await?;
            tx.execute("DROP TABLE IF EXISTS folders", ()).await?;
            tx.execute("DROP TABLE IF EXISTS settings", ()).await?;
            tx.commit().await?;
        }

        conn.execute(
            "CREATE TABLE IF NOT EXISTS dialogs (
                peer_id INTEGER PRIMARY KEY,
                pinned INTEGER NOT NULL DEFAULT 0,
                sort_ts INTEGER NOT NULL DEFAULT 0,
                json TEXT NOT NULL
            )",
            (),
        )
        .await?;

        conn.execute(
            "CREATE TABLE IF NOT EXISTS folders (
                id INTEGER PRIMARY KEY,
                position INTEGER NOT NULL,
                json TEXT NOT NULL
            )",
            (),
        )
        .await?;

        conn.execute(
            "CREATE TABLE IF NOT EXISTS messages (
                chat_id INTEGER NOT NULL,
                msg_id INTEGER NOT NULL,
                topic_id INTEGER,
                date INTEGER NOT NULL,
                json TEXT NOT NULL,
                PRIMARY KEY (chat_id, msg_id)
            )",
            (),
        )
        .await?;

        conn.execute(
            "CREATE INDEX IF NOT EXISTS idx_messages_chat_date
             ON messages (chat_id, date DESC, msg_id DESC)",
            (),
        )
        .await?;

        conn.execute(
            "CREATE INDEX IF NOT EXISTS idx_messages_chat_topic_date
             ON messages (chat_id, topic_id, date DESC, msg_id DESC)",
            (),
        )
        .await?;

        conn.execute(
            "CREATE TABLE IF NOT EXISTS settings (
                key TEXT PRIMARY KEY,
                value TEXT NOT NULL
            )",
            (),
        )
        .await?;

        if current_version != ARCHIVE_SCHEMA_VERSION {
            conn.execute(
                &format!("PRAGMA user_version = {ARCHIVE_SCHEMA_VERSION};"),
                (),
            )
            .await?;
        }

        let read_conn = db
            .connect()
            .context("Failed to open reader connection to archive database")?;
        let _ = read_conn.execute("PRAGMA temp_store = MEMORY;", ()).await;
        let _ = read_conn.execute("PRAGMA busy_timeout = 5000;", ()).await;

        Ok(Self {
            _db: db,
            conn: Mutex::new(conn),
            read_conn: Mutex::new(read_conn),
        })
    }

    /// Query the active SQLite journal mode (used in tests and diagnostics).
    #[cfg(test)]
    pub async fn journal_mode(&self) -> Result<String> {
        let conn = self.conn.lock().await;
        let mut rows = conn.query("PRAGMA journal_mode;", ()).await?;
        if let Some(row) = rows.next().await? {
            return Ok(row.get::<String>(0)?);
        }
        Ok(String::new())
    }

    /// Read cached account, dialogs, folders, and settings for instant startup.
    pub async fn load_warm_boot(&self) -> Result<WarmBootData> {
        let conn = self.read_conn.lock().await;

        let settings = load_kv_locked::<UserSettings>(&conn, KEY_SETTINGS)
            .await
            .unwrap_or_default();
        let account = load_kv_locked::<AccountInfo>(&conn, KEY_ACCOUNT).await;

        let mut dialogs = Vec::new();
        let mut rows = conn
            .query(
                "SELECT json FROM dialogs ORDER BY pinned DESC, sort_ts DESC",
                (),
            )
            .await?;
        while let Some(row) = rows.next().await? {
            if let Ok(raw) = row.get::<String>(0)
                && let Ok(dialog) = serde_json::from_str::<DialogSummary>(&raw)
            {
                dialogs.push(dialog);
            }
        }

        let mut folders = Vec::new();
        let mut rows = conn
            .query("SELECT json FROM folders ORDER BY position ASC", ())
            .await?;
        while let Some(row) = rows.next().await? {
            if let Ok(raw) = row.get::<String>(0)
                && let Ok(folder) = serde_json::from_str::<ChatFolder>(&raw)
            {
                folders.push(folder);
            }
        }

        Ok(WarmBootData {
            account,
            dialogs,
            folders,
            settings,
        })
    }

    /// Batch upsert dialogs inside a single SQLite transaction.
    pub async fn upsert_dialogs(&self, dialogs: &[DialogSummary]) -> Result<()> {
        if dialogs.is_empty() {
            return Ok(());
        }
        let conn = self.conn.lock().await;
        let tx = conn.transaction().await?;
        for dialog in dialogs {
            let json = serde_json::to_string(dialog)?;
            tx.execute(
                "INSERT INTO dialogs (peer_id, pinned, sort_ts, json)
                 VALUES (?1, ?2, ?3, ?4)
                 ON CONFLICT(peer_id) DO UPDATE SET
                   pinned = excluded.pinned,
                   sort_ts = excluded.sort_ts,
                   json = excluded.json",
                params![
                    dialog.peer_id,
                    i64::from(dialog.pinned),
                    dialog.last_message_date,
                    json
                ],
            )
            .await?;
        }
        tx.commit().await?;
        Ok(())
    }

    /// Load the persisted MTProto delta-sync cursor (`pts`, `qts`, `date`, `seq`).
    pub async fn load_sync_state(&self) -> Result<SyncState> {
        let conn = self.read_conn.lock().await;
        Ok(load_kv_locked::<SyncState>(&conn, KEY_SYNC_STATE)
            .await
            .unwrap_or_default())
    }

    /// Persist the MTProto delta-sync cursor (`pts`, `qts`, `date`, `seq`).
    pub async fn save_sync_state(&self, sync: &SyncState) -> Result<()> {
        let json = serde_json::to_string(sync)?;
        let conn = self.conn.lock().await;
        conn.execute(
            "INSERT INTO settings (key, value) VALUES (?1, ?2)
             ON CONFLICT(key) DO UPDATE SET value = excluded.value",
            params![KEY_SYNC_STATE, json],
        )
        .await?;
        Ok(())
    }

    /// Replace all cached folders cleanly inside a single transaction.
    pub async fn replace_folders(&self, folders: &[ChatFolder]) -> Result<()> {
        let conn = self.conn.lock().await;
        let tx = conn.transaction().await?;
        tx.execute("DELETE FROM folders", ()).await?;
        for (idx, folder) in folders.iter().enumerate() {
            let json = serde_json::to_string(folder)?;
            tx.execute(
                "INSERT INTO folders (id, position, json) VALUES (?1, ?2, ?3)",
                params![folder.id, idx as i64, json],
            )
            .await?;
        }
        tx.commit().await?;
        Ok(())
    }

    /// Load recent messages for a chat (or specific forum topic), ordered chronologically (oldest -> newest).
    pub async fn load_messages(
        &self,
        chat_id: i64,
        topic_id: Option<i32>,
        limit: usize,
    ) -> Result<Vec<ChatMessage>> {
        let conn = self.read_conn.lock().await;
        let mut rows = if let Some(tid) = topic_id {
            conn.query(
                "SELECT json FROM messages
                 WHERE chat_id = ?1 AND topic_id = ?2
                 ORDER BY date DESC, msg_id DESC
                 LIMIT ?3",
                params![chat_id, tid, limit as i64],
            )
            .await?
        } else {
            conn.query(
                "SELECT json FROM messages
                 WHERE chat_id = ?1
                 ORDER BY date DESC, msg_id DESC
                 LIMIT ?2",
                params![chat_id, limit as i64],
            )
            .await?
        };

        let mut msgs = Vec::new();
        while let Some(row) = rows.next().await? {
            if let Ok(raw) = row.get::<String>(0)
                && let Ok(msg) = serde_json::from_str::<ChatMessage>(&raw)
            {
                msgs.push(msg);
            }
        }
        msgs.reverse();
        Ok(msgs)
    }

    /// Batch upsert messages inside a single transaction.
    pub async fn upsert_messages(&self, messages: &[ChatMessage]) -> Result<()> {
        if messages.is_empty() {
            return Ok(());
        }
        let conn = self.conn.lock().await;
        let tx = conn.transaction().await?;
        for msg in messages {
            let json = serde_json::to_string(msg)?;
            tx.execute(
                "INSERT INTO messages (chat_id, msg_id, topic_id, date, json)
                 VALUES (?1, ?2, ?3, ?4, ?5)
                 ON CONFLICT(chat_id, msg_id) DO UPDATE SET
                   topic_id = COALESCE(excluded.topic_id, messages.topic_id),
                   date = excluded.date,
                   json = excluded.json",
                params![msg.chat_id, msg.id, msg.topic_id, msg.date, json],
            )
            .await?;
        }
        tx.commit().await?;
        Ok(())
    }

    /// Delete messages by ID (either scoped to a channel/chat or across chats for private dialogs).
    pub async fn delete_messages(&self, chat_id: Option<i64>, msg_ids: &[i32]) -> Result<()> {
        if msg_ids.is_empty() {
            return Ok(());
        }
        let conn = self.conn.lock().await;
        let tx = conn.transaction().await?;
        for &msg_id in msg_ids {
            if let Some(cid) = chat_id {
                tx.execute(
                    "DELETE FROM messages WHERE chat_id = ?1 AND msg_id = ?2",
                    params![cid, msg_id],
                )
                .await?;
            } else {
                tx.execute("DELETE FROM messages WHERE msg_id = ?1", params![msg_id])
                    .await?;
            }
        }
        tx.commit().await?;
        Ok(())
    }

    /// Persist user settings.
    pub async fn save_settings(&self, settings: &UserSettings) -> Result<()> {
        let conn = self.conn.lock().await;
        save_kv_locked(&conn, KEY_SETTINGS, settings).await
    }

    /// Persist logged-in account profile for instant WarmBoot display.
    pub async fn save_account(&self, account: &AccountInfo) -> Result<()> {
        let conn = self.conn.lock().await;
        save_kv_locked(&conn, KEY_ACCOUNT, account).await
    }

    /// Clear cached account and chat history on sign-out while preserving user UI settings.
    pub async fn clear_account_data(&self) -> Result<()> {
        let conn = self.conn.lock().await;
        let tx = conn.transaction().await?;
        tx.execute("DELETE FROM dialogs", ()).await?;
        tx.execute("DELETE FROM folders", ()).await?;
        tx.execute("DELETE FROM messages", ()).await?;
        tx.execute("DELETE FROM settings WHERE key = ?1", params![KEY_ACCOUNT])
            .await?;
        tx.commit().await?;
        Ok(())
    }
}

async fn save_kv_locked<T: serde::Serialize>(
    conn: &Connection,
    key: &str,
    value: &T,
) -> Result<()> {
    let raw = serde_json::to_string(value)?;
    conn.execute(
        "INSERT INTO settings (key, value) VALUES (?1, ?2)
         ON CONFLICT(key) DO UPDATE SET value = excluded.value",
        params![key, raw],
    )
    .await?;
    Ok(())
}

async fn load_kv_locked<T: serde::de::DeserializeOwned>(
    conn: &Connection,
    key: &str,
) -> Option<T> {
    let mut rows = conn
        .query("SELECT value FROM settings WHERE key = ?1", params![key])
        .await
        .ok()?;
    let row = rows.next().await.ok()??;
    let raw = row.get::<String>(0).ok()?;
    serde_json::from_str(&raw).ok()
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::model::{FontChoice, MediaKind, PeerKindTag, ThemeMode};

    #[tokio::test]
    async fn sqlite_wal_warmboot_and_message_roundtrip() {
        let dir = std::env::temp_dir().join(format!(
            "telefast_archive_test_{}_{}",
            std::process::id(),
            jiff::Timestamp::now().as_nanosecond()
        ));
        let db_path = dir.join("archive.db");
        let archive = Archive::open(&db_path).await.expect("open archive");

        let mode = archive.journal_mode().await.expect("check journal_mode");
        assert_eq!(mode.to_ascii_lowercase(), "wal");

        let settings = UserSettings {
            theme_mode: ThemeMode::TelegramNight,
            font_choice: FontChoice::System,
            zoom: 1.15,
            enter_sends: false,
            auto_download_media: true,
            show_wallpaper: true,
            ..Default::default()
        };
        archive.save_settings(&settings).await.expect("save settings");

        let account = AccountInfo {
            id: 777,
            first_name: "Eliezer".into(),
            last_name: "🚀".into(),
            username: Some("eliezer".into()),
            phone: Some("+51999999999".into()),
            avatar_path: None,
        };
        archive.save_account(&account).await.expect("save account");

        let dialogs = vec![
            DialogSummary {
                peer_id: 10,
                peer_kind: PeerKindTag::User,
                title: "Alice".into(),
                last_message_text: "Hola!".into(),
                last_message_date: 100,
                pinned: false,
                ..Default::default()
            },
            DialogSummary {
                peer_id: 20,
                peer_kind: PeerKindTag::Group,
                title: "Rustaceans 🦀".into(),
                last_message_text: "Pinned group".into(),
                last_message_date: 50,
                pinned: true,
                is_forum: true,
                ..Default::default()
            },
        ];
        archive.upsert_dialogs(&dialogs).await.expect("upsert dialogs");

        let folders = vec![ChatFolder {
            id: 2,
            title: "Work".into(),
            emoticon: Some("💼".into()),
            groups: true,
            ..Default::default()
        }];
        archive
            .replace_folders(&folders)
            .await
            .expect("replace folders");

        let msgs = vec![
            ChatMessage {
                id: 1,
                chat_id: 20,
                topic_id: Some(5),
                sender_name: "Alice".into(),
                text: "First topic message".into(),
                date: 1000,
                media: MediaKind::None,
                ..Default::default()
            },
            ChatMessage {
                id: 2,
                chat_id: 20,
                topic_id: Some(5),
                sender_name: "Bob".into(),
                text: "Second topic message".into(),
                date: 1005,
                media: MediaKind::None,
                ..Default::default()
            },
        ];
        archive.upsert_messages(&msgs).await.expect("upsert messages");

        let warm = archive.load_warm_boot().await.expect("warm boot");
        assert_eq!(warm.settings, settings);
        assert_eq!(warm.account, Some(account));
        assert_eq!(warm.folders.len(), 1);
        assert_eq!(warm.folders[0].title, "Work");
        // Pinned dialog must come first even with older timestamp.
        assert_eq!(warm.dialogs.len(), 2);
        assert_eq!(warm.dialogs[0].peer_id, 20);
        assert_eq!(warm.dialogs[1].peer_id, 10);

        let loaded_msgs = archive
            .load_messages(20, Some(5), 50)
            .await
            .expect("load topic msgs");
        assert_eq!(loaded_msgs.len(), 2);
        assert_eq!(loaded_msgs[0].id, 1);
        assert_eq!(loaded_msgs[1].id, 2);

        archive
            .delete_messages(Some(20), &[1])
            .await
            .expect("delete message");
        let after_del = archive
            .load_messages(20, Some(5), 50)
            .await
            .expect("load after delete");
        assert_eq!(after_del.len(), 1);
        assert_eq!(after_del[0].id, 2);

        let sync = SyncState {
            pts: 1234,
            qts: 56,
            date: 1700001234,
            seq: 9,
        };
        archive
            .save_sync_state(&sync)
            .await
            .expect("save sync state");
        assert_eq!(
            archive.load_sync_state().await.expect("load sync state"),
            sync
        );

        drop(archive);
        let _ = std::fs::remove_dir_all(&dir);
    }

    #[tokio::test]
    async fn migrates_legacy_archive_schema_without_date_column() {
        let dir = std::env::temp_dir().join(format!(
            "telefast_legacy_migration_{}_{}",
            std::process::id(),
            jiff::Timestamp::now().as_nanosecond()
        ));
        std::fs::create_dir_all(&dir).expect("create test dir");
        let db_path = dir.join("archive.db");

        // Simulate a legacy archive.db with an incompatible `messages` schema (no `date` column).
        {
            let db = Builder::new_local(&db_path).build().await.expect("build");
            let conn = db.connect().expect("connect");
            conn.execute(
                "CREATE TABLE messages (chat_id INTEGER, msg_id INTEGER, body TEXT)",
                (),
            )
            .await
            .expect("create legacy table");
        }

        // Opening with Archive::open must migrate cleanly without failing on `no such column: date`.
        let archive = Archive::open(&db_path)
            .await
            .expect("migrate legacy archive.db");
        let msgs = vec![ChatMessage {
            id: 42,
            chat_id: 99,
            text: "Migrated cleanly".into(),
            date: 1700000000,
            ..Default::default()
        }];
        archive.upsert_messages(&msgs).await.expect("upsert");
        let loaded = archive.load_messages(99, None, 10).await.expect("load");
        assert_eq!(loaded.len(), 1);
        assert_eq!(loaded[0].text, "Migrated cleanly");

        drop(archive);
        let _ = std::fs::remove_dir_all(&dir);
    }
}
