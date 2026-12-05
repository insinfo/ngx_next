/// The ngx `$localize` runtime (port of `@angular/localize`).
///
/// * [$localize] tags messages produced by the ngx compiler for runtime translation.
/// * [loadTranslations] / [clearTranslations] manage the translations used at runtime.
/// * The ICU API ([parseIcuText], [renderIcuText], [IcuMessage], ...) selects and renders ICU
///   (plural / select) cases with the locale plural rules.
///
/// The remaining exports mirror the `ɵ`-prefixed private API of `@angular/localize` (used by the
/// ngx tooling: extraction, translation file loading, compile-time translation).
library;

export 'src/localize/icu.dart'
    show
        IcuCase,
        IcuMessage,
        IcuNode,
        IcuPlaceholderRef,
        IcuPluralFn,
        IcuText,
        IcuType,
        getPluralCase,
        parseIcuMessage,
        parseIcuText,
        pluralFnForLocale,
        renderIcuText;
export 'src/localize/localize.dart' show $localize, LocalizeFn, TranslateFn, stripBlock;
export 'src/localize/message_id.dart' show computeMsgId, fingerprint;
export 'src/localize/messages.dart'
    show
        BLOCK_MARKER,
        ID_SEPARATOR,
        LEGACY_ID_INDICATOR,
        MEANING_SEPARATOR,
        MessageId,
        MessageMetadata,
        ParsedMessage,
        ParsedPlaceholder,
        SourceLocation,
        SourceMessage,
        SourcePosition,
        TargetMessage,
        TemplateStringsArray,
        computePlaceholderName,
        findEndOfBlock,
        parseMessage,
        parseMetadata,
        parsePlaceholder,
        splitBlock;
export 'src/localize/translate.dart' show clearTranslations, loadTranslations, localizeWarn;
export 'src/localize/translations.dart'
    show
        MissingTranslationError,
        ParsedTranslation,
        ParsedTranslations,
        PlaceholderMismatchError,
        describeMessage,
        isMissingTranslationError,
        makeParsedTranslation,
        makeTemplateObject,
        parseTranslation,
        translate;
