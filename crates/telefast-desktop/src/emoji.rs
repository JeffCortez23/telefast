use std::collections::{HashMap, HashSet};
use std::ops::Range;
use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::{Arc, Mutex, OnceLock, RwLock, mpsc};

use anyhow::{Context, Result};
use egui::epaint::{ClippedShape, Galley, Shape, TextShape};
use egui::{Color32, ColorImage, FullOutput, Pos2, Rect, Sense, TextureHandle, TextureId, TextureOptions, Ui, Vec2};
use fastframe_emoji::{EmojiSetup, Piece};
use image::{GenericImageView, RgbaImage};
use serde::Deserialize;

use crate::model::EmojiSet;
use crate::paths::AppPaths;

// Re-export UI-agnostic emoji helpers, catalogs, and downloaders from `telefast-core`.
pub use telefast_core::emoji_sets::{
    CATEGORIES, PREVIEW_HEXES, QUICK_REACTIONS, apply_emoji_auto_replace,
    cluster_to_hex_candidates, extract_emoji_keyword_query, is_set_downloaded,
    suggest_emojis_for_keyword,
};

const TEXTURE_HEIGHT: u32 = 72;
const EMOJI_SIDE: f32 = 1.08;
const SPRITE_STRIDE: u32 = 66;
const SPRITE_CELL: u32 = 64;

#[derive(Clone)]
struct DecodedEmoji {
    size: [usize; 2],
    rgba: Vec<u8>,
    premultiplied: bool,
}

struct SpriteAtlas {
    sheet: RgbaImage,
    /// Uppercase dash-separated hex (e.g. `"1F600"`, `"2764-FE0F"`, `"2764"`) -> `(sheet_x, sheet_y)`
    index: HashMap<String, (u32, u32)>,
}

enum ActiveSource {
    System,
    Sprite(Arc<SpriteAtlas>),
    JoyPixels,
}

struct GlobalEmojiEngine {
    paths: AppPaths,
    rt: tokio::runtime::Handle,
    http: reqwest::Client,
    active_set: RwLock<EmojiSet>,
    source: RwLock<ActiveSource>,
    generation: AtomicU64,
}

static ENGINE: OnceLock<Arc<GlobalEmojiEngine>> = OnceLock::new();

fn engine() -> Option<&'static Arc<GlobalEmojiEngine>> {
    ENGINE.get()
}

/// Install full-color emoji support across every egui label, button, title,
/// folder name, bubble, and text editor with live hot-swappable emoji sets
/// (`System`, `Mac/Apple`, `Android/Noto`, `Twemoji`, `JoyPixels`, `Facebook`).
pub fn install(ctx: &egui::Context, paths: AppPaths, rt: tokio::runtime::Handle) {
    let _ = EmojiSetup::default().install();
    std::thread::Builder::new()
        .name("telefast-emoji-warmup".into())
        .spawn(fastframe_emoji::warm_up)
        .ok();

    let http = reqwest::Client::builder()
        .user_agent(concat!("TeleFast/", env!("CARGO_PKG_VERSION")))
        .build()
        .unwrap_or_default();

    let _ = ENGINE.set(Arc::new(GlobalEmojiEngine {
        paths,
        rt,
        http,
        active_set: RwLock::new(EmojiSet::System),
        source: RwLock::new(ActiveSource::System),
        generation: AtomicU64::new(1),
    }));

    ctx.add_plugin(TeleFastEmojiPlugin::default());
}

