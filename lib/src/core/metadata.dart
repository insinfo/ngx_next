// Ported from angular/packages/core/src/metadata/directives.ts, ng_module.ts,
// di/injectable.ts and change_detection/constants.ts.
//
// These annotations carry no runtime behaviour: the `ngx` compiler reads them
// from source (without package:analyzer) and generates `*.ngx.dart` parts.

enum ChangeDetectionStrategy {
  /// Checked on every application tick (Angular's `Default`, renamed `Eager` in v21+).
  eager,

  /// Checked only when marked dirty: an input changed, a bound event fired, a
  /// signal read by the template changed, or `markForCheck()` was called.
  onPush,
}

/// Style encapsulation policies of a component (Angular's `ViewEncapsulation`).
enum ViewEncapsulation {
  /// Emulates Shadow DOM: the component's host element gets a
  /// `_nghost-<appId>-<componentId>` attribute, the elements of its template
  /// a `_ngcontent-<appId>-<componentId>` attribute, and its styles are
  /// rewritten to only match those attributes. The default.
  emulated,

  /// No encapsulation: the component's styles apply to the whole document.
  none,

  /// Uses the browser's Shadow DOM: the component's view is rendered in a
  /// shadow root of its host element, together with its styles and the
  /// styles of the other components of the application. Rendered as
  /// [emulated] on the server.
  shadowDom,

  /// Like [shadowDom], but the shadow root only gets the component's own
  /// styles: no other style of the application leaks into it.
  ///
  /// Experimental (Angular 21).
  experimentalIsolatedShadowDom;

  /// Angular's numeric value of this policy (`ViewEncapsulation.Emulated` is
  /// 0, `None` 2, `ShadowDom` 3, `ExperimentalIsolatedShadowDom` 4), used
  /// by the debug APIs and in component ids.
  int get code => switch (this) {
        ViewEncapsulation.emulated => 0,
        ViewEncapsulation.none => 2,
        ViewEncapsulation.shadowDom => 3,
        ViewEncapsulation.experimentalIsolatedShadowDom => 4,
      };
}

/// Marks a class as an Angular directive.
class Directive {
  const Directive({
    this.selector,
    this.inputs = const [],
    this.outputs = const [],
    this.providers = const [],
    this.exportAs,
    this.host = const {},
    this.hostDirectives = const [],
    this.standalone = true,
  });

  final String? selector;
  final List<String> inputs;
  final List<String> outputs;
  final List<Object> providers;
  final String? exportAs;

  /// Static attributes (`'role': 'button'`), property bindings
  /// (`'[class.active]': 'isActive'`) and listeners (`'(click)': 'onClick()'`).
  final Map<String, String> host;

  /// Directives applied to every host element of this directive, before it:
  /// directive classes (none of their inputs and outputs is exposed) or
  /// [HostDirective]s naming the inputs and outputs templates can bind.
  final List<Object> hostDirectives;
  final bool standalone;
}

/// An entry of [Directive.hostDirectives] exposing some inputs and outputs of
/// [directive] (Angular's `{directive, inputs, outputs}` object).
///
/// ```dart
/// @Directive(
///   selector: '[menu]',
///   hostDirectives: [
///     HostDirective(Tooltip, inputs: ['text: menuTooltip'], outputs: ['opened']),
///     Focusable,
///   ],
/// )
/// class Menu {}
/// ```
class HostDirective {
  const HostDirective(this.directive, {this.inputs = const [], this.outputs = const []});

  /// The directive class.
  final Type directive;

  /// Public names of the exposed inputs, optionally renamed
  /// (`'publicName: alias'`).
  final List<String> inputs;

  /// Public names of the exposed outputs, optionally renamed
  /// (`'publicName: alias'`).
  final List<String> outputs;
}

/// Marks a class as an Angular component and supplies its template.
class Component extends Directive {
  const Component({
    super.selector,
    super.inputs,
    super.outputs,
    super.providers,
    super.exportAs,
    super.host,
    super.hostDirectives,
    super.standalone,
    this.template,
    this.templateUrl,
    this.styles = const [],
    this.styleUrls = const [],
    this.styleUrl,
    this.imports = const [],
    this.viewProviders = const [],
    this.changeDetection = ChangeDetectionStrategy.eager,
    this.encapsulation = ViewEncapsulation.emulated,
    this.preserveWhitespaces = false,
    this.animations = const [],
    this.schemas = const [],
  });

  final String? template;
  final String? templateUrl;
  final List<String> styles;
  final List<String> styleUrls;
  final String? styleUrl;

  /// Components, directives and pipes usable in the template.
  final List<Object> imports;
  final List<Object> viewProviders;
  final ChangeDetectionStrategy changeDetection;
  final ViewEncapsulation encapsulation;
  final bool preserveWhitespaces;

