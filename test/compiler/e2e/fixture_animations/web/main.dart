// The fixture compiled for the browser (dart2js / dart2wasm): Web Animations
// driver, native animations platform and the deferred animation code of
// `provideAnimationsAsync()`.
import 'package:fixture/app.ngx.dart';
import 'package:ngx_next/animations_browser.dart';
import 'package:ngx_next/browser.dart';
import 'package:web/web.dart' as web;

Future<void> main() async {
  final eager = web.document.querySelector('#eager') != null;
  await bootstrapApplication(AppNgDef, providers: [if (eager) ...provideAnimations() else provideAnimationsAsync()]);
}