/// Hot-swap the active emoji set live across the entire UI with zero restart!
///
/// If a sprite-based set (`Apple`, `Android`, `Twemoji`, `Facebook`) is already cached
/// on disk, it is decoded on a background thread and swapped in automatically.
pub fn apply_emoji_set(ctx: &egui::Context, set: EmojiSet) {
    let Some(eng) = engine() else {
        return;
    };
    if let Ok(mut guard) = eng.active_set.write() {
        *guard = set;
    }

    match set {
        EmojiSet::System => {
            if let Ok(mut src) = eng.source.write() {
                *src = ActiveSource::System;
            }
            bump_generation_and_clear(ctx, eng);
        }
        EmojiSet::JoyPixels => {
            if let Ok(mut src) = eng.source.write() {
                *src = ActiveSource::JoyPixels;
            }
            bump_generation_and_clear(ctx, eng);
        }
        sprite_set => {
            let paths = eng.paths.clone();
            if !is_set_downloaded(sprite_set, &paths) {
                // Keep system fallback until download completes.
                if let Ok(mut src) = eng.source.write() {
                    *src = ActiveSource::System;
                }
                bump_generation_and_clear(ctx, eng);
                return;
            }
            let ctx_clone = ctx.clone();
            let eng_clone = Arc::clone(eng);
            std::thread::Builder::new()
                .name("telefast-emoji-atlas".into())
                .spawn(move || {
                    match load_sprite_atlas(&paths, sprite_set) {
                        Ok(atlas) => {
                            // Only install if user didn't switch to a different set while decoding.
                            let still_selected = eng_clone
                                .active_set
                                .read()
                                .is_ok_and(|g| *g == sprite_set);
                            if still_selected {
                                if let Ok(mut src) = eng_clone.source.write() {
                                    *src = ActiveSource::Sprite(Arc::new(atlas));
                                }
                                bump_generation_and_clear(&ctx_clone, &eng_clone);
                                tracing::info!(
                                    "Activated {} emoji sprite atlas live",
                                    sprite_set.label()
                                );
                            }
                        }
                        Err(err) => {
                            tracing::warn!(
                                "Failed to decode {} emoji atlas: {err:#}",
                                sprite_set.label()
                            );
                        }
                    }
                })
                .ok();
        }
    }
}

fn bump_generation_and_clear(ctx: &egui::Context, eng: &GlobalEmojiEngine) {
    let next_gen = eng.generation.fetch_add(1, Ordering::SeqCst) + 1;
    let cache = Cache::of(ctx);
    let mut textures = cache.lock();
    textures.generation = next_gen;
    textures.ready.clear();
    textures.pending.clear();
    textures.arrived.clear();
    drop(textures);
    ctx.request_repaint();
}

#[derive(Deserialize)]
struct RawEmojiEntry {
    unified: String,
    #[serde(default)]
    non_qualified: Option<String>,
    sheet_x: u32,
    sheet_y: u32,
    #[serde(default)]
    has_img_apple: bool,
    #[serde(default)]
    has_img_google: bool,
    #[serde(default)]
    has_img_twitter: bool,
    #[serde(default)]
    has_img_facebook: bool,
    #[serde(default)]
    skin_variations: HashMap<String, RawSkinVariation>,
}

#[derive(Deserialize)]
struct RawSkinVariation {
    unified: String,
    #[serde(default)]
    non_qualified: Option<String>,
    sheet_x: u32,
    sheet_y: u32,
    #[serde(default)]
    has_img_apple: bool,
    #[serde(default)]
    has_img_google: bool,
    #[serde(default)]
    has_img_twitter: bool,
    #[serde(default)]
    has_img_facebook: bool,
}

