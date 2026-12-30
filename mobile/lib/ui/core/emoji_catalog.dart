class EmojiCategory {
  const EmojiCategory({
    required this.name,
    required this.icon,
    required this.emojis,
  });

  final String name;
  final String icon;
  final List<String> emojis;
}

const List<String> quickReactions = ['❤️', '👍', '🔥', '😂', '😮', '😢', '🎉', '🙏'];

const List<EmojiCategory> emojiCategories = [
  EmojiCategory(
    name: 'Smileys',
    icon: '😀',
    emojis: [
      '😀', '😃', '😄', '😁', '😆', '😅', '🤣', '😂', '🙂', '😉', '😊', '😇',
      '🥰', '😍', '🤩', '😘', '😋', '😛', '😜', '🤪', '😝', '🤗', '🤭', '🤫',
      '🤔', '🫡', '🤐', '🤨', '😐', '😑', '😶', '😏', '😒', '🙄', '😬', '😌',
      '😔', '😪', '😴', '😷', '🤒', '🤕', '🤢', '🤮', '🥵', '🥶', '🥴', '😵',
      '🤯', '🤠', '🥳', '🥸', '😎', '🤓', '🧐', '😕', '😟', '🙁', '😮', '😯',
      '😲', '😳', '🥺', '🥹', '😦', '😧', '😨', '😰', '😥', '😢', '😭', '😱',
      '😖', '😣', '😞', '😓', '😩', '😫', '🥱', '😤', '😡', '😠', '🤬', '💀',
    ],
  ),
  EmojiCategory(
    name: 'Gestures',
    icon: '👋',
    emojis: [
      '👋', '🤚', '🖐️', '✋', '🖖', '👌', '🤌', '🤏', '✌️', '🤞', '🫰', '🤟',
      '🤘', '🤙', '👈', '👉', '👆', '👇', '☝️', '👍', '👎', '✊', '👊', '🤛',
      '🤜', '👏', '🙌', '🫶', '👐', '🤲', '🤝', '🙏', '✍️', '💅', '💪', '🫡',
    ],
  ),
  EmojiCategory(
    name: 'Hearts',
    icon: '❤️',
    emojis: [
      '❤️', '🧡', '💛', '💚', '💙', '💜', '🖤', '🤍', '🤎', '💔', '❤️‍🔥', '💕',
      '💞', '💓', '💗', '💖', '💘', '💝', '✨', '🌟', '⭐', '🔥', '💥', '💯',
      '💢', '💬', '💭', '⚡', '🎉', '🎊', '🏆', '🥇', '✅', '❌', '⚠️', '🚀',
    ],
  ),
  EmojiCategory(
    name: 'Nature',
    icon: '🌿',
    emojis: [
      '🐶', '🐱', '🐭', '🐹', '🐰', '🦊', '🐻', '🐼', '🐨', '🐯', '🦁', '🐸',
      '🐵', '🐧', '🐦', '🦋', '🐝', '🦀', '🐙', '🐬', '🐳', '🌸', '🌺', '🌻',
      '🌹', '🌷', '🌱', '🌲', '🌳', '🌴', '🌵', '🍀', '🍁', '🌍', '🌙', '☀️',
    ],
  ),
  EmojiCategory(
    name: 'Food',
    icon: '🍕',
    emojis: [
      '🍎', '🍊', '🍋', '🍉', '🍇', '🍓', '🍒', '🍑', '🥭', '🍍', '🥑', '🌶️',
      '🥐', '🍔', '🍟', '🍕', '🌭', '🌮', '🌯', '🍣', '🍜', '🍝', '🍛', '🍩',
      '🍪', '🎂', '🍰', '🧁', '🍫', '🍿', '☕', '🍵', '🧋', '🍺', '🍷', '🥂',
    ],
  ),
  EmojiCategory(
    name: 'Objects',
    icon: '💻',
    emojis: [
      '💻', '🖥️', '⌨️', '🖱️', '📱', '📷', '🎥', '🎧', '🎮', '🕹️', '🎵', '🎶',
      '📚', '📖', '📝', '✏️', '📌', '📎', '🔒', '🔑', '🛠️', '⚙️', '🧪', '🧬',
      '💡', '🔦', '📦', '🎁', '🎈', '🧭', '⏰', '📅', '📊', '📈', '💼', '✈️',
    ],
  ),
  EmojiCategory(
    name: 'Flags',
    icon: '🇵🇪',
    emojis: [
      '🇵🇪', '🇺🇸', '🇪🇸', '🇲🇽', '🇦🇷', '🇨🇴', '🇨🇱', '🇧🇷', '🇬🇧', '🇫🇷', '🇩🇪', '🇮🇹',
      '🇯🇵', '🇰🇷', '🇨🇦', '🇦🇺', '🇺🇦', '🇵🇱', '🇳🇱', '🇸🇪', '🇨🇭', '🇵🇹', '🇺🇾', '🇪🇨',
    ],
  ),
];

const Map<String, String> _emoticonReplacements = {
  ':)': '😊',
  ':-)': '😊',
  ':D': '😃',
  ':-D': '😃',
  'xD': '😆',
  'XD': '😆',
  ';)': '😉',
  ';-)': '😉',
  ':(': '😞',
  ':-(': '😞',
  ":'(": '😢',
  ':P': '😛',
  ':p': '😛',
  ';P': '😜',
  ';p': '😜',
  ':O': '😮',
  ':o': '😮',
  ':/': '😕',
  ':|': '😐',
  'B)': '😎',
  ':*': '😘',
  '<3': '❤️',
  '</3': '💔',
  ':3': '😺',
  '^^': '😁',
  '(y)': '👍',
  '(n)': '👎',
};

