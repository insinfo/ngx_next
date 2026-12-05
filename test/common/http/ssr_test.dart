// Server-side rendering with HttpClient: renderApplication waits for the
// requests (PendingTasks), relative URLs are resolved against the rendered
// URL, and responses are serialized into TransferState for the client.
@TestOn('vm')
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io' as io;

import 'package:ngx_next/core.dart';
import 'package:ngx_next/http.dart';
import 'package:ngx_next/http_server.dart';
import 'package:ngx_next/runtime.dart' as ngx;
import 'package:ngx_next/server.dart';
import 'package:ngx_next/src/common/http/sha256.dart';
import 'package:test/test.dart';

const _shell = '<!doctype html><html lang="en"><head><meta charset="utf-8"><title>Shell</title></head>'
    '<body><app-root>loading</app-root></body></html>';

class ProductPage implements OnInit {
  final http = inject<HttpClient>(HttpClient);
  final name = signal('…');
  final resourceName =
      httpResource<String>((_) => '/api/resource', parse: (raw) => (raw! as Map)['name'] as String, defaultValue: '-');

  @override
  void ngOnInit() {
    http.get<Map<String, Object?>>('/api/product').listen((p) => name.set(p['name']! as String));
  }
}

final class _ProductView extends ngx.ComponentView<ProductPage> {
  _ProductView(super.ref);
  late Object _t;
  late Object _r;
  Object? _b0 = ngx.unset;
  Object? _b1 = ngx.unset;

  @override
  void createView() {
    final h1 = renderer.createElement('h1');
    renderer.appendChild(hostElement, h1);
    _t = renderer.createText('');
    renderer.appendChild(h1, _t);
    final p = renderer.createElement('p');
    renderer.appendChild(hostElement, p);
    _r = renderer.createText('');
    renderer.appendChild(p, _r);
  }

  @override
  void updateView() {
    final v = ngx.str(ctx.name());
    if (ngx.bindingUpdated(_b0, v)) {
      _b0 = v;
      renderer.setValue(_t, v);
    }
    final r = ngx.str(ctx.resourceName.value());
    if (ngx.bindingUpdated(_b1, r)) {
      _b1 = r;
      renderer.setValue(_r, r);
    }
    ref.ngDoCheckHooks();
  }
}

final productDef = ComponentDef<ProductPage>(
  type: ProductPage,
  selector: 'app-root',
  factory: ProductPage.new,
  template: _ProductView.new,
);

void main() {
  late io.HttpServer server;
  late String origin;
  final paths = <String>[];

  setUpAll(() async {
    server = await io.HttpServer.bind(io.InternetAddress.loopbackIPv4, 0);
    origin = 'http://127.0.0.1:${server.port}';
    server.listen((req) async {
      paths.add(req.uri.path);
      // Slow enough that rendering must wait for the requests.
      await Future<void>.delayed(const Duration(milliseconds: 30));
      req.response.headers.contentType = io.ContentType.json;
      switch (req.uri.path) {
        case '/api/product':
          req.response.write(jsonEncode({'name': 'Café & <Co>'}));
        case '/api/resource':
          req.response.write(jsonEncode({'name': 'From resource'}));
        default:
          req.response.statusCode = 404;
      }
      await req.response.close();
    });
  });

  tearDownAll(() async {
    await server.close(force: true);
    closeSharedIoHttpClient(force: true);
  });

  test('renderApplication waits for HTTP requests and transfers the responses', () async {
    paths.clear();
    final html = await renderApplication(
      productDef,
      document: _shell,
      url: '$origin/products/cafe',
      allowedHosts: ['127.0.0.1'],
      providers: [
        provideHttpClient(),
        withHttpTransferCache(),
        serverHttpProviders(),
      ],
    );

    // Relative URLs were resolved against the rendered URL's origin.
    expect(paths, unorderedEquals(['/api/product', '/api/resource']));

    // The page was serialized after the responses arrived.
    expect(html, contains('<h1>Café &amp; &lt;Co&gt;</h1>'));
    expect(html, contains('<p>From resource</p>'));
    expect(html, isNot(contains('loading')));

    // The responses are in the transferred state, keyed like Angular (the
    // request URL as written by the application, so the client finds it).
    final match = RegExp(r'<script id="ng-state" type="application/json">(.*?)</script>').firstMatch(html);
    expect(match, isNotNull);
    final state = jsonDecode(match!.group(1)!) as Map<String, Object?>;
    final productKey = generateHash('GET\x00json\x00/api/product\x00\x00');
    expect(state[productKey], {
      'b': {'name': 'Café & <Co>'},
      'h': <String, Object?>{},
      's': 200,
      'st': 'OK',
      'u': '/api/product',
      'rt': 'json',
    });
    expect(state[generateHash('GET\x00json\x00/api/resource\x00\x00')], isNotNull);
    // `<` is escaped in the serialized state.
    expect(match.group(1), contains('\\' 'u003CCo>'));
  });

  test('the transferred state is served to the client without requests', () async {
    final html = await renderApplication(
      productDef,
      document: _shell,
      url: '$origin/products/cafe',
      allowedHosts: ['127.0.0.1'],
      providers: [provideHttpClient(), withHttpTransferCache(), serverHttpProviders()],
    );
    final json = RegExp(r'<script id="ng-state" type="application/json">(.*?)</script>').firstMatch(html)!.group(1)!;
    final clientState = TransferState()..store.addAll((jsonDecode(json) as Map).cast<String, Object?>());

    // A browser-platform injector restoring that state.
    final client = EnvironmentInjector(
        [
          const ValueProvider(PLATFORM_ID, 'browser'),
          ValueProvider(TransferState, clientState),
          provideHttpClient(),
          // Any request reaching the backend fails: cache hits never get there.
          const ValueProvider(HttpBackend, _FailingBackend()),
          withHttpTransferCache(),
        ],
        Injector.nullInjector,
        scopes: {'root'});
    final product = await client.get<HttpClient>(HttpClient).get<Map<String, Object?>>('/api/product').first;
    expect(product['name'], 'Café & <Co>');
    final res = httpResource<String>((_) => '/api/resource',
        parse: (raw) => (raw! as Map)['name'] as String, defaultValue: '-', injector: client);
    expect(res.status(), ResourceStatus.resolved);
    expect(res.value(), 'From resource');
  });

  test('relative render URLs resolve against http://localhost', () async {
    final seen = <String>[];
    final html = await renderApplication(
      productDef,
      document: _shell,
      url: '/products/cafe',
      providers: [
        provideHttpClient([
          withInterceptors([
            (req, next) => next(req),
          ]),
        ]),
        serverHttpProviders(),
        // Observe the resolved URL after the relative URL transformer and
        // answer without the network.
        ValueProvider(HTTP_ROOT_INTERCEPTOR_FNS, (HttpRequest<Object?> req, HttpHandlerFn next) {
          seen.add(req.url);
          return Stream<HttpEvent<Object?>>.value(HttpResponse<Object?>(body: {'name': req.url}, url: req.url));
        }, multi: true),
      ],
    );
    expect(seen, unorderedEquals(['http://localhost/api/product', 'http://localhost/api/resource']));
    expect(html, contains('<h1>http://localhost/api/product</h1>'));
  });
}

class _FailingBackend implements HttpBackend {
  const _FailingBackend();
  @override
  Stream<HttpEvent<Object?>> handle(HttpRequest<Object?> req) => Stream.error(StateError('network: ${req.url}'));
}
