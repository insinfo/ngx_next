// Helpers for the forms directive tests: directives are created in an
// injection context that provides the element (`ElementRef`), the server
// `Renderer` and the other node-level tokens, as the compiled views do.
import 'package:ngx_next/forms.dart';
import 'package:ngx_next/src/core/application_ref.dart';
import 'package:ngx_next/src/core/di/injector.dart';
import 'package:ngx_next/src/core/render/renderer.dart';
import 'package:ngx_next/src/core/view/view.dart' show ChangeDetectorRef, ElementRef;
import 'package:ngx_next/src/forms/directives/radio_control_value_accessor.ngx.dart' as radio_ngx;
import 'package:ngx_next/src/platform/server/dom.dart';
import 'package:ngx_next/src/platform/server/server_renderer.dart';

/// A `ChangeDetectorRef` counting `markForCheck` calls.
class FakeChangeDetectorRef implements ChangeDetectorRef {
  int markForCheckCount = 0;

  @override
  void markForCheck() => markForCheckCount++;

  @override
  void detach() {}

  @override
  void reattach() {}

  @override
  void detectChanges() {}

  @override
  void checkNoChanges() {}
}

/// An accessor recording the last written value (Angular's
/// `DummyControlValueAccessor`).
class DummyControlValueAccessor with ControlValueAccessor {
  Object? writtenValue;

  @override
  void registerOnChange(void Function(Object? value) fn) {}

  @override
  void registerOnTouched(void Function() fn) {}

  @override
  void writeValue(Object? obj) {
    writtenValue = obj;
  }
}

/// A server-DOM test bed: an application (for `ApplicationRef`-dependent
/// directives) and helpers creating elements and directives.
class FormsTestBed {
  FormsTestBed._(this.app, this.document, this.renderer);

  static Future<FormsTestBed> start({List<Object> providers = const [], String platformId = 'server'}) async {
    // What a compiled component importing forms does before it is created:
    // registers the `providedIn: 'root'` services (`RadioControlRegistry`).
    radio_ngx.ngxInit();
    final doc = SDocument();
    final renderer = ServerRenderer(doc);
    final app = await createApplicationRef(
      renderer: renderer,
      platformId: platformId,
      document: doc,
      providers: providers,
    );
    return FormsTestBed._(app, doc, renderer);
  }

  final ApplicationRef app;
  final SDocument document;
  final ServerRenderer renderer;
  final FakeChangeDetectorRef cdr = FakeChangeDetectorRef();

  /// Creates an element (appended to [parent] or to the body).
  SElement element(String tag, {Map<String, String> attrs = const {}, SElement? parent}) {
    final e = renderer.createElement(tag) as SElement;
    attrs.forEach((k, v) => renderer.setAttribute(e, k, v));
    renderer.appendChild(parent ?? document.body, e);
    return e;
  }

  /// Runs [factory] in an injection context for [element]: `ElementRef`,
  /// `Renderer`, `ChangeDetectorRef` and the given [providers], under the
  /// application injector.
  T create<T>(SElement element, T Function() factory, {List<Object> providers = const []}) {
    final injector = EnvironmentInjector(
      [
        ValueProvider(ElementRef, ElementRef<Object>(element)),
        ValueProvider(Renderer, renderer),
        ValueProvider(ChangeDetectorRef, cdr),
        ...providers,
      ],
      app.injector,
      name: 'test element',
    );
    return runInInjectionContext(injector, factory);
  }

  /// Creates a [DefaultValueAccessor] for an `<input>`.
  DefaultValueAccessor defaultAccessor([SElement? input]) =>
      create(input ?? element('input'), DefaultValueAccessor.new);

  /// Runs a change detection pass (after-render hooks included).
  void tick() => app.tick();

  void destroy() => app.destroy();
}

/// A change event whose target is [target].
class FakeEvent implements DomEvent {
  FakeEvent(this.type, [this.target]);

  @override
  final String type;

  @override
  final DomEventTarget? target;

  @override
  DomEventTarget? get currentTarget => target;

  @override
  String? get key => null;

  @override
  String? get code => null;

  @override
  bool get altKey => false;

  @override
  bool get ctrlKey => false;

  @override
  bool get metaKey => false;

  @override
  bool get shiftKey => false;

  @override
  num? get clientX => null;

  @override
  num? get clientY => null;
  @override
  int? get button => null;

  bool _defaultPrevented = false;

  @override
  void preventDefault() => _defaultPrevented = true;

  @override
  void stopPropagation() {}

  @override
  bool get defaultPrevented => _defaultPrevented;

  @override
  Object get native => this;
}

/// Whether the server-DOM `<option>`s of [select] are selected.
List<bool> selectedStates(SElement select) => [
      for (final child in select.children)
        if (child is SElement && child.tagName == 'option') child.hasAttribute('selected'),
    ];
