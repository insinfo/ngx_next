import 'package:ngx_next/animations_browser.dart' show provideAnimationsAsync;
import 'package:ngx_next/common.dart';
import 'package:ngx_next/core.dart';
// TODO(e2e): import the locale from a public library once ngx_next exports
// the locales other than `en` (Angular's `@angular/common/locales/fr`).
import 'package:ngx_next/locales/fr.dart' show localeFr, localeFrExtra;

/// Set by the e2e harness for the localized build (`-c server-i18n`:
/// `localize` with the source locale and French), whose locale is that of
/// each build (its `LOCALE_ID` and locale data come from the build).
const bool _localized = bool.fromEnvironment('e2e.localize');

/// Providers shared by the browser (web/main.dart) and the server
/// (bin/server.dart, lib/main.server.dart) entry points. The app is built in
/// French: the templates' messages are translated at build time (`ngx build
/// --translation fr=i18n/messages.fr.json`, `-Dngx.locale=fr`) and the pipes
/// use the French locale data. `provideAnimationsAsync()` runs the
/// animations in the browser and disables them on the server.
final List<Object> appProviders = [
  provideAnimationsAsync(),
  if (!_localized) ...const [ValueProvider(LOCALE_ID, 'fr'), EnvironmentInitializer(_registerLocales)],
];

void _registerLocales() => registerLocaleData(localeFr, 'fr', localeFrExtra);
