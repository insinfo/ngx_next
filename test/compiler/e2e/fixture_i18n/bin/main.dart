import 'dart:convert';

import 'package:fixture/app.ngx.dart';
import 'package:fixture/translations.dart';
import 'package:ngx_next/core.dart';
import 'package:ngx_next/localize.dart';
import 'package:ngx_next/src/common/i18n/locale_data.dart' show LOCALE_ID, registerLocaleData;
import 'package:ngx_next/src/common/locales/fr.dart' show localeFr;
import 'package:ngx_next/src/common/locales/ro.dart' show localeRo;
import 'package:ngx_next/src/core/application_ref.dart' show createApplicationRef;
import 'package:ngx_next/src/platform/server/dom.dart';
import 'package:ngx_next/src/platform/server/inert_html.dart' show provideServerSanitization;
import 'package:ngx_next/src/platform/server/server_renderer.dart';

/// No trigger ever fires (`@defer (when ...)` only).
class NoTriggers extends DeferTriggers {
  @override
  void Function() onIdle(void Function() callback, {int? timeout}) => () {};

  @override
  void Function() onViewport(Object element, void Function() callback, Map<String, Object?>? options) => () {};
}

/// Records errors (`@boundary` blocks report the errors they catch).
class QuietErrorHandler extends ErrorHandler {
  @override
  void handleError(Object error, [StackTrace? stackTrace]) {}
}

String body(SDocument doc) => doc.body.outerHtml
    .replaceAll('<!---->', '')
    .replaceAll(RegExp(r' _ng(host|content)-[\w-]+=""'), '');

/// `bin/main.dart`: runtime translation (`loadTranslations`). `bin/main.dart inline`: the
/// translations inlined by `ngx build` (run with `-Dngx.locale=fr`). `bin/main.dart json`: prints
/// the translations as a JSON translation file.
Future<void> main(List<String> args) async {
  if (args.isNotEmpty && args.first == 'json') {
    print(jsonEncode(<String, Object>{'locale': 'fr', 'translations': frTranslations()}));
    return;
  }
  if (args.isEmpty) loadTranslations(frTranslations());
  // Inline builds select the locale with `-Dngx.locale` (`$localize.locale`): its data must be
  // registered, as the Angular CLI does for localized builds.
  registerLocaleData(localeFr);
  final doc = SDocument();
  doc.body.appendChild(SElement('app-root'));
  final app = await createApplicationRef(
    renderer: ServerRenderer(doc),
    platformId: 'browser',
    document: doc,
    providers: [
      ValueProvider(DeferTriggers, NoTriggers()),
      ValueProvider(ErrorHandler, QuietErrorHandler()),
      ...provideServerSanitization(),
    ],
  );
  final ref = app.bootstrap(AppNgDef);
  await app.whenStable();
  print(body(doc));
  print('---');

  final c = ref.instance;
  c.name.set('John');
  c.count.set(1);
  c.visible.set(false);
  c.items.set(<int>[]);
  c.animal.set('dog');
  c.missing.set('xyz');
  await app.whenStable();
  print(body(doc));
  print('---');

  c.count.set(4);
  c.visible.set(true);
  c.loaded.set(true);
  await app.whenStable();
  await Future<void>.delayed(const Duration(milliseconds: 20));
  await app.whenStable();
  print(body(doc));
  print('---');

  c.count.set(0);
  c.items.set(<int>[2, 1]);
  await app.whenStable();
  print(body(doc));
  print('---');

  // Plural cases with the rules of LOCALE_ID ("ro": one / few / other).
  registerLocaleData(localeRo);
  final pluralDoc = SDocument();
  pluralDoc.body.appendChild(SElement('plural-app'));
  final pluralApp = await createApplicationRef(
    renderer: ServerRenderer(pluralDoc),
    platformId: 'browser',
    document: pluralDoc,
    providers: [ValueProvider(LOCALE_ID, 'ro'), ...provideServerSanitization()],
  );
  final plural = pluralApp.bootstrap(PluralAppNgDef);
  final cases = <String>[];
  for (final n in [0, 3, 1, 10, 20, 0]) {
    plural.instance.count.set(n);
    await pluralApp.whenStable();
    cases.add(pluralDoc.body.textContent);
  }
  print(cases.join('|'));
}
