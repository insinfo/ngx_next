// Ported from angular/packages/localize/tools/src/extract/duplicates.ts
//
// Copyright Google LLC All Rights Reserved.
//
// Use of this source code is governed by an MIT-style license that can be
// found in the LICENSE file at https://angular.dev/license

import '../../messages.dart';
import '../diagnostics.dart';
import '../path_utils.dart';
import '../source_file_utils.dart';

/// Check each of the given [messages] to find those that have the same id but different message
/// text. Add diagnostics messages for each of these duplicate messages to the returned
/// [Diagnostics] object (as necessary).
Diagnostics checkDuplicateMessages(
  List<ParsedMessage> messages,
  DiagnosticHandlingStrategy duplicateMessageHandling,
  String basePath,
) {
  final diagnostics = Diagnostics();
  if (duplicateMessageHandling == DiagnosticHandlingStrategy.ignore)
    return diagnostics;

  final messageMap = <MessageId, List<ParsedMessage>>{};
  for (final message in messages) {
    (messageMap[message.id] ??= <ParsedMessage>[]).add(message);
  }

  for (final duplicates in messageMap.values) {
    if (duplicates.length <= 1) continue;
    if (duplicates.every((message) => message.text == duplicates[0].text))
      continue;

    final diagnosticMessage =
        'Duplicate messages with id "${duplicates[0].id}":\n'
        '${duplicates.map((message) => _serializeMessage(basePath, message)).join('\n')}';
    diagnostics.add(duplicateMessageHandling, diagnosticMessage);
  }

  return diagnostics;
}

/// Serialize the given [message] object into a string.
String _serializeMessage(String basePath, ParsedMessage message) {
  final location = message.location;
  if (location == null) {
    return '   - "${message.text}"';
  } else {
    final locationFile = relativePath(basePath, location.file);
    final locationPosition = serializeLocationPosition(location);
    return '   - "${message.text}" : $locationFile:$locationPosition';
  }
}
