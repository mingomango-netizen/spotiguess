const _plain = {
  'a': 'àáâãäåāăąǎ', 'c': 'çćĉċč', 'd': 'ďđð', 'e': 'èéêëēĕėęě', 'g': 'ĝğġģ', 'h': 'ĥħ',
  'i': 'ìíîïĩīĭįıǐ', 'j': 'ĵ', 'k': 'ķ', 'l': 'ĺļľŀł', 'n': 'ñńņňŉ', 'o': 'òóôõöøōŏőǒ',
  'r': 'ŕŗř', 's': 'śŝşšș', 't': 'ţťŧț', 'u': 'ùúûüũūŭůűųǔ', 'w': 'ŵ', 'y': 'ýÿŷ', 'z': 'źżž',
  'ae': 'æ', 'oe': 'œ', 'ss': 'ß', 'th': 'þ',
  "'": '’‘ʼ´`′', '"': '“”„«»', '-': '‐‑‒–—−', '...': '…',
  // Accents written as separate characters.
  '': '\u0300\u0301\u0302\u0303\u0304\u0306\u0307\u0308\u030a\u030b\u030c\u0323\u0327\u0328',
};

final Map<int, String> _map = {
  for (final e in _plain.entries)
    for (final r in e.value.runes) r: e.key,
};

/// Lower-cases text and swaps accents and fancy punctuation for what people
/// type, so "beyonce" finds "Beyoncé" and "don't" finds "Don’t".
String foldText(String s) {
  final out = StringBuffer();
  for (final r in s.toLowerCase().runes) {
    final p = _map[r];
    p == null ? out.writeCharCode(r) : out.write(p);
  }
  return out.toString();
}