fn load_sprite_atlas(paths: &AppPaths, set: EmojiSet) -> Result<SpriteAtlas> {
    let raw_json = std::fs::read(paths.emoji_index_path())
        .context("Missing emoji_index.json")?;
    let entries: Vec<RawEmojiEntry> =
        serde_json::from_slice(&raw_json).context("Invalid emoji_index.json")?;

    let mut index = HashMap::with_capacity(entries.len() * 2);
    for e in entries {
        let supported = match set {
            EmojiSet::Apple => e.has_img_apple,
            EmojiSet::Android => e.has_img_google,
            EmojiSet::Twemoji => e.has_img_twitter,
            EmojiSet::Facebook => e.has_img_facebook,
            _ => false,
        };
        if supported {
            let coords = (e.sheet_x, e.sheet_y);
            index.insert(e.unified.to_ascii_uppercase(), coords);
            if let Some(nq) = e.non_qualified {
                index.entry(nq.to_ascii_uppercase()).or_insert(coords);
            }
        }
        for var in e.skin_variations.into_values() {
            let var_ok = match set {
                EmojiSet::Apple => var.has_img_apple,
                EmojiSet::Android => var.has_img_google,
                EmojiSet::Twemoji => var.has_img_twitter,
                EmojiSet::Facebook => var.has_img_facebook,
                _ => false,
            };
            if var_ok {
                let coords = (var.sheet_x, var.sheet_y);
                index.insert(var.unified.to_ascii_uppercase(), coords);
                if let Some(nq) = var.non_qualified {
                    index.entry(nq.to_ascii_uppercase()).or_insert(coords);
                }
            }
        }
    }

    let sheet_img = image::open(paths.emoji_sheet_path(set.slug()))
        .context("Failed to open emoji sprite sheet PNG")?
        .to_rgba8();

    Ok(SpriteAtlas {
        sheet: sheet_img,
        index,
    })
}

fn crop_from_atlas(atlas: &SpriteAtlas, cluster: &str) -> Option<DecodedEmoji> {
    let candidates = cluster_to_hex_candidates(cluster);
    let &(sx, sy) = candidates.iter().find_map(|k| atlas.index.get(k))?;
    let px = sx * SPRITE_STRIDE + 1;
    let py = sy * SPRITE_STRIDE + 1;
    if px + SPRITE_CELL > atlas.sheet.width() || py + SPRITE_CELL > atlas.sheet.height() {
        return None;
    }
    let sub = atlas.sheet.view(px, py, SPRITE_CELL, SPRITE_CELL).to_image();
    Some(DecodedEmoji {
        size: [SPRITE_CELL as usize, SPRITE_CELL as usize],
        rgba: sub.into_raw(),
        premultiplied: false,
    })
}

fn render_system_fallback(cluster: &str) -> Option<DecodedEmoji> {
    let pic = fastframe_emoji::get().render(cluster, TEXTURE_HEIGHT)?;
    Some(DecodedEmoji {
        size: pic.size,
        rgba: pic.rgba,
        premultiplied: true,
    })
}

fn decode_png_bytes(bytes: &[u8]) -> Option<DecodedEmoji> {
    let rgba = image::load_from_memory(bytes).ok()?.to_rgba8();
    let (w, h) = rgba.dimensions();
    Some(DecodedEmoji {
        size: [w as usize, h as usize],
        rgba: rgba.into_raw(),
        premultiplied: false,
    })
}

/// Returns the individual emoji clusters if `text` consists strictly of 1 to 3
/// emojis (with optional whitespace), eligible for borderless jumbo rendering.
#[must_use]
pub fn jumbo_clusters(text: &str) -> Option<Vec<&str>> {
    let count = fastframe_emoji::only_emoji(text)?;
    if !(1..=3).contains(&count) {
        return None;
    }
    let clusters: Vec<&str> = fastframe_emoji::pieces(text)
        .into_iter()
        .filter_map(|piece| match piece {
            Piece::Emoji(cluster) => Some(cluster),
            Piece::Text(_) => None,
        })
        .collect();
    (!clusters.is_empty()).then_some(clusters)
}

/// Render 1..=3 jumbo color emojis side-by-side cleanly without a bubble frame,
/// respecting the user's active emoji set!
pub fn paint_jumbo(ui: &mut Ui, clusters: &[&str]) -> egui::Response {
    let emoji_size = match clusters.len() {
        1 => 52.0,
        2 => 44.0,
        _ => 38.0,
    };
    let spacing = 6.0;
    let total_w =
        emoji_size * clusters.len() as f32 + spacing * clusters.len().saturating_sub(1) as f32;
    let (rect, response) = ui.allocate_exact_size(Vec2::new(total_w, emoji_size), Sense::hover());

    for (idx, cluster) in clusters.iter().enumerate() {
        let x = rect.min.x + idx as f32 * (emoji_size + spacing);
        let cell = Rect::from_min_size(egui::pos2(x, rect.min.y), Vec2::splat(emoji_size));
        paint_cluster(ui, cluster, cell);
    }

    response
}