/// Auto-replace classic emoticons when the user types a trailing space (`:) ` -> `😊 `).
String? applyEmojiAutoReplace(String text) {
  if (!text.endsWith(' ')) return null;
  final withoutSpace = text.substring(0, text.length - 1);
  final lastWs = withoutSpace.lastIndexOf(RegExp(r'\s'));
  final start = lastWs < 0 ? 0 : lastWs + 1;
  final token = withoutSpace.substring(start);
  final replacement = _emoticonReplacements[token];
  if (replacement == null) return null;
  return '${text.substring(0, start)}$replacement ';
}

/// Extract `(:index, keyword)` if text ends with `:keyword` (2..24 ASCII chars).
(int, String)? extractEmojiKeywordQuery(String text) {
  final colonIdx = text.lastIndexOf(':');
  if (colonIdx < 0) return null;
  if (colonIdx > 0 && !RegExp(r'\s').hasMatch(text[colonIdx - 1])) {
    return null;
  }
  final q = text.substring(colonIdx + 1);
  if (q.length < 2 || q.length > 24) return null;
  if (!RegExp(r'^[A-Za-z0-9_-]+$').hasMatch(q)) return null;
  return (colonIdx, q);
}

const List<(String, String)> _keywordTable = [
  ('🔥', 'fire'),
  ('🔥', 'fuego'),
  ('❤️', 'heart'),
  ('❤️', 'amor'),
  ('❤️', 'corazon'),
  ('💕', 'two_hearts'),
  ('💔', 'broken_heart'),
  ('😊', 'smile'),
  ('😊', 'feliz'),
  ('😂', 'joy'),
  ('😂', 'risa'),
  ('🤣', 'rofl'),
  ('😉', 'wink'),
  ('😍', 'love'),
  ('😘', 'kiss'),
  ('😘', 'beso'),
  ('😎', 'cool'),
  ('🤔', 'thinking'),
  ('🥺', 'pleading'),
  ('😢', 'cry'),
  ('😭', 'sob'),
  ('😡', 'angry'),
  ('🥳', 'party'),
  ('🥳', 'fiesta'),
  ('💀', 'skull'),
  ('👍', 'thumbsup'),
  ('👍', 'ok'),
  ('👎', 'thumbsdown'),
  ('👏', 'clap'),
  ('🙏', 'pray'),
  ('🙏', 'gracias'),
  ('💪', 'muscle'),
  ('👋', 'wave'),
  ('👋', 'hola'),
  ('✨', 'sparkles'),
  ('⚡', 'zap'),
  ('🚀', 'rocket'),
  ('🎉', 'tada'),
  ('💯', '100'),
  ('✅', 'check'),
  ('❌', 'cross'),
  ('🦀', 'rust'),
  ('💻', 'laptop'),
  ('☕', 'coffee'),
  ('☕', 'cafe'),
  ('🍕', 'pizza'),
  ('🍺', 'beer'),
  ('🇵🇪', 'peru'),
  ('🇪🇸', 'spain'),
  ('🇲🇽', 'mexico'),
  ('🇺🇸', 'usa'),
];

List<(String, String)> suggestEmojisForKeyword(String query) {
  final lower = query.toLowerCase();
  final hits = <(String, String)>[];
  for (final item in _keywordTable) {
    if (item.$2.startsWith(lower) || item.$2.contains(lower)) {
      hits.add(item);
      if (hits.length >= 8) break;
    }
  }
  return hits;
}

/// Returns `true` if `text` consists strictly of 1..=3 emojis (with optional spaces),
/// matching TeleFast Desktop's borderless jumbo emoji messages.
bool isJumboEmojiMessage(String text) {
  final trimmed = text.trim();
  if (trimmed.isEmpty) return false;
  // Reject any ASCII letters, digits, or standard punctuation.
  if (RegExp(r'[A-Za-z0-9.,!?;:()\[\]{}<>/\\@#$%^&*_+=|~`"\x27-]').hasMatch(trimmed)) {
    return false;
  }
  // Split roughly by whitespace and ZWJ/modifier-aware emoji sequences.
  final stripped = trimmed.replaceAll(RegExp(r'\s+'), '');
  final runes = stripped.runes.toList();
  if (runes.isEmpty || runes.length > 14) return false;

  var baseCount = 0;
  var afterZwj = false;
  for (final r in runes) {
    if (r == 0x200D) {
      afterZwj = true;
      continue;
    }
    if (r == 0xFE0F || r == 0xFE0E || (r >= 0x1F3FB && r <= 0x1F3FF)) {
      continue;
    }
    final isEmojiCodepoint =
        (r >= 0x1F300 && r <= 0x1FAFF) ||
        (r >= 0x2600 && r <= 0x27BF) ||
        (r >= 0x1F1E6 && r <= 0x1F1FF);
    if (!isEmojiCodepoint) return false;
    if (!afterZwj) {
      baseCount++;
    }
    afterZwj = false;
  }
  // Regional indicator flag pairs count as 2 codepoints per flag.
  final effective = runes.every((r) => r >= 0x1F1E6 && r <= 0x1F1FF)
      ? (baseCount / 2).ceil()
      : baseCount;
  return effective >= 1 && effective <= 3;
}
