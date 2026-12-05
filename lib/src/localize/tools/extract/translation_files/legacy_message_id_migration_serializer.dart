// Ported from angular/packages/localize/tools/src/extract/translation_files/legacy_message_id_migration_serializer.ts
//
// Copyright Google LLC All Rights Reserved.
//
// Use of this source code is governed by an MIT-style license that can be
// found in the LICENSE file at https://angular.dev/license

import 'dart:convert';

import '../../../../compiler/i18n/js_compat.dart';
import '../../../messages.dart';
import '../../diagnostics.dart';
import 'translation_serializer.dart';

/// A translation serializer that generates the mapping file for the legacy message ID migration.
/// The file is used by the `localize-migrate` script to migrate existing translation files from
/// the legacy message IDs to the canonical ones.
class LegacyMessageIdMigrationSerializer implements TranslationSerializer {
  LegacyMessageIdMigrationSerializer(this._diagnostics);

  final Diagnostics _diagnostics;

  @override
  String serialize(List<ParsedMessage> messages) {
    var hasMessages = false;
    final mapping = <String, String>{};
    for (final message in messages) {
      if (_shouldMigrate(message)) {
        for (final legacyId in message.legacyIds!) {
          if (mapping.containsKey(legacyId)) {
            _diagnostics.warn('Detected duplicate legacy ID $legacyId.');
          }

          mapping[legacyId] = message.id;
          hasMessages = true;
        }
      }
    }

    if (!hasMessages) {
      _diagnostics.warn(
        'Could not find any legacy message IDs in source files while generating '
        'the legacy message migration file.',
      );
    }

    // JS object key order: integer-like ids first (ascending), then insertion order.
    final ordered = <String, String>{
      for (final key in jsObjectKeys(mapping)) key: mapping[key]!,
    };
    return const JsonEncoder.withIndent('  ').convert(ordered);
  }
}

/// Returns true if a message needs to be migrated.
bool _shouldMigrate(ParsedMessage message) {
  final customId = message.customId;
  final legacyIds = message.legacyIds;
  return (customId == null || customId.isEmpty) &&
      legacyIds != null &&
      legacyIds.isNotEmpty;
}
