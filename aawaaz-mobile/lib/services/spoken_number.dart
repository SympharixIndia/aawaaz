/// Turns a spoken/typed ticket number into an integer.
///
/// Handles what Android STT tends to return across hi-IN / bn-IN / en-IN:
///  - ASCII digits ("247")
///  - Indic numerals (Devanagari "२४७", Bengali "২৪৭")
///  - digit-by-digit number words ("two four seven", "दो चार सात", "দুই চার সাত")
///
/// Returns null if nothing usable is found (caller falls back to manual entry).
int? parseSpokenTicket(String input) {
  if (input.trim().isEmpty) return null;

  // 1) Map any Indic numerals to ASCII, keep other chars as-is.
  final mapped = StringBuffer();
  for (final rune in input.runes) {
    mapped.write(_indicDigit(rune) ?? String.fromCharCode(rune));
  }
  final text = mapped.toString();

  // 2) If there are digits now, use them.
  final digits = text.replaceAll(RegExp(r'[^0-9]'), '');
  if (digits.isNotEmpty) return int.tryParse(digits);

  // 3) Otherwise pull digit-by-digit number words *out of a sentence*, ignoring
  //    the surrounding words — e.g. "मेरा टिकट नंबर है एक" → 1, "ticket number one" → 1.
  //    Note the split set includes the Devanagari danda (।/॥) so "एक।" tokenises cleanly.
  final tokens = text.toLowerCase().split(RegExp(r'[\s,.।॥?!;:\-/]+'))
    ..removeWhere((t) => t.isEmpty);
  final buf = StringBuffer();
  for (final t in tokens) {
    final d = _wordDigits[t];
    if (d != null) buf.write(d); // keep number words, skip everything else
  }
  return buf.isEmpty ? null : int.tryParse(buf.toString());
}

/// Indic digit code points → '0'..'9' (Devanagari, Bengali, Kannada, Tamil,
/// Telugu, Odia).
String? _indicDigit(int rune) {
  if (rune >= 0x0966 && rune <= 0x096F) return '${rune - 0x0966}'; // Devanagari
  if (rune >= 0x09E6 && rune <= 0x09EF) return '${rune - 0x09E6}'; // Bengali
  if (rune >= 0x0CE6 && rune <= 0x0CEF) return '${rune - 0x0CE6}'; // Kannada
  if (rune >= 0x0BE6 && rune <= 0x0BEF) return '${rune - 0x0BE6}'; // Tamil
  if (rune >= 0x0C66 && rune <= 0x0C6F) return '${rune - 0x0C66}'; // Telugu
  if (rune >= 0x0B66 && rune <= 0x0B6F) return '${rune - 0x0B66}'; // Odia
  return null;
}

const Map<String, String> _wordDigits = {
  // English
  'zero': '0', 'oh': '0', 'o': '0',
  'one': '1', 'two': '2', 'three': '3', 'four': '4', 'five': '5',
  'six': '6', 'seven': '7', 'eight': '8', 'nine': '9',
  // Hindi (Devanagari)
  'शून्य': '0', 'एक': '1', 'दो': '2', 'तीन': '3', 'चार': '4',
  'पाँच': '5', 'पांच': '5', 'छह': '6', 'छे': '6', 'सात': '7', 'आठ': '8', 'नौ': '9',
  // Bengali
  'শূন্য': '0', 'এক': '1', 'দুই': '2', 'তিন': '3', 'চার': '4',
  'পাঁচ': '5', 'ছয়': '6', 'সাত': '7', 'আট': '8', 'নয়': '9',
  // Kannada
  'ಸೊನ್ನೆ': '0', 'ಒಂದು': '1', 'ಎರಡು': '2', 'ಮೂರು': '3', 'ನಾಲ್ಕು': '4',
  'ಐದು': '5', 'ಆರು': '6', 'ಏಳು': '7', 'ಎಂಟು': '8', 'ಒಂಬತ್ತು': '9',
  // Tamil
  'பூஜ்யம்': '0', 'ஒன்று': '1', 'இரண்டு': '2', 'மூன்று': '3', 'நான்கு': '4',
  'ஐந்து': '5', 'ஆறு': '6', 'ஏழு': '7', 'எட்டு': '8', 'ஒன்பது': '9',
  // Telugu
  'సున్నా': '0', 'ఒకటి': '1', 'రెండు': '2', 'మూడు': '3', 'నాలుగు': '4',
  'ఐదు': '5', 'ఆరు': '6', 'ఏడు': '7', 'ఎనిమిది': '8', 'తొమ్మిది': '9',
  // Odia
  'ଶୂନ୍ୟ': '0', 'ଏକ': '1', 'ଦୁଇ': '2', 'ତିନି': '3', 'ଚାରି': '4',
  'ପାଞ୍ଚ': '5', 'ଛଅ': '6', 'ସାତ': '7', 'ଆଠ': '8', 'ନଅ': '9',
};
