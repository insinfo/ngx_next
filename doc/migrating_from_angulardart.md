# Migrating from AngularDart (ngdart / ngx_dart)

ngx_next can compile AngularDart applications (`package:ngdart` 8,
`package:ngforms` 5 and `package:ngrouter` 4, or their `ngx_dart` /
`ngx_forms` / `ngx_router` forks) with few or no source changes. You
don't need `build_runner`, `package:analyzer` or `package:ngtest`: the
`ngx` compiler generates the code, and your components keep their
AngularDart semantics. As with AngularDart, type errors in templates are
reported by `dart analyze` (or your editor) and the Dart compilers on the
generated code; `ngx build` itself checks the template structure, not
types. Over time you can rewrite them one at a time as Angular-style
(v22) components; both kinds work in the same application.

## 1. Switch the dependencies

In `pubspec.yaml`, replace the AngularDart packages and the build
packages with ngx_next:

```yaml
dependencies:
  ngx_next: ^<version>
  # remove: ngdart, ngforms, ngrouter (or ngx_dart, ngx_forms, ngx_router)

dev_dependencies:
  test: any
  # remove: build_runner, build_web_compilers, build_test, ngtest, sass_builder
```

## 2. Rewrite the imports

Each AngularDart library has a replacement under
`package:ngx_next/compat/`. Each package name maps to a directory of
the same name:

| AngularDart import                             | ngx_next import                                            |
| ---------------------------------------------- | ---------------------------------------------------------- |
| `package:ngdart/angular.dart`                  | `package:ngx_next/compat/ngdart/angular.dart`              |
| `package:ngdart/di.dart`                       | `package:ngx_next/compat/ngdart/di.dart`                   |
| `package:ngdart/security.dart`                 | `package:ngx_next/compat/ngdart/security.dart`             |
| `package:ngforms/ngforms.dart`                 | `package:ngx_next/compat/ngforms/ngforms.dart`             |
| `package:ngrouter/ngrouter.dart`               | `package:ngx_next/compat/ngrouter/ngrouter.dart`           |
| `package:ngrouter/testing.dart`                | `package:ngx_next/compat/ngrouter/testing.dart`            |
| `package:ngx_dart/...`, `ngx_forms`, `ngx_router` | `package:ngx_next/compat/ngx_dart/...`, `ngx_forms`, `ngx_router` |

A text replacement does the job, for example
`package:ngdart/` → `package:ngx_next/compat/ngdart/`.

The `.template.dart` imports stay as they are, for example
`import 'main.template.dart' as ng;` with
`runApp(ng.AppComponentNgFactory, createInjector: ng.rootInjector$Injector)`.
ngx writes these libraries next to your sources.

## 3. Build

```sh
dart run ngx_next:ngx build          # or: watch / serve
dart compile js -O2 -o build/main.dart.js web/main.dart
```

`ngx build` writes the following next to each library that declares
components, directives, pipes or `@GenerateInjector`s:

- `foo.ngx.dart`, the compiled templates and factories;
- for AngularDart libraries, `foo.template.dart`, which exports
  `<Name>NgFactory` and `<name>$Injector` like ngcompiler's output did.

Stylesheets (`styleUrls`, including `.scss` and `.sass`) are compiled by
ngx; you don't need `sass_builder`.

## How the dialect is chosen

The compiler chooses the dialect of each class from the library that
declares its annotation:

- An `@Component` or `@Directive` imported from `package:ngx_next/compat/...`
  compiles with AngularDart semantics.
- One imported from `package:ngx_next/core.dart` compiles as an Angular v22
  component.

Each kind can use the other:
- an AngularDart component can list a v22 component in `directives:`;
- a v22 component can list an AngularDart component in `imports:`.

## What the AngularDart dialect does

### Templates

- `<template>` is `<ng-template>`, and `template` element selectors match
  it.
- Whitespace is minimized as ngast does:
  - one space is kept between inline elements (`<span>a</span> <b>b</b>`);
  - whitespace next to block elements is removed;
  - `<pre>`, `@preserveWhitespace` and `preserveWhitespace: true` keep
    whitespace;
  - `&ngsp;` is a space that is never removed.
- There is no Angular template syntax:
  - `@if`, `@for`, `@let`, `@defer` and other blocks are plain text;
  - ICU expressions (`{n, plural, ...}`) are plain text.
- Calls take Dart named arguments and trailing commas:
  `{{ format(value, pattern: 'short', ) }}`.
- Pipes:
  - `$pipe.name(value, args)` calls a pipe;
  - `value | name:arg` also works.
- `exports: [...]` names top-level functions, constants, enums and import
  prefixes that the template can use. Exports take precedence over
  component members and template variables.
- The component class is implicitly exported, and its static members can
  be read unqualified (`{{ maxLength }}` for
  `static const maxLength = 10`).
- Template references (`#ref`) and `let-` variables are `dynamic`, as in
  AngularDart. A duplicate `#ref` is a warning, not an error.
- `$event`:
  - for DOM events, it is the native event, typed `dynamic`;
  - for component outputs, it is the emitted value.
- An attribute without a value sets a `bool` input to `true`
  (`<my-check disabled>`).

### Directives and components

