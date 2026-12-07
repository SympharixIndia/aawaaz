import 'package:flutter_test/flutter_test.dart';

import 'package:aawaaz/l10n/prompts.dart';

void main() {
  group('Prompts', () {
    test('falls back to English for an unknown language', () {
      expect(Prompts.forLanguage('xx-XX').yes, Prompts.forLanguage('en-IN').yes);
    });

    test('statusSpeech reads the manager comment when present', () {
      final p = Prompts.forLanguage('en-IN');
      expect(p.statusSpeech('Approved for tomorrow'), 'Approved for tomorrow');
    });

    test('statusSpeech reads the pending message when there is no comment', () {
      final p = Prompts.forLanguage('en-IN');
      expect(p.statusSpeech(null), p.pending);
      expect(p.statusSpeech('   '), p.pending);
    });

    test('each supported language provides its own pending string', () {
      expect(Prompts.forLanguage('hi-IN').pending,
          isNot(Prompts.forLanguage('en-IN').pending));
      expect(Prompts.forLanguage('bn-IN').pending,
          isNot(Prompts.forLanguage('en-IN').pending));
    });

    test('myStatus: single request reads the one-request summary + reply', () {
      final p = Prompts.forLanguage('en-IN');
      final s = p.myStatus(
        total: 1,
        resolved: 1,
        latestText: 'I need leave',
        latestReply: 'Approved',
      );
      expect(s, contains(p.oneRequest));
      expect(s, contains('"I need leave"'));
      expect(s, contains('Approved'));
      expect(s, isNot(contains('{n}')));
    });

    test('myStatus: many requests fills n/r/p and falls back to pending', () {
      final p = Prompts.forLanguage('en-IN');
      final s = p.myStatus(
        total: 3,
        resolved: 1,
        latestText: 'salary advance',
        latestReply: null,
      );
      expect(s, contains('3'));
      expect(s, contains('1 resolved'));
      expect(s, contains('2 pending'));
      expect(s, contains(p.pending)); // no reply → pending
      expect(s, isNot(contains('{'))); // all placeholders replaced
    });
  });
}
