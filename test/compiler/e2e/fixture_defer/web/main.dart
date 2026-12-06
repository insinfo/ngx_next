// The browser entry point, compiled with dart2js by the test (code
// splitting of the `@defer` dependencies).
import 'package:fixture/app.ngx.dart';
import 'package:ngx_next/browser.dart';

Future<void> main() async {
  await bootstrapApplication(AppNgDef);
}
