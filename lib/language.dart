/// Writing systems we can recognise in song titles, artists and albums.
/// (We look at the characters, so a Japanese song with a romanised title
/// like "Sakura" can't be detected.)
enum Script {
  japanese('Japanese (kana)', 'Japanese'),
  han('Chinese / Japanese characters (hanzi, kanji)', 'Kanji / Hanzi'),
  korean('Korean (hangul)', 'Korean'),
  cyrillic('Cyrillic (Russian, Ukrainian...)', 'Cyrillic'),
  arabic('Arabic / Persian', 'Arabic'),
  hebrew('Hebrew', 'Hebrew'),
  greek('Greek', 'Greek'),
  thai('Thai', 'Thai'),
  devanagari('Hindi (Devanagari)', 'Hindi');

  final String label;
  final String short;
  const Script(this.label, this.short);
}

Script? _scriptOf(int c) {
  if ((c >= 0x3040 && c <= 0x30FF) || (c >= 0x31F0 && c <= 0x31FF) || (c >= 0xFF66 && c <= 0xFF9F)) {
    return Script.japanese;
  }
  if ((c >= 0x4E00 && c <= 0x9FFF) || (c >= 0x3400 && c <= 0x4DBF) || (c >= 0xF900 && c <= 0xFAFF)) {
    return Script.han;
  }
  if ((c >= 0xAC00 && c <= 0xD7AF) || (c >= 0x1100 && c <= 0x11FF) || (c >= 0x3130 && c <= 0x318F)) {
    return Script.korean;
  }
  if (c >= 0x0400 && c <= 0x052F) return Script.cyrillic;
  if ((c >= 0x0600 && c <= 0x06FF) || (c >= 0x0750 && c <= 0x077F) || (c >= 0xFB50 && c <= 0xFDFF) || (c >= 0xFE70 && c <= 0xFEFC)) {
    return Script.arabic;
  }
  if (c >= 0x0590 && c <= 0x05FF) return Script.hebrew;
  if (c >= 0x0370 && c <= 0x03FF) return Script.greek;
  if (c >= 0x0E00 && c <= 0x0E7F) return Script.thai;
  if (c >= 0x0900 && c <= 0x097F) return Script.devanagari;
  return null;
}

/// All writing systems that appear in the text.
Set<Script> detectScripts(String text) {
  final out = <Script>{};
  for (final r in text.runes) {
    final s = _scriptOf(r);
    if (s != null) out.add(s);
  }
  return out;
}
