// Ported from angular/packages/localize/tools/src/extract/translation_files/arb_translation_serializer.ts
//
// Copyright Google LLC All Rights Reserved.
//
// Use of this source code is governed by an MIT-style license that can be
// found in the LICENSE file at https://angular.dev/license

import 'dart:convert';

import '../../../messages.dart';
import '../../path_utils.dart';
import 'translation_serializer.dart';
import 'utils.dart';

/// A translation serializer that can render JSON formatted as an Application Resource Bundle (ARB).
///
/// See https://github.com/google/app-resource-bundle/wiki/ApplicationResourceBundleSpecification
///
/// ```
/// {
///   "@@locale": "en-US",
///   "message-id": "Target message string",
///   "@message-id": {
///     "type": "text",
///     "description": "Some description text",
///     "x-locations": [
///       {
///         "start": {"line": 23, "column": 145},
///         "end": {"line": 24, "column": 53},
///         "file": "some/file.ts"
///       },
///       ...
///     ]
///   },
///   ...
/// }
/// ```
class ArbTranslationSerializer implements TranslationSerializer {
  ArbTranslationSerializer(this._sourceLocale, this._basePath);

  final String _sourceLocale;
  final String _basePath;

  @override
  String serialize(List<ParsedMessage> messages) {
    final messageGroups = consolidateMessages(messages, _getMessageId);

    final output =
        StringBuffer('{\n  "@@locale": ${jsonEncode(_sourceLocale)}');

    for (final duplicateMessages in messageGroups) {
      final message = duplicateMessages[0];
      final id = _getMessageId(message);
      output.write(_serializeMessage(id, message));
      output.write(_serializeMeta(
        id,
        message.description,
        message.meaning,
        [
          for (final m in duplicateMessages)
            if (m.location != null) m.location!,
        ],
      ));
    }

    output.write('\n}');

    return output.toString();
  }

  String _serializeMessage(String id, ParsedMessage message) =>
      ',\n  ${jsonEncode(id)}: ${jsonEncode(message.text)}';

  String _serializeMeta(
    String id,
    String? description,
    String? meaning,
    List<SourceLocation> locations,
  ) {
    final meta = <String>[];

    if (description != null && description.isNotEmpty) {
      meta.add('\n    "description": ${jsonEncode(description)}');
    }

    if (meaning != null && meaning.isNotEmpty) {
      meta.add('\n    "x-meaning": ${jsonEncode(meaning)}');
    }

    if (locations.isNotEmpty) {
      final locationStr = StringBuffer('\n    "x-locations": [');
      for (var i = 0; i < locations.length; i++) {
        locationStr
            .write((i > 0 ? ',\n' : '\n') + _serializeLocation(locations[i]));
      }
      locationStr.write('\n    ]');
      meta.add(locationStr.toString());
    }

    return meta.isNotEmpty
        ? ',\n  ${jsonEncode('@$id')}: {${meta.join(',')}\n  }'
        : '';
  }

  String _serializeLocation(SourceLocation location) {
    final start = location.start;
    final end = location.end;
    return [
      '      {',
      '        "file": ${jsonEncode(relativePath(_basePath, location.file))},',
      '        "start": { "line": "${start.line}", "column": "${start.column}" },',
      '        "end": { "line": "${end.line}", "column": "${end.column}" }',
      '      }',
    ].join('\n');
  }
}

String _getMessageId(ParsedMessage message) {
  final customId = message.customId;
  return customId != null && customId.isNotEmpty ? customId : message.id;
}
