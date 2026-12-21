# Migrating from AngularDart (ngdart / ngx_dart)

ngx_next can compile AngularDart applications (`package:ngdart` 8,
`package:ngforms` 5 and `package:ngrouter` 4, or their `ngx_dart` /
`ngx_forms` / `ngx_router` forks) with few or no source changes. You
don't need `build_runner` or `package:analyzer`: the `ngx` compiler
generates the code, and your components keep their AngularDart semantics.
Tests written with `package:ngtest` (or its `ngx_test` fork) keep working.
As with AngularDart, type errors in templates are reported by
`dart analyze` (or your editor) and the Dart compilers on the generated
code; `ngx build` itself checks the template structure, not types. Over
time you can rewrite them one at a time as Angular-style
(v22) components; both kinds work in the same application.

## Migrating with `ngx migrate`

Steps 1 and 2 below are mechanical. `ngx migrate` does them for you:

```sh
dart pub global activate --source path <ngx_next>   # once; or: dart run <ngx_next>/bin/ngx.dart
cd my_app
ngx migrate --from=ngdart --dry-run   # prints the changes
ngx migrate --from=ngdart             # applies them
dart pub get
dart run ngx_next:ngx build
```

`ngx migrate`:

- rewrites the `import` and `export` URIs (and those of their
  `if (dart.library...)` configurations) of the package's Dart files. It
  reads them with the Dart scanner the compiler uses, so comments and other
  strings are not touched. Generated `.ngx.dart` / `.template.dart` files,
  `build/` and hidden directories are skipped.
- removes the AngularDart packages and `ngcompiler`, `build_runner`,
  `build_web_compilers`, `build_test` and `sass_builder` from the
  dependencies, dev dependencies and dependency overrides of
  `pubspec.yaml`. Then it adds `ngx_next` (and `test`, when the package has
  tests). Other lines, comments included, are kept as they are.
- deletes `build.yaml`, which only `build_runner` reads. It reports the
  builder options that are not carried over, such as `dart2js_args` and
  the source globs.
- migrates the packages nested in the package that use AngularDart, such
  as an `example/` package, the same way.
- reports what it could not migrate:
  - imports of AngularDart libraries the compatibility layer does not
    provide (`package:ngdart/src/...`);
  - flow-style dependency maps;
  - dependencies that themselves use AngularDart. Migrate those too and
    depend on the migrated copy, through a path dependency or
    `dependency_overrides`.

Running it again changes nothing. By default the `ngx_next` dependency is a
path dependency on the ngx_next package that runs the command. Pass
`--path <dir>`, `--git <url> [--ref <ref>]` or `--version <constraint>` to
choose another. `--root <dir>` migrates another package.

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
| `package:ngtest/ngtest.dart` (`angular_test.dart`, `compatibility.dart`) | `package:ngx_next/compat/ngtest/ngtest.dart` (...) |
| `package:ngx_dart/...`, `ngx_forms`, `ngx_router`, `ngx_test` | `package:ngx_next/compat/ngx_dart/...`, `ngx_forms`, `ngx_router`, `ngx_test` |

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

