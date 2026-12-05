// Ported from angular/packages/localize/tools/test/diagnostics_spec.ts

import 'package:ngx_next/src/localize/tools/tools.dart';
import 'package:test/test.dart';

import 'helpers.dart';

void main() {
  describe('Diagnostics', () {
    describe('formatDiagnostics', () {
      it('should just return the message passed in if there are no errors nor warnings',
          () {
        final diagnostics = Diagnostics();
        expect(diagnostics.formatDiagnostics('This is a message'),
            equals('This is a message'));
      });

      it('should return a string with all the errors listed', () {
        final diagnostics = Diagnostics();
        diagnostics.error('Error 1');
        diagnostics.error('Error 2');
        diagnostics.error('Error 3');
        expect(
            diagnostics.formatDiagnostics('This is a message'),
            equals(
                'This is a message\nERRORS:\n - Error 1\n - Error 2\n - Error 3'));
      });

      it('should return a string with all the warnings listed', () {
        final diagnostics = Diagnostics();
        diagnostics.warn('Warning 1');
        diagnostics.warn('Warning 2');
        diagnostics.warn('Warning 3');
        expect(
            diagnostics.formatDiagnostics('This is a message'),
            equals(
                'This is a message\nWARNINGS:\n - Warning 1\n - Warning 2\n - Warning 3'));
      });

      it('should return a string with all the errors and warnings listed', () {
        final diagnostics = Diagnostics();
        diagnostics.warn('Warning 1');
        diagnostics.warn('Warning 2');
        diagnostics.error('Error 1');
        diagnostics.error('Error 2');
        diagnostics.warn('Warning 3');
        diagnostics.error('Error 3');
        expect(
            diagnostics.formatDiagnostics('This is a message'),
            equals(
                'This is a message\nERRORS:\n - Error 1\n - Error 2\n - Error 3\nWARNINGS:\n - Warning 1\n - Warning 2\n - Warning 3'));
      });
    });
  });
}