/// Paint a single emoji cluster using the currently selected emoji set.
pub fn paint_cluster(ui: &Ui, cluster: &str, rect: Rect) {
    let painter = ui.painter();
    match lookup_texture(ui.ctx(), cluster) {
        Some(Some(tex)) => {
            let image_rect = fit_emoji(rect, tex.size_vec2());
            painter.image(
                tex.id(),
                image_rect,
                Rect::from_min_max(Pos2::ZERO, Pos2::new(1.0, 1.0)),
                Color32::WHITE,
            );
        }
        Some(None) => {
            painter.text(
                rect.center(),
                egui::Align2::CENTER_CENTER,
                cluster,
                egui::FontId::proportional(rect.height() * 0.8),
                ui.visuals().text_color(),
            );
        }
        None => {}
    }
}

/// Pre-rasterize common emoji clusters off the UI thread before the picker opens.
pub fn prewarm_picker(ctx: &egui::Context) {
    if let Some(cat) = CATEGORIES.first() {
        for &cluster in cat.emojis.iter().take(48) {
            let _ = lookup_texture(ctx, cluster);
        }
    }
}

// ---------------------------------------------------------------------------
// Dynamic Texture Cache + Worker + Hot-Swappable egui::Plugin
// ---------------------------------------------------------------------------

#[derive(Clone, Default)]
struct Cache(Arc<Mutex<Textures>>);

struct Textures {
    generation: u64,
    ready: HashMap<String, Option<TextureHandle>>,
    pending: HashSet<String>,
    arrived: Vec<(u64, String, Option<DecodedEmoji>)>,
}

impl Default for Textures {
    fn default() -> Self {
        Self {
            generation: 1,
            ready: HashMap::new(),
            pending: HashSet::new(),
            arrived: Vec::new(),
        }
    }
}

impl Cache {
    fn of(ctx: &egui::Context) -> Self {
        ctx.data_mut(|data| {
            data.get_temp_mut_or_default::<Cache>(egui::Id::new("telefast-dynamic-emoji"))
                .clone()
        })
    }

    fn lock(&self) -> std::sync::MutexGuard<'_, Textures> {
        self.0
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner())
    }
}

struct RenderJob {
    generation: u64,
    cluster: String,
    ctx: egui::Context,
    cache: Cache,
}

fn worker() -> Option<&'static Mutex<mpsc::Sender<RenderJob>>> {
    static WORKER: OnceLock<Option<Mutex<mpsc::Sender<RenderJob>>>> = OnceLock::new();
    WORKER
        .get_or_init(|| {
            let (tx, rx) = mpsc::channel::<RenderJob>();
            std::thread::Builder::new()
                .name("telefast-emoji-worker".into())
                .spawn(move || {
                    while let Ok(job) = rx.recv() {
                        process_job(job);
                    }
                })
                .ok()?;
            Some(Mutex::new(tx))
        })
        .as_ref()
}

