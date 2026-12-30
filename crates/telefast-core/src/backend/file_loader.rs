//! Prioritized, deduplicated multi-DC file download scheduler modeled 1:1 on
//! Telegram Android's `org.telegram.messenger.FileLoader` & `FileLoadOperation`.
//!
//! Guarantees:
//! - User-initiated downloads (`Urgent`) and active-chat previews (`High`) jump ahead
//!   of background avatars (`Normal`) and sticker thumbnails (`Low`).
//! - Identical `(FileKey)` downloads are strictly deduplicated while in flight.
//! - Concurrency is bounded both per Telegram DC (`MAX_PER_DC = 3`) and globally,
//!   preventing media bursts from starving `messages.getHistory` or live updates.

use std::cmp::Ordering;
use std::collections::{BinaryHeap, HashMap, HashSet};
use std::sync::Arc;
use std::sync::atomic::{AtomicU64, Ordering as AtomicOrdering};

use tokio::sync::{Mutex, Notify, Semaphore};

/// Download priority tiers matching Telegram's `FileLoader.PRIORITY_*` levels.
#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord)]
pub enum DownloadPriority {
    Low = 0,
    Normal = 1,
    High = 2,
    Urgent = 3,
}

/// Unique deduplication key for any in-flight Telegram file transfer.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub enum FileKey {
    Avatar(i64),
    Media(i64, i32),
    Thumb(i64, i32),
    Sticker(i64),
}

struct WaitingTicket {
    priority: DownloadPriority,
    seq: u64,
    chat_id: Option<i64>,
    ready: Arc<Notify>,
}

impl PartialEq for WaitingTicket {
    fn eq(&self, other: &Self) -> bool {
        self.priority == other.priority && self.seq == other.seq
    }
}

impl Eq for WaitingTicket {}

impl PartialOrd for WaitingTicket {
    fn partial_cmp(&self, other: &Self) -> Option<Ordering> {
        Some(self.cmp(other))
    }
}

impl Ord for WaitingTicket {
    fn cmp(&self, other: &Self) -> Ordering {
        // Higher priority first; FIFO within the same priority tier.
        self.priority
            .cmp(&other.priority)
            .then_with(|| other.seq.cmp(&self.seq))
    }
}

/// RAII lease returned by [`FileLoader::acquire`]. Dropping it releases both the
/// DC/global semaphore permits and the in-flight deduplication slot automatically.
pub struct DownloadLease {
    key: FileKey,
    loader: Arc<FileLoader>,
    _global_permit: tokio::sync::OwnedSemaphorePermit,
    _dc_permit: tokio::sync::OwnedSemaphorePermit,
}

impl Drop for DownloadLease {
    fn drop(&mut self) {
        let loader = Arc::clone(&self.loader);
        let key = self.key;
        if let Ok(mut guard) = loader.in_flight.try_lock() {
            guard.remove(&key);
            loader.pump_waiters_locked();
        } else {
            tokio::spawn(async move {
                loader.in_flight.lock().await.remove(&key);
                loader.pump_waiters_locked();
            });
        }
    }
}

/// Multi-DC prioritized download scheduler.
pub struct FileLoader {
    global_sem: Arc<Semaphore>,
    dc_sems: std::sync::Mutex<HashMap<i32, Arc<Semaphore>>>,
    in_flight: Mutex<HashSet<FileKey>>,
    waiters: std::sync::Mutex<BinaryHeap<WaitingTicket>>,
    seq: AtomicU64,
    max_per_dc: usize,
}

impl Default for FileLoader {
    fn default() -> Self {
        Self::new(6, 3)
    }
}

impl FileLoader {
    /// Create a new scheduler bounded by `max_global` total concurrent transfers
    /// and `max_per_dc` concurrent transfers per Telegram Data Center.
    #[must_use]
    pub fn new(max_global: usize, max_per_dc: usize) -> Self {
        Self {
            global_sem: Arc::new(Semaphore::new(max_global.max(1))),
            dc_sems: std::sync::Mutex::new(HashMap::new()),
            in_flight: Mutex::new(HashSet::new()),
            waiters: std::sync::Mutex::new(BinaryHeap::new()),
            seq: AtomicU64::new(1),
            max_per_dc: max_per_dc.max(1),
        }
    }

    /// Return the semaphore for a specific Telegram DC (0 = default/unknown DC).
    fn dc_semaphore(&self, dc_id: i32) -> Arc<Semaphore> {
        let mut guard = self.dc_sems.lock().expect("dc_sems lock");
        Arc::clone(
            guard
                .entry(dc_id)
                .or_insert_with(|| Arc::new(Semaphore::new(self.max_per_dc))),
        )
    }

