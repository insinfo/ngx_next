// Tests for `checkDuplicateMessages()` (angular/packages/localize/tools/src/extract/duplicates.ts).
//
// Upstream only covers it through the `extractTranslations()` integration spec
// (test/extract/integration/main_spec.ts, `[duplicateMessageHandling]`); the expected messages
// below are the ones asserted there.

import 'package:ngx_next/src/localize/tools/tools.dart';
import 'package:test/test.dart';

import 'helpers.dart';

void main() {
  describe('checkDuplicateMessages()', () {
    final messages = [
      mockMessage('message-1', ['message ', ' contents'], ['PH'],
          location: location('/root/test_files/duplicate.js', 4, 0, 4, 10)),
      mockMessage('message-2', ['message contents'], [],
          location: location('/root/test_files/duplicate.js', 5, 0, 5, 10)),
      mockMessage('message-2', ['different message contents'], [],
          location: location('/root/test_files/duplicate.js', 6, 0, 6, 10)),
      mockMessage('message-1', ['message ', ' contents'], ['PH']),
    ];
    const expected = 'Duplicate messages with id "message-2":\n'
        '   - "message contents" : test_files/duplicate.js:6\n'
        '   - "different message contents" : test_files/duplicate.js:7';

    it('should report an error if set to "error"', () {
      final diagnostics = checkDuplicateMessages(
          messages, DiagnosticHandlingStrategy.error, '/root');
      expect(diagnostics.messages,
          [DiagnosticMessage(DiagnosticType.error, expected)]);
      expect(
        diagnostics.formatDiagnostics('Failed to extract messages'),
        'Failed to extract messages\nERRORS:\n - $expected',
      );
    });

    it('should report a warning if set to "warning"', () {
      final diagnostics = checkDuplicateMessages(
          messages, DiagnosticHandlingStrategy.warning, '/root');
      expect(diagnostics.messages,
          [DiagnosticMessage(DiagnosticType.warning, expected)]);
    });

    it('should report nothing if set to "ignore"', () {
      final diagnostics = checkDuplicateMessages(
          messages, DiagnosticHandlingStrategy.ignore, '/root');
      expect(diagnostics.messages, isEmpty);
    });

    it('should not include a location for messages without one', () {
      final diagnostics = checkDuplicateMessages([
        mockMessage('a', ['x'], []),
        mockMessage('a', ['y'], [],
            location: location('/root/a.ts', 1, 0, 3, 1)),
      ], DiagnosticHandlingStrategy.error, '/root');
      expect(diagnostics.messages.single.message,
          'Duplicate messages with id "a":\n   - "x"\n   - "y" : a.ts:2,4');
    });
  });
}