fn process_job(job: RenderJob) {
    let Some(eng) = engine() else {
        return;
    };
    if eng.generation.load(Ordering::SeqCst) != job.generation {
        return;
    }

    enum Action {
        Done(Option<DecodedEmoji>),
        FetchJoyPixels,
    }

    let action = {
        let Ok(src) = eng.source.read() else {
            return;
        };
        match &*src {
            ActiveSource::System => Action::Done(render_system_fallback(&job.cluster)),
            ActiveSource::Sprite(atlas) => {
                let pic = crop_from_atlas(atlas, &job.cluster)
                    .or_else(|| render_system_fallback(&job.cluster));
                Action::Done(pic)
            }
            ActiveSource::JoyPixels => {
                // Check disk cache synchronously first for instant hit!
                let candidates = cluster_to_hex_candidates(&job.cluster);
                let cached = candidates.iter().find_map(|upper| {
                    let lower = upper.to_ascii_lowercase();
                    let p = eng.paths.joypixels_emoji_path(&lower);
                    std::fs::read(&p).ok().and_then(|b| decode_png_bytes(&b))
                });
                if let Some(pic) = cached {
                    Action::Done(Some(pic))
                } else {
                    Action::FetchJoyPixels
                }
            }
        }
    };

    match action {
        Action::Done(pic) => {
            job.cache
                .lock()
                .arrived
                .push((job.generation, job.cluster, pic));
            job.ctx.request_repaint();
        }
        Action::FetchJoyPixels => {
            let eng_arc = Arc::clone(eng);
            let cluster = job.cluster;
            let gen_id = job.generation;
            let ctx = job.ctx;
            let cache = job.cache;
            eng.rt.spawn(async move {
                let pic = fetch_joypixels_emoji(&eng_arc, &cluster)
                    .await
                    .or_else(|| render_system_fallback(&cluster));
                cache.lock().arrived.push((gen_id, cluster, pic));
                ctx.request_repaint();
            });
        }
    }
}

async fn fetch_joypixels_emoji(eng: &GlobalEmojiEngine, cluster: &str) -> Option<DecodedEmoji> {
    let mut hexes: Vec<String> = cluster_to_hex_candidates(cluster)
        .into_iter()
        .map(|h| h.to_ascii_lowercase())
        .collect();
    // JoyPixels strips FE0F in filenames (e.g. `2764.png`, `1f600.png`), so try shortest first!
    hexes.sort_by_key(String::len);
    hexes.dedup();

    for hex in hexes {
        let dest = eng.paths.joypixels_emoji_path(&hex);
        if let Ok(bytes) = tokio::fs::read(&dest).await
            && let Some(pic) = decode_png_bytes(&bytes)
        {
            return Some(pic);
        }
        let url = format!("https://cdn.jsdelivr.net/gh/joypixels/emoji-assets@v8.0.0/png/64/{hex}.png");
        if let Ok(resp) = eng.http.get(&url).send().await
            && resp.status().is_success()
            && let Ok(bytes) = resp.bytes().await
            && let Some(pic) = decode_png_bytes(&bytes)
        {
            if let Some(parent) = dest.parent() {
                let _ = tokio::fs::create_dir_all(parent).await;
            }
            let tmp = dest.with_extension("png.part");
            if tokio::fs::write(&tmp, &bytes).await.is_ok() {
                let _ = std::fs::rename(&tmp, &dest);
            }
            return Some(pic);
        }
    }
    None
}

fn upload_emoji(
    ctx: &egui::Context,
    gen_id: u64,
    cluster: &str,
    pic: Option<DecodedEmoji>,
) -> Option<TextureHandle> {
    let pic = pic?;
    let image = if pic.premultiplied {
        ColorImage::from_rgba_premultiplied(pic.size, &pic.rgba)
    } else {
        ColorImage::from_rgba_unmultiplied(pic.size, &pic.rgba)
    };
    Some(ctx.load_texture(
        format!("tf-emoji-g{gen_id}-{cluster}"),
        image,
        TextureOptions::LINEAR,
    ))
}