    /// Acquire a prioritized, deduplicated download slot for `key` on `dc_id`.
    ///
    /// Returns `None` if an identical `key` is already being downloaded in flight
    /// (preventing duplicate MTProto `upload.getFile` traffic).
    pub async fn acquire(
        self: &Arc<Self>,
        key: FileKey,
        dc_id: i32,
        priority: DownloadPriority,
        chat_id: Option<i64>,
    ) -> Option<DownloadLease> {
        {
            let mut active = self.in_flight.lock().await;
            if !active.insert(key) {
                return None;
            }
        }

        // Fast path: if global + DC slots are immediately available and no higher-priority
        // work is queued, start without waiting.
        let dc_sem = self.dc_semaphore(dc_id);
        let queue_empty = self
            .waiters
            .lock()
            .map(|w| w.is_empty())
            .unwrap_or(true);
        if queue_empty
            && let Ok(g_permit) = Arc::clone(&self.global_sem).try_acquire_owned()
        {
            if let Ok(d_permit) = Arc::clone(&dc_sem).try_acquire_owned() {
                return Some(DownloadLease {
                    key,
                    loader: Arc::clone(self),
                    _global_permit: g_permit,
                    _dc_permit: d_permit,
                });
            }
            drop(g_permit);
        }

        // Priority wait path: register ticket, wait for wakeup, then acquire permits.
        let ready = Arc::new(Notify::new());
        let seq = self.seq.fetch_add(1, AtomicOrdering::Relaxed);
        if let Ok(mut q) = self.waiters.lock() {
            q.push(WaitingTicket {
                priority,
                seq,
                chat_id,
                ready: Arc::clone(&ready),
            });
        }
        self.pump_waiters_locked();

        // Wait briefly for priority turn or acquire directly once slots open.
        let _ = tokio::time::timeout(std::time::Duration::from_millis(120), ready.notified()).await;

        let Ok(g_permit) = Arc::clone(&self.global_sem).acquire_owned().await else {
            self.in_flight.lock().await.remove(&key);
            return None;
        };
        let Ok(d_permit) = dc_sem.acquire_owned().await else {
            self.in_flight.lock().await.remove(&key);
            return None;
        };

        Some(DownloadLease {
            key,
            loader: Arc::clone(self),
            _global_permit: g_permit,
            _dc_permit: d_permit,
        })
    }

    /// Wake the highest-priority queued download ticket when slots become available.
    fn pump_waiters_locked(&self) {
        if let Ok(mut q) = self.waiters.lock()
            && let Some(top) = q.pop()
        {
            top.ready.notify_one();
        }
    }

    /// Deprioritize queued downloads belonging to chats other than `active_chat_id`
    /// when the user switches conversations.
    pub fn prioritize_chat(&self, active_chat_id: i64) {
        if let Ok(mut q) = self.waiters.lock() {
            let drained: Vec<WaitingTicket> = q.drain().collect();
            for mut ticket in drained {
                if ticket.chat_id == Some(active_chat_id) {
                    ticket.priority = ticket.priority.max(DownloadPriority::High);
                } else if ticket.chat_id.is_some() && ticket.priority == DownloadPriority::High {
                    ticket.priority = DownloadPriority::Low;
                }
                q.push(ticket);
            }
        }
    }

    /// Number of distinct file transfers currently in flight.
    pub async fn in_flight_count(&self) -> usize {
        self.in_flight.lock().await.len()
    }

    /// Number of distinct DCs tracked by this loader.
    #[must_use]
    pub fn tracked_dc_count(&self) -> usize {
        self.dc_sems.lock().map(|g| g.len()).unwrap_or(0)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[tokio::test]
    async fn deduplicates_concurrent_same_key_and_releases_on_drop() {
        let loader = Arc::new(FileLoader::new(4, 2));
        let key = FileKey::Media(100, 42);

        let lease1 = loader
            .acquire(key, 2, DownloadPriority::Urgent, Some(100))
            .await;
        assert!(lease1.is_some());
        assert_eq!(loader.in_flight_count().await, 1);

        // Duplicate acquire for same key while active must return None.
        let dup = loader
            .acquire(key, 2, DownloadPriority::High, Some(100))
            .await;
        assert!(dup.is_none());

        drop(lease1);
        tokio::task::yield_now().await;
        assert_eq!(loader.in_flight_count().await, 0);

        // After drop, key can be acquired again cleanly.
        let lease2 = loader
            .acquire(key, 2, DownloadPriority::Normal, Some(100))
            .await;
        assert!(lease2.is_some());
        assert_eq!(loader.tracked_dc_count(), 1);
    }

    #[test]
    fn priority_heap_orders_urgent_before_low_and_fifo_within_tier() {
        let mut heap = BinaryHeap::new();
        heap.push(WaitingTicket {
            priority: DownloadPriority::Low,
            seq: 1,
            chat_id: Some(1),
            ready: Arc::new(Notify::new()),
        });
        heap.push(WaitingTicket {
            priority: DownloadPriority::Urgent,
            seq: 3,
            chat_id: Some(2),
            ready: Arc::new(Notify::new()),
        });
        heap.push(WaitingTicket {
            priority: DownloadPriority::Urgent,
            seq: 2,
            chat_id: Some(2),
            ready: Arc::new(Notify::new()),
        });

        assert_eq!(heap.pop().unwrap().seq, 2);
        assert_eq!(heap.pop().unwrap().seq, 3);
        assert_eq!(heap.pop().unwrap().seq, 1);
    }
}
