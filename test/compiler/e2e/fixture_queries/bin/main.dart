import 'package:fixture/app.ngx.dart';
import 'package:ngx_next/src/platform/server/dom.dart';
import 'package:ngx_next/src/platform/server/render.dart';

Future<void> main() async {
  final doc = SDocument();
  doc.body.appendChild(SElement('app-root'));
  final app = await bootstrapServerApplication(doc);
  final ref = app.bootstrap(AppNgDef);
  await app.whenStable();
  final a = ref.instance;
  print(a.report());
  print(doc.body.outerHtml);
  print('---');
  a.show.set(false);
  a.names.set(<String>['y', 'z', 'w']);
  app.tick();
  await app.whenStable();
  print(a.report());
  print(doc.body.outerHtml);
  print('---');
  a.vcr!.createEmbeddedView<Object?>(a.tpl!, {r'$implicit': 'stamped'});
  app.tick();
  await app.whenStable();
  print(a.report());
  print(doc.body.outerHtml);
}