  /// Legacy animation triggers (`trigger(...)` of
  /// `package:ngx_next/animations.dart`) usable as `[@name]` in the
  /// template and host bindings. Needs `provideAnimations()` (or
  /// `provideNoopAnimations()`) in the application providers.
  final List<Object> animations;

  /// The schemas allowing elements and properties of the template that are
  /// not known: [customElementsSchema] and [noErrorsSchema].
  final List<SchemaMetadata> schemas;
}

/// A schema of a component (see [Component.schemas]).
final class SchemaMetadata {
  const SchemaMetadata._(this.name);

  /// The name of the schema.
  final String name;
}

/// Allows the elements named with dash case (`-`), the naming convention of
/// custom elements, and any property on them (Angular's
/// `CUSTOM_ELEMENTS_SCHEMA`).
const SchemaMetadata customElementsSchema = SchemaMetadata._('custom-elements');

/// Allows any element and any property (Angular's `NO_ERRORS_SCHEMA`).
///
/// It hides real errors of the template: prefer [customElementsSchema].
const SchemaMetadata noErrorsSchema = SchemaMetadata._('no-errors-schema');

/// Marks a class as a pipe.
class Pipe {
  const Pipe(this.name, {this.pure = true, this.standalone = true});
  final String name;
  final bool pure;
  final bool standalone;
}

/// Marks a class as available to DI.
///
/// As in Angular, a `providedIn` injectable can say how its token is created
/// with one of [useFactory], [useExisting], [useValue] or [useClass]
/// (e.g. an abstract class resolved by a factory).
class Injectable {
  const Injectable({this.providedIn = 'root', this.useFactory, this.useExisting, this.useValue, this.useClass});

  /// `'root'`, `'platform'`, `'any'` or null.
  final String? providedIn;

  /// A function creating the instance, run in an injection context (it may
  /// call `inject()`).
  final Function? useFactory;

  /// A token whose instance is used instead.
  final Object? useExisting;

  /// A constant value used as the instance.
  final Object? useValue;

  /// A class instantiated instead. It must be constructible without
  /// arguments (dependencies come from `inject()`).
  final Type? useClass;
}

/// Marks a class as a service: available to dependency injection in the whole
/// application, unless [autoProvided] is false.
///
/// Unlike an [Injectable], its constructor takes no dependencies: the class
/// calls `inject()`.
class Service {
  const Service({this.autoProvided = true, this.factory});

  /// Whether the service is provided without being listed in `providers`.
  final bool autoProvided;

  /// A function creating the instance, run in an injection context (it may
  /// call `inject()`).
  final Function? factory;
}

/// Decorator-style input (prefer the `input()` signal function).
class Input {
  const Input([this.alias, this.required = false, this.transform]);
  final String? alias;
  final bool required;
  final Function? transform;
}

/// Decorator-style output (prefer the `output()` function).
class Output {
  const Output([this.alias]);
  final String? alias;
}

class HostBinding {
  const HostBinding([this.hostPropertyName]);
  final String? hostPropertyName;
}

class HostListener {
  const HostListener(this.eventName, [this.args = const []]);
  final String eventName;
  final List<String> args;
}

/// Parameter annotations for constructor injection.
class Inject {
  const Inject(this.token);
  final Object token;
}

class Optional {
  const Optional();
}

class Self {
  const Self();
}

class SkipSelf {
  const SkipSelf();
}

class Host {
  const Host();
}

/// Injects a static attribute of the host element.
class Attribute {
  const Attribute(this.attributeName);
  final String attributeName;
}

// Lifecycle hooks (same names and semantics as Angular).
abstract interface class OnInit {
  void ngOnInit();
}

abstract interface class OnChanges {
  void ngOnChanges(Map<String, SimpleChange> changes);
}

/// AngularDart's `AfterChanges` lifecycle hook (exported by
/// `package:ngx_next/compat/ngdart/angular.dart` as `AfterChanges`): called
/// after inputs of the directive changed (including the first time they are
/// set), before `ngOnInit` and `ngDoCheck`.
abstract interface class AfterChangesHook {
  void ngAfterChanges();
}

abstract interface class DoCheck {
  void ngDoCheck();
}

abstract interface class AfterContentInit {
  void ngAfterContentInit();
}

abstract interface class AfterContentChecked {
  void ngAfterContentChecked();
}

abstract interface class AfterViewInit {
  void ngAfterViewInit();
}

abstract interface class AfterViewChecked {
  void ngAfterViewChecked();
}

class SimpleChange {
  SimpleChange(this.previousValue, this.currentValue, this.firstChange);
  final Object? previousValue;
  final Object? currentValue;
  final bool firstChange;
  bool isFirstChange() => firstChange;
  @override
  String toString() => 'SimpleChange($previousValue -> $currentValue)';
}
