import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../../../../data/repositories/telefast_repository.dart';
import '../../../../domain/models/telefast_models.dart';
import '../../../core/emoji_catalog.dart';
import '../../../core/theme.dart';

class EmojiStickerPicker extends StatefulWidget {
  const EmojiStickerPicker({
    super.key,
    required this.repository,
    required this.onEmojiSelected,
    required this.onStickerSelected,
  });

  final TeleFastRepository repository;
  final void Function(String emoji) onEmojiSelected;
  final void Function(StickerItem sticker) onStickerSelected;

  @override
  State<EmojiStickerPicker> createState() => _EmojiStickerPickerState();
}

class _EmojiStickerPickerState extends State<EmojiStickerPicker> {
  int _tabIndex = 0; // 0 = Emoji, 1 = Stickers
  int _emojiCategoryIdx = 0;
  int _stickerSectionIdx = 0; // 0 = Favorites, 1 = Recent, 2+ = Packs

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<TeleFastColors>()!;

    return Container(
      height: 304,
      decoration: BoxDecoration(
        color: colors.iosCardBg,
        border: Border(top: BorderSide(color: colors.subtleBorder, width: 0.5)),
      ),
      child: Column(
        children: [
          Expanded(
            child: _tabIndex == 0
                ? _buildEmojiBody(theme, colors)
                : _buildStickersBody(theme, colors),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 4, 14, 8),
              child: Center(
                child: Container(
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(
                    color: colors.iosSearchFill,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _ModePill(
                        icon: Icons.emoji_emotions_outlined,
                        label: 'Emoji',
                        selected: _tabIndex == 0,
                        onTap: () => setState(() => _tabIndex = 0),
                      ),
                      const SizedBox(width: 4),
                      _ModePill(
                        icon: Icons.sticky_note_2_outlined,
                        label: 'Stickers',
                        selected: _tabIndex == 1,
                        onTap: () => setState(() => _tabIndex = 1),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEmojiBody(ThemeData theme, TeleFastColors colors) {
    final category = emojiCategories[_emojiCategoryIdx];
    return Column(
      children: [
        SizedBox(
          height: 38,
          child: ListView.builder(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            itemCount: emojiCategories.length,
            itemBuilder: (context, idx) {
              final cat = emojiCategories[idx];
              final selected = idx == _emojiCategoryIdx;
              return InkWell(
                borderRadius: BorderRadius.circular(10),
                onTap: () => setState(() => _emojiCategoryIdx = idx),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 11),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    border: Border(
                      bottom: BorderSide(
                        color: selected
                            ? theme.colorScheme.primary
                            : Colors.transparent,
                        width: 2.2,
                      ),
                    ),
                  ),
                  child: Text(cat.icon, style: const TextStyle(fontSize: 19)),
                ),
              );
            },
          ),
        ),
        Expanded(
          child: GridView.builder(
            padding: const EdgeInsets.all(8),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 8,
              mainAxisSpacing: 4,
              crossAxisSpacing: 4,
            ),
            itemCount: category.emojis.length,
            itemBuilder: (context, i) {
              final emoji = category.emojis[i];
              return InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: () => widget.onEmojiSelected(emoji),
                child: Center(
                  child: Text(emoji, style: const TextStyle(fontSize: 24)),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildStickersBody(ThemeData theme, TeleFastColors colors) {
    final repo = widget.repository;
    final sections = <(String, List<StickerItem>)>[
      if (repo.favoriteStickers.isNotEmpty) ('⭐ Favs', repo.favoriteStickers),
      if (repo.recentStickers.isNotEmpty) ('🕒 Recent', repo.recentStickers),
      for (final p in repo.stickerPacks) (p.title, p.stickers),
    ];

    if (sections.isEmpty) {
      return Center(
        child: Text(
          'Loading your Telegram sticker packs...',
          style: TextStyle(color: colors.secondaryText),
        ),
      );
    }

    final safeIdx = _stickerSectionIdx.clamp(0, sections.length - 1);
    final activeStickers = sections[safeIdx].$2;

    return Column(
      children: [
        SizedBox(
          height: 38,
          child: ListView.builder(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            itemCount: sections.length,
            itemBuilder: (context, idx) {
              final selected = idx == safeIdx;
              return Padding(
                padding: const EdgeInsets.only(right: 6),
                child: InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: () => setState(() => _stickerSectionIdx = idx),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: selected
                          ? theme.colorScheme.primary
                          : theme.colorScheme.primary.withValues(alpha: 0.10),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Text(
                      sections[idx].$1,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: selected
                            ? theme.colorScheme.onPrimary
                            : theme.colorScheme.onSurface,
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        Expanded(
          child: GridView.builder(
            padding: const EdgeInsets.all(8),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 4,
              mainAxisSpacing: 8,
              crossAxisSpacing: 8,
            ),
            itemCount: activeStickers.length,
            itemBuilder: (context, i) {
              final sticker = activeStickers[i];
              final path = sticker.localPath;
              final hasFile =
                  path != null && path.isNotEmpty && File(path).existsSync();
              return InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () => widget.onStickerSelected(sticker),
                child: Container(
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    color: theme.scaffoldBackgroundColor.withValues(alpha: 0.4),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: hasFile
                      ? Image.file(File(path), fit: BoxFit.contain)
                      : Center(
                          child: Text(
                            sticker.emoji,
                            style: const TextStyle(fontSize: 28),
                          ),
                        ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _ModePill extends StatelessWidget {
  const _ModePill({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
        decoration: BoxDecoration(
          color: selected
              ? theme.colorScheme.primary
              : theme.colorScheme.primary.withValues(alpha: 0.10),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 16,
              color: selected
                  ? theme.colorScheme.onPrimary
                  : theme.colorScheme.onSurface,
            ),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: selected
                    ? theme.colorScheme.onPrimary
                    : theme.colorScheme.onSurface,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