fn lookup_texture(ctx: &egui::Context, cluster: &str) -> Option<Option<TextureHandle>> {
    let gen_id = engine().map_or(1, |e| e.generation.load(Ordering::SeqCst));
    let cache = Cache::of(ctx);
    let mut textures = cache.lock();

    if textures.generation != gen_id {
        textures.generation = gen_id;
        textures.ready.clear();
        textures.pending.clear();
        textures.arrived.clear();
    }

    for (arrived_gen, arrived_cluster, pic) in std::mem::take(&mut textures.arrived) {
        if arrived_gen != gen_id {
            continue;
        }
        textures.pending.remove(&arrived_cluster);
        let handle = upload_emoji(ctx, gen_id, &arrived_cluster, pic);
        textures.ready.insert(arrived_cluster, handle);
    }

    if let Some(known) = textures.ready.get(cluster) {
        return Some(known.clone());
    }
    if textures.pending.contains(cluster) {
        return None;
    }

    if let Some(worker_tx) = worker() {
        let sent = worker_tx
            .lock()
            .unwrap_or_else(|p| p.into_inner())
            .send(RenderJob {
                generation: gen_id,
                cluster: cluster.to_owned(),
                ctx: ctx.clone(),
                cache: cache.clone(),
            })
            .is_ok();
        if sent {
            textures.pending.insert(cluster.to_owned());
            return None;
        }
    }
    textures.ready.insert(cluster.to_owned(), None);
    Some(None)
}

fn fit_emoji(rect: Rect, picture: Vec2) -> Rect {
    if picture.x <= 0.0 || picture.y <= 0.0 {
        return Rect::from_center_size(rect.center(), Vec2::ZERO);
    }
    let height = rect.height() * EMOJI_SIDE;
    let width = height * (picture.x / picture.y);
    let size = if width > rect.width() && rect.width() > 0.0 {
        let scale = rect.width() / width;
        Vec2::new(rect.width(), height * scale)
    } else {
        Vec2::new(width, height)
    };
    Rect::from_center_size(rect.center(), size)
}

type GalleyKey = (usize, Option<Color32>);

struct SeenGalley {
    _galley: Arc<Galley>,
    coloured: Option<ColouredGalley>,
}

#[derive(Clone)]
struct ColouredGalley {
    galley: Arc<Galley>,
    pictures: Vec<(TextureId, Rect)>,
    baked: bool,
}

#[derive(Default)]
struct TeleFastEmojiPlugin {
    seen_gen: u64,
    seen: HashMap<GalleyKey, SeenGalley>,
}

impl egui::Plugin for TeleFastEmojiPlugin {
    fn debug_name(&self) -> &'static str {
        "telefast-dynamic-emoji"
    }

    fn output_hook(&mut self, ctx: &egui::Context, output: &mut FullOutput) {
        let cur_gen = engine().map_or(1, |e| e.generation.load(Ordering::SeqCst));
        if self.seen_gen != cur_gen {
            self.seen.clear();
            self.seen_gen = cur_gen;
        }

        let mut lookup = |cluster: &str| {
            lookup_texture(ctx, cluster)
                .map(|ready| ready.map(|handle| (handle.id(), handle.size_vec2())))
        };
        self.colour(&mut output.shapes, &mut lookup);
        let uploaded = ctx.tex_manager().write().take_delta();
        output.textures_delta.append(uploaded);
    }
}

type EmojiLookup<'a> = dyn FnMut(&str) -> Option<Option<(TextureId, Vec2)>> + 'a;

impl TeleFastEmojiPlugin {
    fn colour(&mut self, shapes: &mut Vec<ClippedShape>, lookup: &mut EmojiLookup<'_>) {
        let mut previous = std::mem::take(&mut self.seen);
        let mut inserts: Vec<(usize, ClippedShape)> = Vec::new();
        for (index, clipped) in shapes.iter_mut().enumerate() {
            for picture in self.visit(&mut clipped.shape, &mut previous, lookup) {
                inserts.push((
                    index,
                    ClippedShape {
                        clip_rect: clipped.clip_rect,
                        shape: picture,
                    },
                ));
            }
        }
        splice_after(shapes, inserts);
    }

    fn visit(
        &mut self,
        shape: &mut Shape,
        previous: &mut HashMap<GalleyKey, SeenGalley>,
        lookup: &mut EmojiLookup<'_>,
    ) -> Vec<Shape> {
        match shape {
            Shape::Text(text) => self.text(text, previous, lookup),
            Shape::Vec(shapes) => {
                let mut inserts = Vec::new();
                for (index, inner) in shapes.iter_mut().enumerate() {
                    for picture in self.visit(inner, previous, lookup) {
                        inserts.push((index, picture));
                    }
                }
                splice_after(shapes, inserts);
                Vec::new()
            }
            _ => Vec::new(),
        }
    }

