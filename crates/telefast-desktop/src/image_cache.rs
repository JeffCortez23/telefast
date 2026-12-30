use std::collections::HashMap;

/// Maximum number of local image URIs kept resident in GPU texture memory.
pub const MAX_RESIDENT_URIS: usize = 128;

/// Frame-aware LRU tracker for egui image URIs (`file://...`).
///
/// Images touched during the current frame are never evicted in that same frame.
/// Once the resident count exceeds [`MAX_RESIDENT_URIS`], the least-recently-used
/// off-screen URIs are evicted via `ctx.forget_image(uri)`.
#[derive(Debug, Default)]
pub struct ImageCache {
    frame_counter: u64,
    entries: HashMap<String, u64>,
}

impl ImageCache {
    #[must_use]
    pub fn new() -> Self {
        Self::default()
    }

    /// Advance the frame clock. Call once at the start of every UI frame.
    pub fn begin_frame(&mut self) {
        self.frame_counter = self.frame_counter.wrapping_add(1);
    }

    /// Mark an image URI as actively displayed in the current frame.
    pub fn touch(&mut self, uri: &str) {
        if let Some(last_seen) = self.entries.get_mut(uri) {
            *last_seen = self.frame_counter;
        } else {
            self.entries.insert(uri.to_owned(), self.frame_counter);
        }
    }

    /// Evict least-recently-used off-screen URIs above [`MAX_RESIDENT_URIS`].
    pub fn end_frame(&mut self, ctx: &egui::Context) {
        for uri in self.collect_evictions(MAX_RESIDENT_URIS) {
            ctx.forget_image(&uri);
        }
    }

    /// Forget a specific URI immediately (e.g. when overwritten on disk).
    pub fn invalidate(&mut self, ctx: &egui::Context, uri: &str) {
        self.entries.remove(uri);
        ctx.forget_image(uri);
    }

    /// Evict every tracked URI from GPU memory (e.g. when clearing local cache).
    pub fn clear_all(&mut self, ctx: &egui::Context) {
        for uri in self.entries.drain().map(|(uri, _)| uri) {
            ctx.forget_image(&uri);
        }
    }

    /// Current number of resident URIs tracked.
    #[cfg(test)]
    #[must_use]
    pub fn len(&self) -> usize {
        self.entries.len()
    }

    /// Pure LRU eviction selection separated from `egui::Context` for unit tests.
    fn collect_evictions(&mut self, limit: usize) -> Vec<String> {
        if self.entries.len() <= limit {
            return Vec::new();
        }
        let excess = self.entries.len() - limit;
        let current = self.frame_counter;
        let mut candidates: Vec<(String, u64)> = self
            .entries
            .iter()
            .filter(|&(_, &last_seen)| last_seen != current)
            .map(|(uri, &last_seen)| (uri.clone(), last_seen))
            .collect();
        candidates.sort_by_key(|(_, last_seen)| *last_seen);
        let evicted: Vec<String> = candidates
            .into_iter()
            .take(excess)
            .map(|(uri, _)| uri)
            .collect();
        for uri in &evicted {
            self.entries.remove(uri);
        }
        evicted
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn evicts_oldest_offscreen_uris_above_cap() {
        let mut cache = ImageCache::new();
        cache.begin_frame();
        for i in 0..100 {
            cache.touch(&format!("file:///img_{i}.png"));
        }
        cache.begin_frame();
        for i in 100..150 {
            cache.touch(&format!("file:///img_{i}.png"));
        }
        let evicted = cache.collect_evictions(MAX_RESIDENT_URIS);
        assert_eq!(evicted.len(), 22);
        assert_eq!(cache.len(), MAX_RESIDENT_URIS);
        // Nothing from the current frame (100..150) should be evicted.
        for uri in &evicted {
            let num: usize = uri
                .trim_start_matches("file:///img_")
                .trim_end_matches(".png")
                .parse()
                .expect("numeric index");
            assert!(num < 100, "unexpectedly evicted active-frame uri: {uri}");
        }
    }
}
