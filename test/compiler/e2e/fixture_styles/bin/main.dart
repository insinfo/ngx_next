import 'package:fixture/app.ngx.dart';
import 'package:ngx_next/src/core/application_ref.dart' show createApplicationRef;
import 'package:ngx_next/src/platform/server/html_document.dart';
import 'package:ngx_next/src/platform/server/render.dart';
import 'package:ngx_next/src/platform/server/server_renderer.dart';

Future<void> main() async {
  // Server: styles in the head with `ng-app-id` and the CSP nonce, shadow
  // DOM rendered as emulated.
  final html = await renderApplication(AppRootNgDef,
      document: '<!DOCTYPE html><html><head><title>t</title></head>'
          '<body><app-root ngCspNonce="n0nce"></app-root></body></html>');
  print(html);
  print('---');

  // Browser platform over the server output: styles rendered on the server
  // are reused, shadow roots attached.
  final doc = parseDocument(html);
  final app = await createApplicationRef(renderer: ServerRenderer(doc), platformId: 'browser', document: doc);
  final ref = app.bootstrap(AppRootNgDef);
  await app.whenStable();
  print(doc.serialize());
  print('---');

  // The last <plain-note> goes away with its styles.
  ref.instance.showNote.set(false);
  await app.whenStable();
  print(doc.serialize());
}
