import 'package:fixture/app.ngx.dart';
import 'package:ngx_next/src/core/application_ref.dart';
import 'package:ngx_next/src/platform/server/dom.dart';
import 'package:ngx_next/src/platform/server/server_renderer.dart';

Future<void> main() async {
  final doc = SDocument();
  doc.body.appendChild(SElement('app-root'));
  final app = await createApplicationRef(renderer: ServerRenderer(doc), platformId: 'server', document: doc);
  final ref = app.bootstrap(AppNgDef);
  await app.whenStable();
  print(doc.body.outerHtml);
  print('---');
  final a = ref.instance;
  a.items.set(<String>[]);
  a.mode.set('b');
  a.user.set(null);
  a.hidden.set(true);
  a.big.set(false);
  a.width = null;
  a.title = 'Bye';
  app.tick();
  await app.whenStable();
  print(doc.body.outerHtml);
  print('---');
  print(doc.head.outerHtml);
}
