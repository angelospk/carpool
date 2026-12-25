/// Greek place names in Latin letters, for the white line under a sign
/// (simplified ELOT 743, the road-sign style).
String latin(String greek) {
  const pairs = {
    'ου': 'ou', 'αι': 'ai', 'ει': 'ei', 'οι': 'oi', 'ευ': 'ef', 'αυ': 'af',
    'μπ': 'b', 'ντ': 'd', 'γκ': 'g', 'γγ': 'ng', 'τσ': 'ts', 'τζ': 'tz',
  };
  const single = {
    'α': 'a', 'β': 'v', 'γ': 'g', 'δ': 'd', 'ε': 'e', 'ζ': 'z', 'η': 'i',
    'θ': 'th', 'ι': 'i', 'κ': 'k', 'λ': 'l', 'μ': 'm', 'ν': 'n', 'ξ': 'x',
    'ο': 'o', 'π': 'p', 'ρ': 'r', 'σ': 's', 'ς': 's', 'τ': 't', 'υ': 'y',
    'φ': 'f', 'χ': 'ch', 'ψ': 'ps', 'ω': 'o',
  };
  const accents = {
    'ά': 'α', 'έ': 'ε', 'ή': 'η', 'ί': 'ι', 'ό': 'ο', 'ύ': 'υ', 'ώ': 'ω',
    'ϊ': 'ι', 'ϋ': 'υ', 'ΐ': 'ι', 'ΰ': 'υ',
  };
  final plain = greek.toLowerCase().split('').map((c) => accents[c] ?? c).join();
  final out = StringBuffer();
  var i = 0;
  var startOfWord = true;
  while (i < plain.length) {
    String? piece;
    if (i + 1 < plain.length) piece = pairs[plain.substring(i, i + 2)];
    final step = piece == null ? 1 : 2;
    piece ??= single[plain[i]] ?? plain[i];
    if (startOfWord && piece.isNotEmpty) {
      piece = piece[0].toUpperCase() + piece.substring(1);
    }
    out.write(piece);
    startOfWord = piece.trim().isEmpty || piece == '-';
    i += step;
  }
  return out.toString();
}
