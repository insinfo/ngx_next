// AngularDart annotations, ported from ngdart 8.0.0-dev.4
// (lib/src/meta/directives.dart, di_arguments.dart, di_generate_injector.dart,
// di_modules.dart, lifecycle_hooks.dart, visibility.dart, typed.dart,
// change_detection_constants.dart, change_detection_link.dart).
// Copyright (c) 2014-2020 Dart Project Authors. MIT license, see
// lib/src/compat/LICENSE.
//
// The ngx compiler selects the template dialect by the library declaring a
// class annotation: classes annotated with the [Component] / [Directive] of
// this library compile with AngularDart semantics (see
// `lib/src/compiler/ngx/compat_dialect.dart`), those annotated with
// `package:ngx_next/core.dart` with Angular v22 semantics. Annotations whose
// AngularDart and Angular APIs are identical (`Input`, `Output`,
// `HostBinding`, `HostListener`, `Inject`, `Optional`, `Self`, `SkipSelf`,
// `Host`, `Attribute`, `Pipe`) are the core ones, re-exported by the compat
// entry points.
library;

import '../../core/metadata.dart' show AfterChangesHook, ViewEncapsulation;
import 'di.dart' show Module;

export '../../core/metadata.dart' show ViewEncapsulation;

/// Whether a directive is visible to dependency injection and queries of
/// other views (ngdart `Visibility`).
enum Visibility {
  /// The directive can only be injected by the directives and template of
  /// the view declaring it (the AngularDart default).
  local,

  /// The directive can be injected by any descendant.
  all,
}

/// AngularDart's `ChangeDetectionStrategy`.
enum ChangeDetectionStrategy {
  /// Checked on every change detection pass (`Default` in older versions).
  checkAlways,

  /// Checked only when an input changed identity, an event fired in its
  /// template or [ChangeDetectorRef.markForCheck] was called.
  onPush,
}

/// The state of a change detector (ngdart `ChangeDetectorState`).
enum ChangeDetectorState { neverChecked, checkedBefore, errored }

/// Marks a class as an AngularDart directive.
class Directive {
  const Directive({
    required this.selector,
    this.providers = const [],
    this.exportAs,
    this.visibility = Visibility.local,
  });

  /// The CSS selector triggering the directive.
  final String selector;

  /// Providers available to the directive and its children.
  final List<Object> providers;

  /// The name under which the directive is exported to template references.
  final String? exportAs;

  /// Whether the directive can be injected by descendants in other views.
  /// With [Visibility.local] (the default), only the directives of the
  /// template declaring its element (and of the same element) can inject it,
  /// not those of other templates (a component's view) nor lookups through
  /// an `Injector`.
  final Visibility visibility;
}

/// Marks a class as an AngularDart component.
class Component extends Directive {
  const Component({
    required super.selector,
    super.exportAs,
    super.providers = const [],
    super.visibility = Visibility.local,
    this.viewProviders = const [],
    this.exports = const [],
    this.changeDetection = ChangeDetectionStrategy.checkAlways,
    this.templateUrl,
    this.template,
    this.preserveWhitespace = false,
    this.styleUrls = const [],
    this.styles = const [],
    this.directives = const [],
    this.directiveTypes = const [],
    this.pipes = const [],
    this.encapsulation = ViewEncapsulation.emulated,
  });

  /// Providers visible to the component's view only.
  final List<Object> viewProviders;

  /// Identifiers (top-level functions and constants, enums, classes for
  /// static members) usable in the template.
  final List<Object?> exports;
  final ChangeDetectionStrategy changeDetection;
  final String? templateUrl;
  final String? template;

  /// Whether whitespace of the template is preserved (false: AngularDart's
  /// whitespace minimization).
  final bool preserveWhitespace;
  final List<String> styleUrls;
  final List<String> styles;

  /// Directives (and lists of directives) used by the template.
  final List<Object> directives;

  /// Type arguments of generic directives (see [Typed]).
  final List<Typed<Object>> directiveTypes;

  /// Pipes (and lists of pipes) used by the template.
  final List<Object> pipes;
  final ViewEncapsulation encapsulation;
}

/// Base of the AngularDart query annotations.
abstract class _Query {
  const _Query(this.selector, {this.descendants = false, this.first = false, this.read});

  /// A directive type, a token, or a comma separated list of template
  /// reference names.
  final Object selector;
  final bool descendants;
  final bool first;

  /// What to read from the matched element instead of the default.
  final Object? read;
}

/// The matching elements of the component's content, as a `List`.
class ContentChildren extends _Query {
  const ContentChildren(super.selector, {super.descendants = true, super.read});
}

/// The first matching element of the component's content.
class ContentChild extends _Query {
  const ContentChild(super.selector, {super.read}) : super(descendants: true, first: true);
}

/// The matching elements of the component's view, as a `List`.
class ViewChildren extends _Query {
  const ViewChildren(super.selector, {super.read}) : super(descendants: true);
}

/// The first matching element of the component's view.
class ViewChild extends _Query {
  const ViewChild(super.selector, {super.read}) : super(descendants: true, first: true);
}

/// Marks a class whose constructor dependencies are injected. Unlike
/// Angular's `@Injectable()`, the class is not provided anywhere: it must be
/// listed in providers.
class Injectable {
  const Injectable();
}

/// Generates an injector factory (`<name>$Injector`, emitted in the
/// library's `.template.dart`) from providers and [Module]s.
class GenerateInjector {
  const GenerateInjector(this.providersOrModules);

  const factory GenerateInjector.fromModules(List<Module> modules) = GenerateInjector;

  final List<Object> providersOrModules;
}

/// Specifies the type arguments of a generic directive used in a template
/// (`directiveTypes: [Typed<Foo<String>>()]`).
class Typed<T extends Object> {
  const Typed({this.on}) : typeArguments = null;

  const Typed.of(List<Object> this.typeArguments, {this.on});

  /// The template reference (`#name`) of the instance this applies to.
  final String? on;
  final List<Object>? typeArguments;
}

/// Called when any input of the directive changed, after all of them were
/// set and before `ngOnInit`/`ngDoCheck` (AngularDart's replacement of
/// `OnChanges`). The ngx_next view layer calls the hook.
typedef AfterChanges = AfterChangesHook;

/// Marks a member as used from templates only.
const Object visibleForTemplate = _VisibleForTemplate();

class _VisibleForTemplate {
  const _VisibleForTemplate();
}

/// Makes an OnPush component check the checkAlways components it hosts in
/// projected or imperatively loaded views (ngdart `changeDetectionLink`).
const Object changeDetectionLink = _ChangeDetectionLink();

class _ChangeDetectionLink {
  const _ChangeDetectionLink();
}
