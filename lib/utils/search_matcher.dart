/// Normalizes and matches search queries across gallery folders and media items.
class SolariumSearchMatcher {
  const SolariumSearchMatcher._();

  static const Map<int, String> _diacriticFold = <int, String>{
    0x00E0: 'a',
    0x00E1: 'a',
    0x00E2: 'a',
    0x00E3: 'a',
    0x00E4: 'a',
    0x00E5: 'a',
    0x0101: 'a',
    0x0103: 'a',
    0x0105: 'a',
    0x00E7: 'c',
    0x0107: 'c',
    0x0109: 'c',
    0x010B: 'c',
    0x010D: 'c',
    0x010F: 'd',
    0x0111: 'd',
    0x00E8: 'e',
    0x00E9: 'e',
    0x00EA: 'e',
    0x00EB: 'e',
    0x0113: 'e',
    0x0115: 'e',
    0x0117: 'e',
    0x0119: 'e',
    0x011B: 'e',
    0x011D: 'g',
    0x011F: 'g',
    0x0121: 'g',
    0x0123: 'g',
    0x0125: 'h',
    0x0127: 'h',
    0x00EC: 'i',
    0x00ED: 'i',
    0x00EE: 'i',
    0x00EF: 'i',
    0x0129: 'i',
    0x012B: 'i',
    0x012D: 'i',
    0x012F: 'i',
    0x0131: 'i',
    0x0135: 'j',
    0x0137: 'k',
    0x013A: 'l',
    0x013C: 'l',
    0x013E: 'l',
    0x0140: 'l',
    0x0142: 'l',
    0x00F1: 'n',
    0x0144: 'n',
    0x0146: 'n',
    0x0148: 'n',
    0x00F2: 'o',
    0x00F3: 'o',
    0x00F4: 'o',
    0x00F5: 'o',
    0x00F6: 'o',
    0x00F8: 'o',
    0x014D: 'o',
    0x014F: 'o',
    0x0151: 'o',
    0x0155: 'r',
    0x0157: 'r',
    0x0159: 'r',
    0x015B: 's',
    0x015D: 's',
    0x015F: 's',
    0x0161: 's',
    0x00DF: 'ss',
    0x0163: 't',
    0x0165: 't',
    0x0167: 't',
    0x00F9: 'u',
    0x00FA: 'u',
    0x00FB: 'u',
    0x00FC: 'u',
    0x0169: 'u',
    0x016B: 'u',
    0x016D: 'u',
    0x016F: 'u',
    0x0171: 'u',
    0x0173: 'u',
    0x0175: 'w',
    0x00FD: 'y',
    0x00FF: 'y',
    0x0177: 'y',
    0x017A: 'z',
    0x017C: 'z',
    0x017E: 'z',
  };

  static final RegExp _combiningMarks = RegExp(r'[\u0300-\u036f]');
  static final RegExp _separatorChars = RegExp(
    r'[_\-./\\,;:|()\[\]{}!?@#$%^&*+=~`"’‘]+',
  );
  static final RegExp _multiSpace = RegExp(r'\s+');

  static final Map<String, String> _normalizeCache = <String, String>{};
  static final Map<String, String> _compactCache = <String, String>{};

  static String normalize(String raw) {
    if (raw.isEmpty) return '';
    final cached = _normalizeCache[raw];
    if (cached != null) return cached;
    final result = _normalizeUncached(raw);
    if (_normalizeCache.length > 250000) _normalizeCache.clear();
    _normalizeCache[raw] = result;
    return result;
  }

  static String _normalizeUncached(String raw) {
    final stripped = raw.replaceAll(_combiningMarks, '').toLowerCase();
    final buffer = StringBuffer();
    for (final rune in stripped.runes) {
      final folded = _diacriticFold[rune];
      if (folded != null) {
        buffer.write(folded);
      } else {
        buffer.writeCharCode(rune);
      }
    }
    return buffer
        .toString()
        .replaceAll(_separatorChars, ' ')
        .replaceAll(_multiSpace, ' ')
        .trim();
  }

  static String compact(String normalized) {
    if (!normalized.contains(' ')) return normalized;
    final cached = _compactCache[normalized];
    if (cached != null) return cached;
    final result = normalized.replaceAll(' ', '');
    if (_compactCache.length > 250000) _compactCache.clear();
    _compactCache[normalized] = result;
    return result;
  }

  static bool matches(String query, Iterable<String?> candidates) {
    final normQuery = normalize(query);
    if (normQuery.isEmpty) return true;
    final compactQuery = compact(normQuery);
    final queryTokens = normQuery
        .split(' ')
        .where((token) => token.isNotEmpty)
        .toList(growable: false);

    final combinedBuffer = StringBuffer();
    for (final raw in candidates) {
      if (raw == null || raw.isEmpty) continue;
      final norm = normalize(raw);
      if (norm.isEmpty) continue;
      if (norm.contains(normQuery)) return true;
      if (compactQuery.isNotEmpty && compact(norm).contains(compactQuery)) {
        return true;
      }
      if (combinedBuffer.isNotEmpty) combinedBuffer.write(' ');
      combinedBuffer.write(norm);
    }

    if (queryTokens.isEmpty) return true;
    final haystack = combinedBuffer.toString();
    if (haystack.isEmpty) return false;
    if (compactQuery.isNotEmpty && compact(haystack).contains(compactQuery)) {
      return true;
    }
    for (final token in queryTokens) {
      if (!haystack.contains(token)) {
        return false;
      }
    }
    return true;
  }
}
