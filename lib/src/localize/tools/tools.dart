// Barrel for the ports of `@angular/localize/tools` translation file formats: the serializers
// written by `ng extract-i18n` and the parsers/loader used by the translate step.
//
// Ported from angular/packages/localize/tools/src/{extract,translate}/translation_files.
// The Babel source-file plugins and the asset/source-file translation handlers are not ported.

export 'diagnostics.dart';
export 'extract/duplicates.dart';
export 'extract/translation_files/arb_translation_serializer.dart';
export 'extract/translation_files/format_options.dart';
export 'extract/translation_files/json_translation_serializer.dart';
export 'extract/translation_files/legacy_message_id_migration_serializer.dart';
export 'extract/translation_files/translation_serializer.dart';
export 'extract/translation_files/xliff1_translation_serializer.dart';
export 'extract/translation_files/xliff2_translation_serializer.dart';
export 'extract/translation_files/xmb_translation_serializer.dart';
export 'translate/translation_files/message_serialization/message_renderer.dart';
export 'translate/translation_files/message_serialization/message_serializer.dart';
export 'translate/translation_files/message_serialization/target_message_renderer.dart';
export 'translate/translation_files/translation_loader.dart';
export 'translate/translation_files/translation_parsers/arb_translation_parser.dart';
export 'translate/translation_files/translation_parsers/simple_json_translation_parser.dart';
export 'translate/translation_files/translation_parsers/translation_parser.dart';
export 'translate/translation_files/translation_parsers/xliff1_translation_parser.dart';
export 'translate/translation_files/translation_parsers/xliff2_translation_parser.dart';
export 'translate/translation_files/translation_parsers/xtb_translation_parser.dart';
