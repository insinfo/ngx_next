// The locale of the formatting pipes of AngularDart created in code.
//
// ngdart's are const and format in `Intl.defaultLocale`, a global, so
// applications also create them where nothing is injected: in a method, a
// service or a constant.
library;

import '../../common/i18n/locale_data.dart' show LOCALE_ID, getGlobalLocale;
import '../../core/di/injector.dart' show getCurrentInjector;

/// The `LOCALE_ID` of the last AngularDart application started.
String? applicationLocale;

/// The locale to format in without an injected `LOCALE_ID`.
String pipeLocale() =>
    getCurrentInjector()?.get<String?>(LOCALE_ID, optional: true) ?? applicationLocale ?? getGlobalLocale();