- `directives:`, `pipes:`, `providers:`, `viewProviders:`, `exports:`,
  `exportAs`, `changeDetection`, `encapsulation`, `styleUrls` and
  `templateUrl` work as in AngularDart.
- `directives:` and `pipes:` take nested lists such as `coreDirectives`
  and `commonPipes`.
- Inputs, outputs, host bindings, host listeners and queries declared by
  superclasses and mixins are inherited.
- A `@HostListener('click')` with no `args` passes the event to a method
  that takes one parameter.
- Lifecycle hooks:
  - `AfterChanges` (`ngAfterChanges()`) runs after the inputs of a change
    detection pass are set, before `ngOnInit` and `ngDoCheck`;
  - `OnInit`, `DoCheck`, `AfterContentInit`, `AfterViewInit`, `OnDestroy`
    and the others work as before.
- Queries:
  - `@ViewChild` and `@ContentChild` declared with a DOM element type
    (`HTMLElement`, `Element`, ...) read the native element;
  - `List<T>` queries are assigned a list.
- Injection:
  - `ElementRef` gives the host element as `dynamic nativeElement`;
  - `Element` and `HTMLElement` dependencies are the host element;
  - a directive's `ComponentLoader` inserts components next to it
    (`loadNextTo`).
  - For any other class, the component or directive injects what the
    providers of its element and its parent elements give (Angular's
    element injector rules).

### Dependency injection

- Providers and tokens:
  - `ClassProvider`, `ValueProvider`, `FactoryProvider`, `ExistingProvider`
    and `provide(...)` work as before, including their `.forToken`
    variants;
  - `OpaqueToken<T>` and `MultiToken<T>` are tokens;
  - an `OpaqueToken` constant can be used as a parameter annotation
    (`Service(@baseUrl String url)`).
- A `MultiToken<T>` collects its providers into a `List<T>`.
- Factories are generated, so no reflection is used:
  - providers name classes and functions whose constructors and parameters
    the compiler reads;
  - these must be public (`NGX0001` otherwise).
- Generated injectors:
  - `@GenerateInjector([...])` generates `<name>$Injector`;
  - `Module(include: ..., provide: ...)` groups providers, as in ngdart;
  - `Injector.map`, `Injector.empty`, `provideType` and `provideToken` are
    available.
- `runApp(factory, createInjector: ...)` and
  `runAppAsync(..., beforeComponentCreated: ...)` start the application in
  the browser. They provide:
  - zone-based change detection;
  - `NgZone`, `ApplicationRef`, `ExceptionHandler` and `ComponentLoader`;
  - `appId`.

### Forms and router

The compat forms and router libraries are ports of ngforms and ngrouter. They
keep these APIs:

- **Forms:** `ngControl`, `ngModel`, `ngFormModel`, `ngForm`,
  `memorizedForm`, the value accessors and the validators.
- **Router:** `routerProviders`, `routerModule`, `RouterOutlet`,
  `routerLink`, `RouteDefinition`, the route hooks and
  `MockLocationStrategy` for tests.

## Testing

Components compiled with ngx are tested with ngx_next's `TestBed`
(`package:ngx_next/testing.dart`). `TestBed` replaces `package:ngtest`'s
`NgTestBed`. The tests run in the VM against the server DOM, or in a browser
with `dart test -p chrome`.

```dart
import 'package:ngx_next/testing.dart';
import 'package:test/test.dart';

import 'hello.ngx.dart';

void main() {
  registerTestBedHooks(setUp, tearDown);

  test('greets', () {
    final fixture = TestBed.createComponent(HelloComponentNgDef)..detectChanges();
    expect(textContentOf(fixture.nativeElement), contains('Hello'));
  });
}
```

`runApp` needs a browser. In the VM it throws: create the components with
`TestBed` instead.

## Not supported yet

Each of these gaps is also marked `TODO(compat)` in the sources.

- **`package:ngtest`:** `NgTestBed` and `NgTestFixture` are not provided.
  Port the tests to `TestBed`.
- **Testability and dev tools:** `Testability`, `TestabilityRegistry`,
  `enableDevTools`, `debugCheckBindings` and `DeprecatedChangeDetectorRef`
  are not ported.
- **`[safeInnerHtml]`:** `SafeInnerHtmlDirective` is not ported. Bind
  `[innerHtml]` to a sanitized value instead.
- **`directiveTypes`:** the explicit type arguments in
  `directiveTypes: [Typed<Foo<int>>()]` are not applied. Generic
  directives are instantiated to their bounds.
- **`visibility`:** `Visibility.local` is accepted but not enforced, so
  directives are always injectable by their children.
- **Destruction order:** within a view, `ngOnDestroy` runs in Angular's
  order: the directives of an element run it before those of its
  descendant elements. AngularDart ran the descendants first. Adapt
  `ngOnDestroy` code that relies on a descendant having been destroyed
  first.
- **Generic component factories:** `create<Name>Factory<T>()` for generic
  components is not generated.
- **Typed template references:** element references and the DOM `$event`
  are `dynamic`. They are not typed as their `package:web` classes.
- **Formatting pipes:** pipes format with ngx_next's locale data, not with
  `package:intl`'s `Intl.defaultLocale`.
