import '../models/category.dart';

/// Result of categorizing a spoken transcript.
class CategorizationResult {
  final String categoryKey;
  final Urgency urgency;
  const CategorizationResult(this.categoryKey, this.urgency);
}

/// Rule-based, on-device query categorization for V1 (no LLM / backend).
///
/// Deliberately crude keyword matching across hi/bn/en. This is the obvious
/// upgrade point for V2 — swap [categorize] for an LLM call without touching
/// the rest of the app.
class Categorizer {
  /// Checked in order; "leave early" must win over plain "leave", and
  /// safety/health are checked first so they take precedence.
  static const List<MapEntry<String, List<String>>> _rules = [
    MapEntry('safety', [
      'danger', 'accident', 'fire', 'spark', 'unsafe', 'injury', 'injured',
      'खतरा', 'आग', 'दुर्घटना', 'चोट', 'असुरक्षित',
      'বিপদ', 'আগুন', 'দুর্ঘটনা', 'আঘাত', 'অনিরাপদ',
      'ಅಪಾಯ', 'ಬೆಂಕಿ', 'ಅಪಘಾತ', 'ಗಾಯ', // Kannada
      'ஆபத்து', 'நெருப்பு', 'விபத்து', 'காயம்', // Tamil
      'ప్రమాదం', 'మంట', 'గాయం', // Telugu
      'ବିପଦ', 'ନିଆଁ', 'ଦୁର୍ଘଟଣା', 'ଆଘାତ', // Odia
    ]),
    MapEntry('health', [
      'sick', 'unwell', 'ill', 'not feeling well', 'pain', 'fever', 'doctor',
      'tabiyat', 'tabeeyat', 'bimar', 'bimaar', 'bukhar', 'dard', 'doctor',
      'asusth', 'jor', 'shorir',
      'तबियत', 'तबीयत', 'बीमार', 'बुखार', 'दर्द', 'डॉक्टर',
      'অসুস্থ', 'জ্বর', 'ব্যথা', 'শরীর', 'ডাক্তার',
      'ಅಸ್ವಸ್ಥ', 'ಜ್ವರ', 'ನೋವು', 'ವೈದ್ಯ', // Kannada
      'உடல்நலமில்லை', 'காய்ச்சல்', 'வலி', 'மருத்துவர்', // Tamil
      'అనారోగ్యం', 'జ్వరం', 'నొప్పి', 'డాక్టర్', // Telugu
      'ଅସୁସ୍ଥ', 'ଜ୍ୱର', 'ଯନ୍ତ୍ରଣା', 'ଡାକ୍ତର', // Odia
    ]),
    MapEntry('early_exit', [
      'leave early', 'go early', 'early', 'jaldi jaana', 'jaldi',
      'जल्दी जाना', 'जल्दी', 'जल्द',
      'তাড়াতাড়ি', 'আগে চলে', 'তাড়াতাড়ি যাব',
      'ಬೇಗ ಹೋಗ', 'ಬೇಗ', // Kannada
      'சீக்கிரம்', 'முன்னதாக', // Tamil
      'త్వరగా', 'ముందుగా', // Telugu
      'ଶୀଘ୍ର', // Odia
    ]),
    MapEntry('leave', [
      'leave', 'holiday', 'day off', 'absent', 'chhutti', 'chutti',
      'छुट्टी', 'अवकाश',
      'ছুটি', 'অনুপস্থিত',
      'ರಜೆ', 'ಗೈರು', // Kannada
      'விடுப்பு', 'விடுமுறை', 'லீவ்', // Tamil
      'సెలవు', 'గైర్హాజరు', // Telugu
      'ଛୁଟି', 'ଅନୁପସ୍ଥିତ', // Odia
    ]),
    MapEntry('advance', [
      'advance', 'salary', 'loan', 'paisa', 'paise', 'money',
      'एडवांस', 'तनख्वाह', 'पैसा', 'पैसे', 'उधार',
      'অগ্রিম', 'বেতন', 'টাকা', 'ধার',
      'ಮುಂಗಡ', 'ಸಂಬಳ', 'ಹಣ', 'ಸಾಲ', // Kannada
      'முன்பணம்', 'சம்பளம்', 'பணம்', 'கடன்', // Tamil
      'అడ్వాన్స్', 'జీతం', 'డబ్బు', 'అప్పు', // Telugu
      'ଅଗ୍ରିମ', 'ଦରମା', 'ଟଙ୍କା', 'ଋଣ', // Odia
    ]),
  ];

  /// Categorizes [transcript]. Falls back to `other` with normal urgency.
  static CategorizationResult categorize(String transcript) {
    final text = transcript.toLowerCase();
    for (final rule in _rules) {
      for (final keyword in rule.value) {
        if (text.contains(keyword.toLowerCase())) {
          return CategorizationResult(rule.key, _urgencyFor(rule.key));
        }
      }
    }
    return const CategorizationResult('other', Urgency.normal);
  }

  static Urgency _urgencyFor(String key) =>
      (key == 'safety' || key == 'health') ? Urgency.high : Urgency.normal;

  static const Set<String> knownKeys = {
    'safety', 'health', 'early_exit', 'leave', 'advance', 'other',
  };

  /// Urgency for a known category key (used when the category comes from the LLM).
  static Urgency urgencyForCategory(String key) => _urgencyFor(key);

  /// A [CategorizationResult] from a known category key, else categorise [text].
  static CategorizationResult resolve(String? category, String text) =>
      (category != null && knownKeys.contains(category))
          ? CategorizationResult(category, _urgencyFor(category))
          : categorize(text);
}