    fn text(
        &mut self,
        text: &mut TextShape,
        previous: &mut HashMap<GalleyKey, SeenGalley>,
        lookup: &mut EmojiLookup<'_>,
    ) -> Vec<Shape> {
        if text.angle != 0.0 || !may_hold_emoji(&text.galley.job.text) {
            return Vec::new();
        }
        let key = (Arc::as_ptr(&text.galley) as usize, text.override_text_color);
        let coloured = if let Some(seen) = previous.remove(&key) {
            let c = seen.coloured.clone();
            self.seen.insert(key, seen);
            c
        } else {
            let (c, settled) = colour_galley(&text.galley, text.override_text_color, lookup);
            if settled {
                self.seen.insert(
                    key,
                    SeenGalley {
                        _galley: text.galley.clone(),
                        coloured: c.clone(),
                    },
                );
            }
            c
        };
        let Some(coloured) = coloured else {
            return Vec::new();
        };
        text.galley = coloured.galley;
        if coloured.baked {
            text.override_text_color = None;
        }
        let tint = Color32::WHITE.gamma_multiply(text.opacity_factor);
        let uv = Rect::from_min_max(Pos2::ZERO, Pos2::new(1.0, 1.0));
        coloured
            .pictures
            .iter()
            .map(|(id, rect)| Shape::image(*id, rect.translate(text.pos.to_vec2()), uv, tint))
            .collect()
    }
}

fn splice_after<T>(shapes: &mut Vec<T>, inserts: Vec<(usize, T)>) {
    if inserts.is_empty() {
        return;
    }
    let mut out = Vec::with_capacity(shapes.len() + inserts.len());
    let mut inserts = inserts.into_iter().peekable();
    for (index, shape) in std::mem::take(shapes).into_iter().enumerate() {
        out.push(shape);
        while let Some((_, picture)) = inserts.next_if(|(at, _)| *at == index) {
            out.push(picture);
        }
    }
    *shapes = out;
}

fn may_hold_emoji(text: &str) -> bool {
    !text.is_ascii() && text.chars().any(|c| u32::from(c) >= 0xA9)
}

fn colour_galley(
    galley: &Arc<Galley>,
    override_color: Option<Color32>,
    lookup: &mut EmojiLookup<'_>,
) -> (Option<ColouredGalley>, bool) {
    let text = &galley.job.text;
    let clusters: Vec<(Range<usize>, &str)> = {
        let mut at = 0;
        let mut found = Vec::new();
        for piece in fastframe_emoji::pieces(text) {
            let (Piece::Text(run) | Piece::Emoji(run)) = piece;
            if matches!(piece, Piece::Emoji(_)) {
                found.push((at..at + run.len(), run));
            }
            at += run.len();
        }
        found
    };
    if clusters.is_empty() {
        return (None, true);
    }
    let Some(glyphs) = pair_glyphs(galley) else {
        return (None, true);
    };

    let mut settled = true;
    let mut pictures = Vec::new();
    let mut hide: Vec<(usize, usize)> = Vec::new();
    for (range, cluster) in clusters {
        let mine: Vec<&(usize, usize, usize)> = glyphs
            .iter()
            .filter(|(_, _, byte)| range.contains(byte))
            .collect();
        let visible: Vec<(usize, usize)> = mine
            .iter()
            .copied()
            .filter(|&&(row, glyph, _)| !glyph_is_hidden(galley, row, glyph))
            .map(|&(row, glyph, _)| (row, glyph))
            .collect();
        if visible.is_empty() {
            continue;
        }
        let Some(rect) = cluster_rect(galley, &mine) else {
            continue;
        };
        match lookup(cluster) {
            Some(Some((id, size))) => {
                pictures.push((id, fit_emoji(rect, size)));
                for &(row, glyph) in &visible {
                    let first_vertex = galley.rows[row].row.glyphs[glyph].first_vertex as usize;
                    hide.push((row, first_vertex));
                }
            }
            Some(None) => {}
            None => settled = false,
        }
    }
    if pictures.is_empty() {
        return (None, settled);
    }

    let mut copy = (**galley).clone();
    let baked = override_color.is_some();
    for (index, placed) in copy.rows.iter_mut().enumerate() {
        let hides_here = hide.iter().any(|&(row, _)| row == index);
        if !hides_here && !baked {
            continue;
        }
        let row = Arc::make_mut(&mut placed.row);
        if let Some(color) = override_color {
            let range = row.visuals.glyph_vertex_range.clone();
            for vertex in &mut row.visuals.mesh.vertices[range] {
                vertex.color = color;
            }
        }
        for &(_, first) in hide.iter().filter(|&&(row, _)| row == index) {
            for vertex in row.visuals.mesh.vertices.iter_mut().skip(first).take(4) {
                vertex.color = Color32::TRANSPARENT;
            }
        }
    }
    (
        Some(ColouredGalley {
            galley: Arc::new(copy),
            pictures,
            baked,
        }),
        settled,
    )
}

