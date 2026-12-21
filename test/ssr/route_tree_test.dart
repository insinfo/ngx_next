// Port of angular-cli/packages/angular/ssr/test/routes/route-tree_spec.ts (22.3.0).
library;

import 'package:ngx_next/src/ssr/route_config.dart';
import 'package:ngx_next/src/ssr/route_tree.dart';
import 'package:test/test.dart';

const server = RenderMode.server;

RouteTreeNodeMetadata meta({String? redirectTo, RenderMode renderMode = server}) =>
    RouteTreeNodeMetadata(route: '', renderMode: renderMode, redirectTo: redirectTo);

Map<String, Object?>? json(RouteTreeNodeMetadata? m) => m?.toJson();

Map<String, Object?> expected(String route, {String? redirectTo, RenderMode renderMode = server}) =>
    {if (redirectTo != null) 'redirectTo': redirectTo, 'route': route, 'renderMode': renderMode.index};

void main() {
  late RouteTree routeTree;
  setUp(() => routeTree = RouteTree());

  group('toObject and fromObject', () {
    test('should convert the route tree to a nested object and back', () {
      routeTree
        ..insert('/home', meta(redirectTo: '/home-page'))
        ..insert('/about', meta(redirectTo: '/about-page'))
        ..insert('/products/:id', meta())
        ..insert('/api/details', meta(redirectTo: '/api/details-page'));
      final object = routeTree.toObject();
      expect(object, [
        expected('/home', redirectTo: '/home-page'),
        expected('/about', redirectTo: '/about-page'),
        expected('/products/*'),
        expected('/api/details', redirectTo: '/api/details-page'),
      ]);
      final tree = RouteTree.fromObject(object);
      expect(json(tree.match('/home')), expected('/home', redirectTo: '/home-page'));
      expect(json(tree.match('/about')), expected('/about', redirectTo: '/about-page'));
      expect(json(tree.match('/products/123')), expected('/products/*'));
      expect(json(tree.match('/api/details')), expected('/api/details', redirectTo: '/api/details-page'));
    });

    test('should handle complex route structures when converting to and from object', () {
      routeTree
        ..insert('/shop/categories/:category/products/:id', meta(redirectTo: '/shop/products'))
        ..insert('/shop/cart', meta(redirectTo: '/shop/cart-page'));
      final tree = RouteTree.fromObject(routeTree.toObject());
      expect(json(tree.match('/shop/categories/electronics/products/123')),
          expected('/shop/categories/*/products/*', redirectTo: '/shop/products'));
      expect(json(tree.match('/shop/cart')), expected('/shop/cart', redirectTo: '/shop/cart-page'));
    });

    test('should construct a RouteTree from a nested object representation', () {
      final tree = RouteTree.fromObject([
        expected('/home', redirectTo: '/home-page'),
        expected('/about', redirectTo: '/about-page'),
        expected('/api/*/details', redirectTo: '/api/details-page'),
      ]);
      expect(json(tree.match('/home')), expected('/home', redirectTo: '/home-page'));
      expect(json(tree.match('/about')), expected('/about', redirectTo: '/about-page'));
      expect(json(tree.match('/api/users/details')), expected('/api/*/details', redirectTo: '/api/details-page'));
      expect(tree.match('/nonexistent'), isNull);
    });

    test('should handle an empty RouteTree correctly', () {
      expect(routeTree.toObject(), isEmpty);
      expect(RouteTree.fromObject(routeTree.toObject()).match('/any-path'), isNull);
    });
  });

  group('match', () {
    test('should handle empty routes', () {
      routeTree.insert('', meta());
      expect(json(routeTree.match('')), expected('/'));
    });

    test('should insert and match basic routes', () {
      routeTree
        ..insert('/home', meta())
        ..insert('/about', meta());
      expect(json(routeTree.match('/home')), expected('/home'));
      expect(json(routeTree.match('/about')), expected('/about'));
      expect(routeTree.match('/contact'), isNull);
    });

    test('should handle wildcard segments', () {
      routeTree
        ..insert('/api/users', meta())
        ..insert('/api/products', meta())
        ..insert('/api/*/details', meta());
      expect(json(routeTree.match('/api/users')), expected('/api/users'));
      expect(json(routeTree.match('/api/products')), expected('/api/products'));
      expect(json(routeTree.match('/api/orders/details')), expected('/api/*/details'));
    });

    test('should handle catch all (double wildcard) segments', () {
      routeTree
        ..insert('/api/users', meta())
        ..insert('/api/*/users/**', meta())
        ..insert('/api/**', meta());
      expect(json(routeTree.match('/api/users')), expected('/api/users'));
      expect(json(routeTree.match('/api/products')), expected('/api/**'));
      expect(json(routeTree.match('/api/info/users/details')), expected('/api/*/users/**'));
      expect(json(routeTree.match('/api/user/details')), expected('/api/**'));
    });

    test('matches routes correctly with exact, wildcard, and double wildcard patterns', () {
      for (final route in ['/', '/*', '/*/*', '/**', '/blog', '/blog/*']) {
        routeTree.insert(route, meta(renderMode: RenderMode.client));
      }
      expect(routeTree.match('/')?.route, '/');
      expect(routeTree.match('/blog')?.route, '/blog');
      expect(routeTree.match('/something')?.route, '/*');
      expect(routeTree.match('/blog/article')?.route, '/blog/*');
      expect(routeTree.match('/something/another')?.route, '/*/*');
      expect(routeTree.match('/something/another/nested')?.route, '/**');
    });

    test('should prefer exact matches in case of conflicts', () {
      routeTree
        ..insert('/blog/*', meta())
        ..insert('/blog/article', meta(redirectTo: 'blog'));
      expect(json(routeTree.match('/blog/article')), expected('/blog/article', redirectTo: 'blog'));
    });

    test('should handle parameterized segments as wildcards', () {
      routeTree.insert('/users/:id', meta());
      expect(json(routeTree.match('/users/123')), expected('/users/*'));
    });

    test('should handle complex route structures', () {
      routeTree
        ..insert('/shop/categories/:category', meta())
        ..insert('/shop/categories/:category/products/:id', meta());
      expect(json(routeTree.match('/shop/categories/electronics')), expected('/shop/categories/*'));
      expect(json(routeTree.match('/shop/categories/electronics/products/456')), expected('/shop/categories/*/products/*'));
    });

    test('unmatched routes, multiple wildcards, trailing slashes, case, special characters', () {
      routeTree
        ..insert('/foo', meta())
        ..insert('/a/*/b/*/c', meta())
        ..insert('/bar/', meta())
        ..insert('/case', meta())
        ..insert('/path with spaces', meta())
        ..insert('/path/with/slashes', meta());
      expect(routeTree.match('/baz'), isNull);
      expect(json(routeTree.match('/a/1/b/2/c')), expected('/a/*/b/*/c'));
      expect(json(routeTree.match('/bar')), expected('/bar'));
      expect(json(routeTree.match('/bar/')), expected('/bar'));
      expect(routeTree.match('/CASE'), isNull);
      expect(json(routeTree.match('/path with spaces')), expected('/path with spaces'));
      expect(json(routeTree.match('/path/with/slashes')), expected('/path/with/slashes'));
    });

    test('should correctly match catch-all segments with a prefix', () {
      routeTree.insert('/de/**', meta());
      expect(json(routeTree.match('/de')), expected('/de/**'));
    });
  });
}
