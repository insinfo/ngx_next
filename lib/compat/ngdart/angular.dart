/// AngularDart compatibility: replaces `package:ngdart/angular.dart` (and
/// `package:ngx_dart/angular.dart`).
///
/// Components and directives annotated with the [Component] and [Directive]
/// of this library compile with AngularDart semantics (`directives:`,
/// `pipes:`, `exports:`, `<template>`, DOM-typed queries and injection,
/// `AfterChanges`, ...) and interoperate with Angular-style ngx_next
/// components in the same application. See `doc/migrating_from_angulardart.md`.
library;

export '../../src/compat/core/application_tokens.dart' show appId;
// `runApp` needs a browser; in the VM (tests on the server DOM) it throws.
export '../../src/compat/core/bootstrap_unsupported.dart'
    if (dart.library.js_interop) '../../src/compat/core/bootstrap.dart' show runApp, runAppAsync;
export '../../src/compat/core/debugging.dart'
    show DeprecatedChangeDetectorRef, DeprecatedDetectChanges, debugCheckBindings, enableDevTools, registerContentRoot;
export '../../src/compat/core/di.dart'
    show
        ClassProvider,
        ExistingProvider,
        FactoryProvider,
        Injector,
        InjectorFactory,
        Module,
        MultiToken,
        OpaqueToken,
        Provider,
        ValueProvider,
        compatInjector,
        ngxInjector,
        noValueProvided,
        provide;
export '../../src/compat/core/directives.dart';
export '../../src/compat/core/linker.dart'
    show ComponentFactory, ComponentLoader, ComponentRef, ElementRef, EmbeddedViewRef, TemplateRef, ViewContainerRef, ViewRef;
export '../../src/compat/core/mark_child_for_check.dart' show MarkChildForCheck;
export '../../src/compat/core/metadata.dart';
export '../../src/compat/core/pipes.dart';
export '../../src/compat/core/styles.dart' show debugClearComponentStyles;
export '../../src/compat/core/testability.dart' show Testability, TestabilityRegistry, testabilityProvider;
export '../../src/compat/core/zone.dart' show ExceptionHandler, NgZone, UncaughtError;
export '../../src/core/application_ref.dart' show ApplicationRef;
export '../../src/core/di/injector.dart' show NullInjectorError, OnDestroy;
export '../../src/core/metadata.dart'
    show
        AfterContentChecked,
        AfterContentInit,
        AfterViewChecked,
        AfterViewInit,
        Attribute,
        DoCheck,
        Host,
        HostBinding,
        HostListener,
        Inject,
        Input,
        OnInit,
        Optional,
        Output,
        Pipe,
        Self,
        SkipSelf;
export '../../src/core/view/view.dart' show ChangeDetectorRef;
export '../../src/common/differs/iterable_differs.dart' show TrackByFunction;
export '../../src/compat/core/errors.dart';

// TODO(compat): not ported yet: `NgContentRef`, which needs generated code.
