// End-to-end: an application using RouterOutlet, RouterLink and
// RouterLinkActive compiled by the ngx builder (generated definitions,
// host bindings, the RouterLinkActive content query) and rendered on the
// server for several URLs.
//
// Skipped: the ngx compiler cannot use the router directives yet.
// TODO(compiler): (1) `MetadataExtractor.extract` and
// `mightContainAngularAnnotations` only read the library file, not its
// `part`s (the router directives are declared in parts of
// router_library.dart), so `imports: [RouterOutlet, ...]` reports NG2012;
// (2) the generated app imports
// `package:ngx_next/src/router/router_library.ngx.dart`, but library
// packages ship no `*.ngx.dart` and the builder only generates the root
// package's. The expectations below are written from Angular's behavior and
// have not run yet.
@TestOn('vm')
@Skip('TODO(compiler): the ngx compiler cannot use the router directives yet (see above)')
@Timeout(Duration(minutes: 3))
library;

import 'dart:convert';
import 'dart:io';

import 'package:ngx_next/src/cli/build.dart';
import 'package:test/test.dart';

const _appSource = r"""
import 'package:ngx_next/core.dart';
import 'package:ngx_next/router.dart';

@Component(selector: 'home-cmp', template: 'home')
class Home {}

/// Inputs bound from the route by `withComponentInputBinding`.
@Component(selector: 'user-cmp', template: 'user {{ id }} q={{ q }} changes={{ changes }}')
class User implements OnChanges {
  @Input()
  String? id;

  @Input()
  String? q;

  int changes = 0;

  @override
  void ngOnChanges(Map<String, SimpleChange> changes) => this.changes++;
}

/// A routed component with a nested outlet and relative links.
@Component(
  selector: 'team-cmp',
  imports: [RouterOutlet, RouterLink],
  template: 'team({{ route.snapshot.params["id"] }})'
      '<a routerLink="./member" class="rel">member</a>'
      '[<router-outlet></router-outlet>]',
)
class Team {
  final route = inject<ActivatedRoute>(ActivatedRoute);
}

@Component(selector: 'member-cmp', template: 'member')
class Member {}

@Component(
  selector: 'app-root',
  imports: [RouterOutlet, RouterLink, RouterLinkActive],
  template: '''
<nav routerLinkActive="has-active" #nav="routerLinkActive"><a routerLink="/home" routerLinkActive="active">Home</a><a [routerLink]="userLink" [queryParams]="params" routerLinkActive="active" [routerLinkActiveOptions]="exact">User</a></nav><button routerLink="/team/3">team</button><router-outlet></router-outlet>
''',
)
class App {
  final userLink = <Object>['/user', 7];
  final params = <String, Object?>{'q': 'x'};
  final exact = <String, Object?>{'exact': true};
}
""";

const _mainSource = r"""
import 'package:fixture/app.ngx.dart';
import 'package:ngx_next/router.dart';
import 'package:ngx_next/src/platform/server/render.dart';

const shell = '<html><head></head><body><app-root></app-root></body></html>';

Future<void> main() async {
  final routes = <Route>[
    Route(path: '', redirectTo: 'home', pathMatch: PathMatch.full),
    Route(path: 'home', component: HomeNgDef),
    Route(path: 'user/:id', component: UserNgDef),
    Route(path: 'team/:id', component: TeamNgDef, children: [Route(path: 'member', component: MemberNgDef)]),
  ];
  for (final url in ['/', '/user/7?q=x', '/team/3/member']) {
    ServerRoutingResult? result;
    final html = await renderApplication(AppNgDef,
        document: shell,
        url: url,
        providers: [
          provideRouter(routes, [withComponentInputBinding(), withServerRoutingResult((r) => result = r)]),
        ]);
    final body = html.substring(html.indexOf('<app-root'), html.indexOf('</app-root>') + 11);
    print('${result!.requestedUrl} -> ${result!.finalUrl}');
    print(body.replaceAll('<!---->', '').replaceAll(RegExp(r' _ng(host|content)-[\w-]+=""'), ''));
    print('---');
  }
}
""";

/// Writes the fixture package to a temp dir with a package config resolving
/// `ngx_next` (and its dependencies) to this package.
Directory _setUpFixture() {
  final root = Directory.current;
  final tmp = Directory.systemTemp.createTempSync('ngx_router_e2e_');
  File('${tmp.path}/lib/app.dart')
    ..createSync(recursive: true)
    ..writeAsStringSync(_appSource);
  File('${tmp.path}/bin/main.dart')
    ..createSync(recursive: true)
    ..writeAsStringSync(_mainSource);
  final own = jsonDecode(File('${root.path}/.dart_tool/package_config.json').readAsStringSync()) as Map<String, Object?>;
  final configDir = Uri.directory('${root.path}/.dart_tool/');
  final packages = <Map<String, Object?>>[
    for (final p in (own['packages']! as List<Object?>).cast<Map<String, Object?>>())
      {...p, 'rootUri': configDir.resolve(p['rootUri']! as String).toString()},
    {'name': 'fixture', 'rootUri': '../', 'packageUri': 'lib/', 'languageVersion': '3.6'},
  ];
  File('${tmp.path}/.dart_tool/package_config.json')
    ..createSync(recursive: true)
    ..writeAsStringSync(jsonEncode({'configVersion': 2, 'packages': packages}));
  return tmp;
}

void main() {
  late Directory dir;
  late List<String> out;

  setUpAll(() async {
    dir = _setUpFixture();
    final stats = Builder(BuildOptions(root: dir, dirs: const ['lib', 'bin'], printDiagnostics: false)).build();
    expect(stats.errors, 0, reason: 'ngx build reported errors: ${stats.diagnostics}');
    final run = await Process.run(Platform.resolvedExecutable, ['run', 'bin/main.dart'], workingDirectory: dir.path);
    if (run.exitCode != 0) fail('app failed (${run.exitCode}):\n${run.stdout}\n${run.stderr}');
    out = (run.stdout as String).replaceAll('\r\n', '\n').split('---\n');
  });

  tearDownAll(() {
    if (Platform.environment['NGX_KEEP_E2E'] == null) dir.deleteSync(recursive: true);
  });

  test('redirects and renders the routed component with active links', () {
    final r = out[0];
    expect(r, contains('/ -> /home\n'));
    expect(r, contains('<home-cmp>home</home-cmp>'));
    expect(r, contains('<nav class="has-active">'));
    expect(r, contains('<a href="/home" class="active">Home</a>'));
    expect(r, contains('<a href="/user/7?q=x">User</a>'));
    expect(r, contains('<button tabindex="0">team</button>'));
  });

  test('binds route params and query params to inputs', () {
    final r = out[1];
    expect(r, contains('/user/7?q=x -> /user/7?q=x\n'));
    expect(r, contains('<user-cmp>user 7 q=x changes=1</user-cmp>'));
    expect(r, contains('<a href="/user/7?q=x" class="active">User</a>'));
  });

  test('nested outlets and relative links', () {
    final r = out[2];
    expect(r, contains('<team-cmp>team(3)<a href="/team/3/member" class="rel">member</a>[<router-outlet></router-outlet><member-cmp>member</member-cmp>]</team-cmp>'));
    expect(r, isNot(contains('class="has-active"')));
  });
}
