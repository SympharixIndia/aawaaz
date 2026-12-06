import 'package:flutter_test/flutter_test.dart';

import 'package:aawaaz/l10n/prompts.dart';

void main() {
  test('Prompts.forLanguage returns localized strings (falls back to English)', () {
    expect(Prompts.forLanguage('hi-IN').listening, 'सुन रहा हूँ…');
    expect(Prompts.forLanguage('bn-IN').listening, 'শুনছি…');
    expect(Prompts.forLanguage('en-IN').listening, 'Listening…');
    expect(Prompts.forLanguage('xx').listening, 'Listening…');
  });
}
