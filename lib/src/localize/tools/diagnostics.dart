// Ported from angular/packages/localize/tools/src/diagnostics.ts
//
// Copyright Google LLC All Rights Reserved.
//
// Use of this source code is governed by an MIT-style license that can be
// found in the LICENSE file at https://angular.dev/license

/// How to handle potential diagnostics.
enum DiagnosticHandlingStrategy { error, warning, ignore }

/// The type of a collected diagnostic message.
enum DiagnosticType { warning, error }

/// A collected diagnostic (TS: `{type: 'warning' | 'error'; message: string}`).
class DiagnosticMessage {
  const DiagnosticMessage(this.type, this.message);

  final DiagnosticType type;
  final String message;

  @override
  bool operator ==(Object other) =>
      other is DiagnosticMessage &&
      other.type == type &&
      other.message == message;

  @override
  int get hashCode => Object.hash(type, message);

  @override
  String toString() => '{type: ${type.name}, message: $message}';
}

/// This class is used to collect and then report warnings and errors that occur during the
/// execution of the tools.
class Diagnostics {
  final List<DiagnosticMessage> messages = <DiagnosticMessage>[];

  bool get hasErrors => messages.any((m) => m.type == DiagnosticType.error);

  void add(DiagnosticHandlingStrategy type, String message) {
    switch (type) {
      case DiagnosticHandlingStrategy.error:
        messages.add(DiagnosticMessage(DiagnosticType.error, message));
      case DiagnosticHandlingStrategy.warning:
        messages.add(DiagnosticMessage(DiagnosticType.warning, message));
      case DiagnosticHandlingStrategy.ignore:
        break;
    }
  }

  void warn(String message) {
    messages.add(DiagnosticMessage(DiagnosticType.warning, message));
  }

  void error(String message) {
    messages.add(DiagnosticMessage(DiagnosticType.error, message));
  }

  void merge(Diagnostics other) {
    messages.addAll(other.messages);
  }

  String formatDiagnostics(String message) {
    final errors = [
      for (final d in messages)
        if (d.type == DiagnosticType.error) ' - ${d.message}',
    ];
    final warnings = [
      for (final d in messages)
        if (d.type == DiagnosticType.warning) ' - ${d.message}',
    ];
    if (errors.isNotEmpty) {
      message += '\nERRORS:\n${errors.join('\n')}';
    }
    if (warnings.isNotEmpty) {
      message += '\nWARNINGS:\n${warnings.join('\n')}';
    }
    return message;
  }
}
