import 'package:e2e_showcase/app.ngx.dart';
import 'package:e2e_showcase/config.dart';
import 'package:ngx_next/browser.dart';

/// Set by the e2e harness for the client of a server-rendered page.
const bool hydrate = bool.fromEnvironment('e2e.hydrate');

Future<void> main() => bootstrapApplication(AppNgDef, providers: [
      ...appProviders,
      if (hydrate) provideClientHydration([withEventReplay()]),
    ]);
