// The browser side of the fixture: compiled with dart2js by
// hydration_e2e_test.dart (the browser hydration DOM, event replay and
// incremental hydration only compile for the web).
import 'package:fixture/app.ngx.dart';
import 'package:ngx_next/browser.dart';

Future<void> main() async {
  await bootstrapApplication(AppNgDef, providers: [provideClientHydration([withEventReplay()])]);
  await bootstrapApplication(DeferRootNgDef, providers: [provideClientHydration()]);
}