fn pair_glyphs(galley: &Galley) -> Option<Vec<(usize, usize, usize)>> {
    let mut order: Vec<(usize, usize)> = Vec::new();
    for (row, placed) in galley.rows.iter().enumerate() {
        let mut glyphs: Vec<usize> = (0..placed.row.glyphs.len()).collect();
        glyphs.sort_by_key(|&glyph| placed.row.glyphs[glyph].first_vertex);
        order.extend(glyphs.into_iter().map(|glyph| (row, glyph)));
    }
    if galley.elided {
        order.pop();
    }
    let characters: Vec<usize> = galley
        .job
        .text
        .char_indices()
        .filter(|&(_, c)| c != '\n')
        .map(|(byte, _)| byte)
        .collect();
    if order.len() > characters.len() {
        return None;
    }
    Some(
        order
            .into_iter()
            .zip(characters)
            .map(|((row, glyph), byte)| (row, glyph, byte))
            .collect(),
    )
}

fn glyph_is_hidden(galley: &Galley, row: usize, glyph: usize) -> bool {
    let row = &galley.rows[row].row;
    let first = row.glyphs[glyph].first_vertex as usize;
    row.visuals
        .mesh
        .vertices
        .iter()
        .skip(first)
        .take(4)
        .all(|vertex| vertex.color.a() == 0)
}

fn cluster_rect(galley: &Galley, glyphs: &[&(usize, usize, usize)]) -> Option<Rect> {
    let row = glyphs.first()?.0;
    let placed = &galley.rows[row];
    glyphs
        .iter()
        .filter(|(at, _, _)| *at == row)
        .map(|&&(_, glyph, _)| {
            let glyph = &placed.row.glyphs[glyph];
            Rect::from_min_max(
                Pos2::new(glyph.pos.x, 0.0),
                Pos2::new(glyph.pos.x + glyph.advance_width, placed.row.size.y),
            )
        })
        .reduce(|a, b| a.union(b))
        .map(|rect| rect.translate(placed.pos.to_vec2()))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn detects_jumbo_emoji_messages() {
        assert_eq!(jumbo_clusters("🔥"), Some(vec!["🔥"]));
        assert_eq!(jumbo_clusters("😀 🚀"), Some(vec!["😀", "🚀"]));
        assert_eq!(jumbo_clusters("❤️ 🔥 👍"), Some(vec!["❤️", "🔥", "👍"]));
        assert_eq!(jumbo_clusters("😀 😀 😀 😀"), None);
        assert_eq!(jumbo_clusters("hello 🔥"), None);
        assert_eq!(jumbo_clusters("   "), None);
    }
}
