// Ported from angular/packages/localize/tools/test/extract/translation_files/legacy_message_id_migration_serializer_spec.ts

// ignore_for_file: unused_import

import 'dart:convert';

import 'package:ngx_next/src/localize/messages.dart';
import 'package:ngx_next/src/localize/tools/extract/translation_files/icu_parsing.dart';
import 'package:ngx_next/src/localize/tools/tools.dart';
import 'package:test/test.dart';

import 'helpers.dart';

void main() {
  describe('LegacyMessageIdMigrationSerializer', () {
    late LegacyMessageIdMigrationSerializer serializer;

    setUp(() {
      serializer = LegacyMessageIdMigrationSerializer(Diagnostics());
    });

    it('should convert a set of parsed messages into a migration mapping file',
        () {
      final messages = [
        mockMessage('one', [], [],
            legacyIds: ['legacy-one', 'other-legacy-one']),
        mockMessage('two', [], [], legacyIds: ['legacy-two']),
        mockMessage('three', [], [],
            legacyIds: ['legacy-three', 'other-legacy-three']),
      ];
      final output = serializer.serialize(messages);
      expect(
          output.split('\n'),
          equals([
            '{',
            '  "legacy-one": "one",',
            '  "other-legacy-one": "one",',
            '  "legacy-two": "two",',
            '  "legacy-three": "three",',
            '  "other-legacy-three": "three"',
            '}',
          ]));
    });

    it('should not include messages that have a custom ID', () {
      final messages = [
        mockMessage('one', [], [], legacyIds: ['legacy-one']),
        mockMessage('two', [], [],
            legacyIds: ['legacy-two'], customId: 'custom-two'),
        mockMessage('three', [], [], legacyIds: ['legacy-three']),
      ];
      final output = serializer.serialize(messages);
      expect(
          output.split('\n'),
          equals([
            '{',
            '  "legacy-one": "one",',
            '  "legacy-three": "three"',
            '}',
          ]));
    });

    it('should not include messages that do not have legacy IDs', () {
      final messages = [
        mockMessage('one', [], [], legacyIds: ['legacy-one']),
        mockMessage('two', [], []),
        mockMessage('three', [], [], legacyIds: ['legacy-three']),
      ];
      final output = serializer.serialize(messages);
      expect(
          output.split('\n'),
          equals([
            '{',
            '  "legacy-one": "one",',
            '  "legacy-three": "three"',
            '}',
          ]));
    });

    it('should produce an empty file if none of the messages need to be migrated',
        () {
      final messages = [
        mockMessage('one', [], [],
            legacyIds: ['legacy-one'], customId: 'custom-one'),
        mockMessage('two', [], []),
        mockMessage('three', [], [], legacyIds: []),
      ];
      final output = serializer.serialize(messages);
      expect(output, '{}');
    });
  });
}
