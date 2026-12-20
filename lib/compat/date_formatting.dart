/// The date patterns of every language for the AngularDart `date` pipe:
/// replaces `package:intl/date_symbol_data_local.dart`.
library;

import '../src/compat/core/date_format.dart' show addCompatDatePatterns;
import '../src/compat/core/date_patterns_all.dart' show otherDatePatterns;

/// Adds the patterns of the languages that the `date` pipe does not have by
/// default (it has `ar`, `da`, `de`, `en`, `es`, `fi`, `fr`, `he`, `hu`, `it`,
/// `ja`, `pt`, `ro`, `sr`, `th` and `zh`).
///
/// All of them are added; the arguments are those of `package:intl`. The names
/// of the months and of the days come from the locale data, which has to be
/// registered too (`registerLocaleData(localeKo)`, with
/// `package:ngx_next/locales/ko.dart`).
Future<void> initializeDateFormatting([String? locale, String? ignored]) async {
  addCompatDatePatterns(otherDatePatterns);
}