Instead of `webdev build` (or of `dart compile js` by hand), an application
can let `ngx build` compile and publish it, as `ng build` does: with
`"browser": "web/main.dart"` in `ngx.json` (what `ngx new` writes; `ngx
migrate` does not add it), `ngx build` also writes `dist/<name>/browser/`,
ready to publish: `index.html` (the `<script src="main.dart.js">` of
`web/index.html` updated with the hashed name of the build), the scripts
and `@defer` chunks of dart2js, the global stylesheets, the files the
stylesheets reference, the other files of `web/` and
`3rdpartylicenses.txt`. The default configuration is then `production`
(`-O4`, `-Dngx.prod=true`, minified stylesheets, critical CSS). The
`dart2js_args` of a `build.yaml` become options of `ngx.json`:
`"compilerOptions": {"optimizationLevel": 2}` for `-O2` (`-O4` trusts the
types; keep a lower level if the application relies on catching the
`TypeError` of failed casts), `-D` on the command line for the
environment declarations. See
[Application output](../README.md#application-output) for the options
(`outputPath`, `baseHref`, `deployUrl`, `subresourceIntegrity`,
`serviceWorker`, `localize`, `"compiler": "dart2wasm"`, prerendering), and
`--codegen-only` to generate the `.ngx.dart` files only.

`ngx build` writes the following next to each library that declares
components, directives, pipes or `@GenerateInjector`s:

- `foo.ngx.dart`, the compiled templates and factories;
- for AngularDart libraries, `foo.template.dart`, which exports
  `<Name>NgFactory` and `<name>$Injector` like ngcompiler's output did.

Stylesheets (`styleUrls`, including `.scss`, `.sass` and `.less`) are compiled by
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
  - one space is kept between inline elements (`<span>a</span> <b>b</b>`)
    and next to `<ng-content>`, which may project inline content;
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
- In a library on `package:web` (it imports `package:web` or the
  `ngx_dart` / `ngx_forms` / `ngx_router` / `ngx_test` compat libraries),
  an element reference (`#box` on `<input>`) is typed as the element's
  `package:web` class (`HTMLInputElement`, `HTMLElement` for unknown tags),
  as ngx_dart's compiler did. In other libraries (`dart:html`), element
  references are `dynamic`.
  `let-` variables are `dynamic`, as in AngularDart. A duplicate `#ref` is
  a warning, not an error.
- `$event`:
  - for DOM events, it is the native event, typed `dynamic`;
  - for component outputs, it is the emitted value.
- An event handler that names a method without calling it
  (`(click)="save"`) calls it as ngcompiler did: with `$event` if the method
  takes one parameter, with no arguments otherwise.
- What a handler or a `@HostListener` returns is ignored: returning `false`
  does not cancel the event, as it does in Angular.
- `(keydown.a)`, `(keyup.control.enter)` and the like find the key by its code,
  as ngdart did: the keyboard layout and the modifiers do not matter. The
  names ngdart had no code for, such as the digits above the letters, are
  compared with `$event.key`.
- An attribute without a value sets a `bool` input to `true`
  (`<my-check disabled>`).
- A binding that is `null` in the first change detection is not written: the
  input keeps the value of its initializer, and its setter is not called.

### Directives and components

- `directives:`, `pipes:`, `providers:`, `viewProviders:`, `exports:`,
  `exportAs`, `changeDetection`, `encapsulation`, `styleUrls` and
  `templateUrl` work as in AngularDart. A component without
  `changeDetection` is checked always, as in ngdart; one moved to the
  `@Component` of `package:ngx_next/core.dart` is OnPush, as in Angular 22,
  unless `ngx.json` has `"defaultChangeDetection": "eager"` or it is migrated
  with `ngx migrate change-detection-eager`.
- `directives:` and `pipes:` take nested lists such as `coreDirectives`
  and `commonPipes`.
- Inputs, outputs, host bindings, host listeners and queries declared by
  superclasses and mixins are inherited.
- A `@HostListener('click')` with no `args` passes the event to a method
  that takes one parameter.
- As with ngcompiler, the directives of a `<template>` (for example a
  `[foo]` directive on `<template foo>`) get neither their host bindings
  nor their host listeners.
- The inputs of a directive are set as ngcompiler set them, whatever the
  template order: one directive after the other, each in the order it
  declares its inputs (superclasses first, then for each class its fields
  before its setters), the inputs bound to literals, exports, `final`
  fields and methods of the component first. `[dataSource]="rows"
  [labelKey]="'name'"` sets `labelKey` before `dataSource`. The inputs set by
  attributes (`labelKey="name"`) are among the first ones: they too are set by
  the first change detection, once all the directives are created.
- `@keyframes` names are global, even in encapsulated styles.
- `[class]="value"`, also as a `@HostBinding('class')`, replaces all the
  classes of the element, those of its `class` attribute too.
- `[attr.name.if]="condition"` adds and removes an empty attribute, also as a
  `@HostBinding`. Static members can be host bindings.
- `NgSwitch` looks up the new value of `[ngSwitch]` with `==`.
- The `async` pipe keeps listening to a stream that emits an error.
- The formatting pipes are `const` and can be created in code:
  `const DatePipe().transform(day)`.
- Change detection checks bindings as AngularDart did in dev mode: the
  check pass that follows each change detection throws
  `ExpressionChangedAfterItHasBeenCheckedError` only when a primitive
  value (`null`, `bool`, `num`, `String`) or an element of an iterable
  changed. A getter that returns a new object on each read
  (`[ctx]="context"` with `Context get context => Context(...)`) does not
  throw.
- Lifecycle hooks:
  - `AfterChanges` (`ngAfterChanges()`) runs after the inputs of a change
    detection pass are set, before `ngOnInit` and `ngDoCheck`;
  - `OnInit`, `DoCheck`, `AfterContentInit`, `AfterViewInit`, `OnDestroy`
    and the others work as before;
  - destruction follows AngularDart's order. In each view, the views of
    `<template>`s are destroyed first, then the views of child components,
    then `ngOnDestroy` runs for the directives and components, descendant
    elements before their ancestors.
- Queries:
  - `@ViewChild` and `@ContentChild` declared with a DOM element type
    (`HTMLElement`, `Element`, ...) read the native element;
  - `List<T>` queries are assigned a list;
  - as with ngcompiler, a query none of whose results can be in a nested
    view (`<template>`, `*ngIf`, `*ngFor`...) is set when the view is
    created, before the first change detection and `ngOnInit`. The other
    queries are set by change detection.
- Injection:
  - `ElementRef` gives the host element as `dynamic nativeElement`;
  - `Element` and `HTMLElement` dependencies are the host element;
  - a directive's `ComponentLoader` inserts components next to it
    (`loadNextTo`).
  - For any other class, the component or directive injects what the
    providers of its element and its parent elements give (Angular's
    element injector rules).
  - `visibility`: as in AngularDart, a directive or component with
    `Visibility.local` (the default) can be injected only by the
    directives of the template that uses it, including the directives of
    the same element and those of its `<template>`s. Directives of other
    templates (the component's own view, for example) and lookups through
    an `Injector` don't see it. `Visibility.all` makes it injectable
    anywhere below its element.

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
  - `Module(include: ..., provide: ...)` groups providers, as in ngdart. The
    last provider of a token wins. `@GenerateInjector` puts the modules and
    the nested lists of a list before its other entries; `providers:` keeps
    the order of the list;
  - `Injector.map`, `Injector.empty`, `provideType` and `provideToken` are
    available.
- `Injector` is an abstract class, as in ngdart, so test fakes can
  implement it (`class FakeInjector implements Injector`). The AngularDart
  APIs that take an injector accept any `Injector`.
- Mixing dialects: AngularDart's `Injector` is not the ngx_next `Injector`
  of `package:ngx_next/core.dart`. `ngxInjector(injector)` gives the
  ngx_next injector of an AngularDart one, and `compatInjector(injector)`
  converts the other way.
- Change detection: when the change detection of a view throws, the error
  goes to the `ExceptionHandler` and to `NgZone.onUncaughtError`. The view
  is then detached, as AngularDart's crash detection did, so a broken
  template does not throw again on every tick.
- `runApp(factory, createInjector: ...)` and
  `runAppAsync(..., beforeComponentCreated: ...)` start the application in
  the browser. They provide:
  - zone-based change detection. As in ngdart, only the zone runs it:
    `markForCheck()` and other changes made outside the Angular zone are
    rendered by the next zone turn, not by a tick of their own (ngx_next
    applications schedule one);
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

### `package:ngtest` and `package:ngx_test`

ngtest's API is ported: `NgTestBed`, `NgTestFixture`, the stabilizers
(`NgTestStabilizer`, `RealTimeNgZoneStabilizer`, `FakeTimeNgZoneStabilizer`,
...), `TimerHookZone` and `disposeAnyRunningTest`. It keeps ngtest's
semantics:

- each test creates an AngularDart application;
- `update` and `query` run in its zone and wait until it is stable;
- errors reach the test through `NgZone.onUncaughtError`;
- the component's host is appended to the document's body unless you pass
  one.

```dart
import 'package:ngx_next/compat/ngtest/ngtest.dart';
import 'package:test/test.dart';

import 'hello.template.dart' as ng;

void main() {
  tearDown(disposeAnyRunningTest);

  test('greets', () async {
    final testBed = NgTestBed(ng.HelloComponentNgFactory);
    final fixture = await testBed.create();
    expect(fixture.text, contains('Hello'));
    await fixture.update((c) => c.name = 'ngx');
    expect(fixture.text, contains('ngx'));
  });
}
```

- **`package:ngx_next/compat/ngtest/ngtest.dart`** does not depend on a DOM
  library. Its tests run in the VM, against the server DOM of ngx_next's
  test platform, and in a browser with `dart test -p chrome`.
  `NgTestFixture.rootElement` and `NgTestBed`'s `host` are `dart:html`
  `Element`s in browsers compiled with `dart:html` (dart2js, DDC), as in
  ngtest, and `dynamic` in the VM. `dart analyze` sees the `dynamic` API.
- **`package:ngx_next/compat/ngx_test/ngx_test.dart`** is the API of the
  `ngx_test` fork. Its `rootElement` and `host` are `package:web`
  elements, so its tests run in browsers only.

### TestBed

New tests can use ngx_next's `TestBed` (`package:ngx_next/testing.dart`). It
works with AngularDart components too. The tests run in the VM against the
server DOM, or in a browser with `dart test -p chrome`.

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
`NgTestBed` or `TestBed` instead.

## Differences that remain

These are deliberate, or cost more than they are worth:

- **Sanitization** is Angular's, which accepts more than ngdart's:
  - only `javascript:` URLs become `unsafe:`. ngdart also refused the schemes
    it did not know (`blob:`, `sms:`, `data:` other than images and videos);
  - `[style.x]` values are written as they are, as browsers no longer run
    code from CSS. ngdart replaced the ones it did not know with `unsafe`.
  - `[innerHtml]` keeps the elements and attributes that Angular allows. Form
    elements, `<iframe>` and the `id` attribute are removed (ngdart kept
    them), and links to refused URLs keep an `unsafe:` URL (ngdart removed
    the attribute).
  - A trusted value used in another context throws an `Error` that is not an
    `UnsupportedError`.
- **`NgFor`:**
  - a new `ngForTrackBy` function is ignored after the first items;
  - `even` and `odd` follow the index of the row. ngdart left the old values
    in rows that had moved.
- **Detached components** (`ComponentLoader.loadDetached`,
  `ComponentFactory.create`) are checked by the application until they are
  destroyed. In ngdart, only `ref.changeDetectorRef.detectChanges()` did it.
- **`runApp`** renders the component into the element of the page that matches
  its selector, and keeps its attributes and classes. ngdart replaced the
  element with a new one.
- **Errors of the first change detection** go to the `ExceptionHandler`, and
  `runApp` returns the component. In ngdart, `runApp` threw them too.
- **`viewProviders`:** when a directive of the element of a component provides
  a token that the component has only in `viewProviders`, the view of the
  component gets the value of the component, as in Angular. In ngdart, it got
  the one of the directive.
  Content projected into a component doesn't see its `viewProviders` either:
  ngdart gave them to it when a directive of that content asked for them.
- **Order of evaluation:** the text and property bindings of a template are
  evaluated in the order of its nodes. ngdart evaluated those that are not
  inputs after the embedded views (`*ngIf`...). Impure pipes are created when
  they are first used, not with their view.
- **HTML entities** are decoded in attribute values too, as in HTML:
  `routerLink="/a?x=1&amp;y=2"` is the URL `/a?x=1&y=2`. ngdart only decoded
  them in texts, and kept the `&amp;` of attributes.
- **Extension types:** `NgZone`, `ElementRef`, `TemplateRef`,
  `ViewContainerRef`, `ComponentRef` and `DomSanitizationService` are extension
  types over the ngx_next classes. Their AngularDart members (`isRunning`,
  `location`...) need the static type: a call through `dynamic` throws
  `NoSuchMethodError`.

These do not compile, so the compiler shows you where they are:

- `ApplicationRef` is the one of ngx_next, without `run`, `bootstrap`,
  `registerDisposeListener` and the change detector registry; `NgZone` has no
  `dispose`.
- `appBaseHref` is an `InjectionToken`: use `injector.get(appBaseHref)`,
  not `provideToken`.
- The constructors of the value accessors of the forms and of the router
  directives take an `ElementRef` and a `Renderer` instead of an element.
- `package:ngdart/experimental.dart` has no replacement.

## Not supported yet

Each of these gaps is also marked `TODO(compat)` in the sources.

- **`directiveTypes`:** the entries must be written in the library of the
  component, and can only type directives annotated with the AngularDart
  annotations. The build reports the others.
- **Formatting pipes:** `number`, `percent`, `currency` and `date` read their
  arguments as AngularDart does (a `date` pattern may be a skeleton such as
  `yMMMd`), but they format in the locale of `LOCALE_ID` with ngx_next's locale
  data, not in `package:intl`'s `Intl.defaultLocale`. A few names may differ
  from those of your version of `package:intl`. Skeletons are known for the
  most used languages; `initializeDateFormatting()` of
  `package:ngx_next/compat/date_formatting.dart` adds those of the others, as
  the function of `package:intl` does. The names come from the locale data,
  registered with `registerLocaleData` (`package:ngx_next/locales/`).
