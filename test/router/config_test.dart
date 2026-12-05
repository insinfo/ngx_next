// Port of angular/packages/router/test/config.spec.ts, plus tests of
// `standardizeConfig` (angular/packages/router/src/components/empty_outlet.ts).
//
// Not ported (cannot be expressed with a typed `List<Route>`):
// * 'should throw for undefined route' / 'should throw for undefined route in
//   children' (`[a, , b]` holes).
// * 'should throw when Array is passed' (an array nested in `Routes`).
import 'dart:async';

import 'package:ngx_next/src/common/errors.dart';
import 'package:ngx_next/src/core/view/view.dart';
import 'package:ngx_next/src/router/router_library.dart';
import 'package:test/test.dart';

class ComponentA {}

class ComponentB {}

class ComponentC {}

ComponentView<Object?> _noTemplate(ComponentRef<Object?> ref) => throw UnimplementedError();

const cmpA = ComponentDef<Object?>(type: ComponentA, selector: 'cmp-a', factory: ComponentA.new, template: _noTemplate);
const cmpB = ComponentDef<Object?>(type: ComponentB, selector: 'cmp-b', factory: ComponentB.new, template: _noTemplate);
const cmpC = ComponentDef<Object?>(type: ComponentC, selector: 'cmp-c', factory: ComponentC.new, template: _noTemplate);

FutureOr<Routes> loadNothing() => <Route>[];

UrlMatchResult? nullMatcher(List<UrlSegment> segments, UrlSegmentGroup group, Route route) => null;

Matcher throwsConfigError([Pattern? pattern]) => throwsA(predicate(
    (Object? e) =>
        e is RuntimeError &&
        e.code == RouterErrorCode.invalidRouteConfig &&
        (pattern == null || e.toString().contains(pattern)),
    pattern == null ? 'an invalid route config error' : 'an invalid route config error containing "$pattern"'));

