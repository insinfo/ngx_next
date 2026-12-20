// The operators of an expression narrow the operands after them, as
// TypeScript does: `user && user.name`, `user ? user.name : ''`.
@Timeout(Duration(minutes: 4))
library;

import 'dart:io';

import 'package:ngx_next/src/cli/build.dart';
import 'package:test/test.dart';

import '../e2e/fixture_support.dart';

void main() {
  late Directory dir;
  late BuildStats stats;

  setUpAll(() {
    dir = setUpPackage({
      'pubspec.yaml': 'name: fixture\nenvironment:\n  sdk: ^3.6.0\n',
      'lib/app.dart': r'''
import 'package:ngx_next/core.dart';

class Address {
  String city = 'Rio';
}

class User {
  User(this.name);
  final String name;
  String? nick = 'nick';
  Address? address = Address();
  bool active = true;
}

@Directive(selector: '[host]', host: {'[title]': "user ? user.name : 'none'", '(click)': 'user && pick(user)'})
class Hosted {
  @Input('host')
  User? user;
  User? picked;
  void pick(User user) => picked = user;
}

@Component(
  selector: 'app-root',
  changeDetection: ChangeDetectionStrategy.eager,
  template: r"""@if (user && user.active) {[if]}@if (!user || !user.active) {[unless]}
[{{ user ? user.name : 'none' }}]
[{{ user == null ? 'none' : upper(user.name) }}]
[{{ user?.address ? user.address.city : 'nowhere' }}]
[{{ user && user.nick && upper(user.nick) }}]
@for (u of users; track $index) {[{{ u ? u.name : '-' }}]}
@let v = user;[{{ v !== null ? v.name.length : 0 }}]
<p [host]="user" (focus)="user && pick(user)"></p>""",
  imports: [Hosted],
)
class App {
  User? user = User('ana');
  List<User?> users = [User('bob'), null];
  @ViewChild(Hosted)
  Hosted? hosted;
  User? picked;
  String upper(String v) => v.toUpperCase();
  void pick(User user) => picked = user;
}
''',
      'bin/main.dart': r'''
import 'package:ngx_next/testing.dart';
import 'package:fixture/app.ngx.dart';

void main() {
  final fixture = TestBed.createComponent(AppNgDef)..detectChanges();
  void show() => print(RegExp(r'\[.*?\]').allMatches(textContentOf(fixture.nativeElement)).map((m) => m[0]).join());
  show();
  fixture.componentInstance.user = null;
  fixture.changeDetectorRef.markForCheck();
  fixture.detectChanges();
  show();
}
''',
    });
    stats = Builder(BuildOptions(root: dir, dirs: const ['lib'], printDiagnostics: false)).build();
  });

  tearDownAll(() => dir.deleteSync(recursive: true));

  test('builds', () => expect(stats.diagnostics, isEmpty));

  test('the operands are read non-null', () async {
    final result = await Process.run(Platform.resolvedExecutable, ['bin/main.dart'], workingDirectory: dir.path);
    expect(result.exitCode, 0, reason: '${result.stdout}${result.stderr}');
    expect((result.stdout as String).trim().split(RegExp('\r?\n')), [
      '[if][ana][ANA][Rio][NICK][bob][-][3]',
      '[unless][none][none][nowhere][][bob][-][0]',
    ]);
  });
}
