// Ported from angular/packages/localize/src/translate.ts
//
// Copyright Google LLC All Rights Reserved.
//
// Use of this source code is governed by an MIT-style license that can be
// found in the LICENSE file at https://angular.dev/license

import 'localize.dart';
import 'messages.dart';
import 'translations.dart' as utils;

/// Receives the warnings of the runtime [translate] function (TS: `console.warn`).
///
/// Defaults to `print`, which works on every platform; replace it to route the warnings to a
/// logger (or to silence them).
void Function(String message) localizeWarn = print;

/// Load translations for use by `$localize`, if doing runtime translation.
///
/// If the `$localize` tagged strings are not going to be replaced at compiled time, it is possible
/// to load a set of translations that will be applied to the `$localize` tagged strings at runtime,
/// in the browser.
///
/// Loading a new translation will overwrite a previous translation if it has the same `MessageId`.
///
/// Note that `$localize` messages are only processed once, when the tagged string is first
/// encountered, and does not provide dynamic language changing without refreshing the browser.
/// Loading new translations later in the application life-cycle will not change the translated text
/// of messages that have already been translated.
///
/// The message IDs and translations are in the same format as that rendered to "simple JSON"
/// translation files when extracting messages. In particular, placeholders in messages are
/// rendered using the `{$PLACEHOLDER_NAME}` syntax. For example the message from the following
/// template:
///
/// ```html
/// <div i18n>pre<span>inner-pre<b>bold</b>inner-post</span>post</div>
/// ```
///
/// would have the following form in the `translations` map:
///
/// ```
/// {
///   "2932901491976224757":
///      "pre{$START_TAG_SPAN}inner-pre{$START_BOLD_TEXT}bold{$CLOSE_BOLD_TEXT}inner-post{$CLOSE_TAG_SPAN}post"
/// }
/// ```
///
/// [translations] A map from message ID to translated message.
///
/// These messages are processed and added to a lookup based on their `MessageId`.
void loadTranslations(Map<MessageId, TargetMessage> translations) {
  // Ensure the translate function exists
  $localize.translate ??= translate;
  final store = $localize.TRANSLATIONS ??= <MessageId, utils.ParsedTranslation>{};
  translations.forEach((key, value) {
    store[key] = utils.parseTranslation(value);
  });
}

/// Remove all translations for `$localize`, if doing runtime translation.
///
/// All translations that had been loading into memory using `loadTranslations()` will be removed.
void clearTranslations() {
  $localize.translate = null;
  $localize.TRANSLATIONS = <MessageId, utils.ParsedTranslation>{};
}

/// Translate the text of the given message, using the loaded translations.
///
/// This function may reorder (or remove) substitutions as indicated in the matching translation.
/// When no translation matches (or it is invalid) a warning is reported through [localizeWarn] and
/// the source message is returned unchanged.
(TemplateStringsArray, List<Object?>) translate(
  TemplateStringsArray messageParts,
  List<Object?> substitutions,
) {
  try {
    return utils.translate(
      $localize.TRANSLATIONS ?? const <MessageId, utils.ParsedTranslation>{},
      messageParts,
      substitutions,
    );
  } catch (e) {
    localizeWarn(_errorMessage(e));
    return (messageParts, substitutions);
  }
}

String _errorMessage(Object e) => switch (e) {
      utils.MissingTranslationError(:final message) => message,
      utils.PlaceholderMismatchError(:final message) => message,
      StateError(:final message) => message,
      _ => e.toString(),
    };