void main() {
  group('validateConfig', () {
    test('should not throw when no errors', () {
      expect(
          () => validateConfig([
                Route(path: 'a', redirectTo: 'b'),
                Route(path: 'b', component: cmpA),
              ]),
          returnsNormally);
    });

    test('should not throw when a matcher is provided', () {
      expect(() => validateConfig([Route(matcher: nullMatcher, component: cmpA)]), returnsNormally);
    });

    test('should throw when redirectTo and children are used together', () {
      expect(
          () => validateConfig([
                Route(path: 'a', redirectTo: 'b', children: [Route(path: 'b', component: cmpA)]),
              ]),
          throwsConfigError("Invalid configuration of route 'a': redirectTo and children cannot be used together"));
    });

    test('should validate children and report full path', () {
      expect(
          () => validateConfig([
                Route(path: 'a', children: [Route(path: 'b')]),
              ]),
          throwsConfigError("Invalid configuration of route 'a/b'. One of the following must be provided"));
    });

    test('should properly report deeply nested path', () {
      expect(
          () => validateConfig([
                Route(path: 'a', children: [
                  Route(path: 'b', children: [
                    Route(path: 'c', children: [Route(path: 'd')]),
                  ]),
                ]),
              ]),
          throwsConfigError("Invalid configuration of route 'a/b/c/d'"));
    });

    // Angular's `getFullPath`: empty-path routes add nothing at the root and a
    // trailing slash below a non-empty parent.
    test('should report empty-path parents in the full path', () {
      expect(
          () => validateConfig([
                Route(path: '', children: [
                  Route(path: '', children: [Route(path: 'x')]),
                ]),
              ]),
          throwsConfigError("Invalid configuration of route 'x'."));
      expect(
          () => validateConfig([
                Route(path: 'a', children: [
                  Route(path: '', children: [Route(path: 'x')]),
                ]),
              ]),
          throwsConfigError("Invalid configuration of route 'a//x'."));
    });

    test('should throw when redirectTo and loadChildren are used together', () {
      expect(() => validateConfig([Route(path: 'a', redirectTo: 'b', loadChildren: loadNothing)]),
          throwsConfigError("Invalid configuration of route 'a': redirectTo and loadChildren cannot be used together"));
    });

    test('should throw when children and loadChildren are used together', () {
      expect(() => validateConfig([Route(path: 'a', children: const [], loadChildren: loadNothing)]),
          throwsConfigError("Invalid configuration of route 'a': children and loadChildren cannot be used together"));
    });

    test('should throw when component and redirectTo are used together', () {
      expect(
          () => validateConfig([Route(path: 'a', component: cmpA, redirectTo: 'b')]),
          throwsConfigError(
              "Invalid configuration of route 'a': redirectTo and component/loadComponent cannot be used together"));
    });

    test('should throw when redirectTo and loadComponent are used together', () {
      expect(
          () => validateConfig([Route(path: 'a', redirectTo: 'b', loadComponent: () => cmpA)]),
          throwsConfigError(
              "Invalid configuration of route 'a': redirectTo and component/loadComponent cannot be used together"));
    });

    test('should throw when component and loadComponent are used together', () {
      expect(() => validateConfig([Route(path: 'a', component: cmpA, loadComponent: () => cmpA)]),
          throwsConfigError("Invalid configuration of route 'a': component and loadComponent cannot be used together"));
    });

    test('should throw when canActivate and redirectTo are used together', () {
      expect(
          () => validateConfig([Route(path: 'a', redirectTo: 'b', canActivate: const [])]),
          throwsConfigError("Invalid configuration of route 'a': redirectTo and canActivate cannot be used together."
              'Redirects happen before guards are executed.'));
    });

    test('should throw when canMatch and redirectTo are used together', () {
      expect(() => validateConfig([Route(path: 'a', redirectTo: 'b', canMatch: const [])]),
          throwsConfigError("Invalid configuration of route 'a': redirectTo and canMatch cannot be used together."));
    });

    test('should throw when path and matcher are used together', () {
      expect(() => validateConfig([Route(path: 'a', matcher: nullMatcher, children: const [])]),
          throwsConfigError("Invalid configuration of route 'a': path and matcher cannot be used together"));
    });

    test('should throw when path and matcher are missing', () {
      expect(() => validateConfig([Route(redirectTo: 'b')]),
          throwsConfigError("Invalid configuration of route '': routes must have either a path or a matcher specified"));
    });

    test('should throw when none of component and children or direct are missing', () {
      expect(
          () => validateConfig([Route(path: 'a')]),
          throwsConfigError("Invalid configuration of route 'a'. One of the following must be provided: "
              'component, loadComponent, redirectTo, children or loadChildren'));
    });

    test('should throw when path starts with a slash', () {
      expect(() => validateConfig([Route(path: '/a', redirectTo: 'b')]),
          throwsConfigError("Invalid configuration of route '/a': path cannot start with a slash"));
    });

    test('should throw when emptyPath is used with redirectTo without explicitly providing matching', () {
      expect(
          () => validateConfig([Route(path: '', redirectTo: 'b')]),
          throwsConfigError('Invalid configuration of route \'{path: "", redirectTo: "b"}\': '
              "please provide 'pathMatch'. The default value of 'pathMatch' is 'prefix', "
              "but often the intent is to use 'full'."));
    });

    test('should throw when path/outlet combination is invalid', () {
      expect(
          () => validateConfig([Route(path: 'a', outlet: 'aux')]),
          throwsConfigError("Invalid configuration of route 'a': a componentless route without children or "
              'loadChildren cannot have a named outlet set'));
      expect(() => validateConfig([Route(path: 'a', outlet: '', children: const [])]), returnsNormally);
      expect(() => validateConfig([Route(path: 'a', outlet: PRIMARY_OUTLET, children: const [])]), returnsNormally);
    });

    test('should not throw when path/outlet combination is valid', () {
      expect(() => validateConfig([Route(path: 'a', outlet: 'aux', children: const [])]), returnsNormally);
      expect(() => validateConfig([Route(path: 'a', outlet: 'aux', loadChildren: loadNothing)]), returnsNormally);
    });

    test('should not throw when outlet has redirectTo', () {
      expect(
          () => validateConfig([
                Route(path: '', pathMatch: PathMatch.prefix, outlet: 'aux', redirectTo: 'main'),
              ]),
          returnsNormally);
    });

    test('accepts redirect functions', () {
      expect(
          () => validateConfig([
                Route(path: 'a', redirectTo: (PartialMatchRouteSnapshot s) => 'b'),
                Route(path: 'b', component: cmpA),
              ]),
          returnsNormally);
    });

    // Dart-only: `redirectTo` is typed `Object?`, so a value that is neither a
    // string nor a `RedirectFunction` is rejected (TypeScript rejects it at
    // compile time).
    test('rejects a redirectTo that is neither a string nor a function', () {
      expect(() => validateConfig([Route(path: 'a', redirectTo: 42)]),
          throwsConfigError("Invalid configuration of route 'a': redirectTo must be a String or a RedirectFunction"));
    });
  });

  group('standardizeConfig', () {
    test('adds EmptyOutletComponent to componentless named-outlet routes with children', () {
      final child = Route(path: 'b', component: cmpB);
      final route = Route(path: 'a', outlet: 'aux', children: [child]);
      final standardized = standardizeConfig(route);
      expect(standardized.component, same(emptyOutletComponentDef));
      expect(standardized.path, 'a');
      expect(standardized.outlet, 'aux');
      expect(standardized.children, hasLength(1));
      expect(standardized.children![0].path, 'b');
      expect(standardized.children![0].component, same(cmpB));
      // The input is not mutated.
      expect(route.component, isNull);
    });

    test('adds EmptyOutletComponent to componentless named-outlet routes with loadChildren', () {
      final route = Route(path: 'a', outlet: 'aux', loadChildren: loadNothing);
      final standardized = standardizeConfig(route);
      expect(standardized.component, same(emptyOutletComponentDef));
      expect(standardized.loadChildren, same(route.loadChildren));
      expect(route.component, isNull);
    });

    test('does not add EmptyOutletComponent to primary-outlet routes', () {
      for (final outlet in <String?>[null, '', PRIMARY_OUTLET]) {
        final route = Route(path: 'a', outlet: outlet, children: [Route(path: 'b', component: cmpB)]);
        expect(standardizeConfig(route).component, isNull, reason: 'outlet: $outlet');
      }
    });

    test('keeps an existing component or loadComponent', () {
      final withComponent = Route(path: 'a', outlet: 'aux', component: cmpA, children: const []);
      expect(standardizeConfig(withComponent).component, same(cmpA));

      final withLoadComponent = Route(path: 'a', outlet: 'aux', loadComponent: () => cmpA, children: const []);
      final standardized = standardizeConfig(withLoadComponent);
      expect(standardized.component, isNull);
      expect(standardized.loadComponent, same(withLoadComponent.loadComponent));
    });

    test('does not add EmptyOutletComponent to named-outlet leaves without children', () {
      final route = Route(path: 'a', outlet: 'aux', redirectTo: 'b');
      expect(standardizeConfig(route).component, isNull);
    });

    test('standardizes children recursively', () {
      final route = Route(path: 'a', component: cmpA, children: [
        Route(path: 'b', outlet: 'aux', children: [
          Route(path: 'c', outlet: 'nested', children: [Route(path: 'd', component: cmpC)]),
        ]),
        Route(path: 'e', component: cmpB),
      ]);
      final standardized = standardizeConfig(route);
      expect(standardized.component, same(cmpA));
      final b = standardized.children![0];
      expect(b.component, same(emptyOutletComponentDef));
      final c = b.children![0];
      expect(c.component, same(emptyOutletComponentDef));
      expect(c.children![0].component, same(cmpC));
      expect(standardized.children![1].component, same(cmpB));
      // The original tree is untouched.
      expect(route.children![0].component, isNull);
      expect(route.children![0].children![0].component, isNull);
    });

    test('preserves every other route property', () {
      Object guard(Route r, List<UrlSegment> s, PartialMatchRouteSnapshot snapshot) => true;
      final route = Route(
        path: 'a',
        pathMatch: PathMatch.full,
        outlet: 'aux',
        canMatch: [guard],
        data: const {'k': 'v'},
        title: 't',
        providers: const [],
        children: const [],
      );
      final standardized = standardizeConfig(route);
      expect(standardized.component, same(emptyOutletComponentDef));
      expect(standardized.pathMatch, PathMatch.full);
      expect(standardized.canMatch, same(route.canMatch));
      expect(standardized.data, same(route.data));
      expect(standardized.title, 't');
      expect(standardized.providers, same(route.providers));
    });
  });
}
