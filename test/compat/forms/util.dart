// Helpers of the AngularDart forms compatibility tests: the counterparts of
// ngtest's `NgTestBed.create` / `NgTestFixture.update` on ngx_next's
// TestBed, and platform-neutral element access (the tests run against the
// server DOM in the VM).
import 'package:ngx_next/core.dart';
import 'package:ngx_next/src/core/render/renderer.dart' show ElementHandle, Renderer;
import 'package:ngx_next/testing.dart';
import 'package:test/test.dart';

/// Creates [def], lets [beforeChangeDetection] initialize the component and
/// stabilizes the fixture (ngtest's `NgTestBed.create`).
Future<ComponentFixture<T>> create<T>(ComponentDef<T> def, {void Function(T component)? beforeChangeDetection}) async {
  final fixture = TestBed.createComponent(def);
  beforeChangeDetection?.call(fixture.componentInstance);
  await update(fixture);
  return fixture;
}

/// Runs [fn] and stabilizes the fixture: change detection until the
/// microtasks and timers the forms schedule (control registration,
/// `ngModelChange` deliveries) have run and their effects are rendered
/// (ngtest's `NgTestFixture.update`).
Future<void> update<T>(ComponentFixture<T> fixture, [void Function(T component)? fn]) async {
  fn?.call(fixture.componentInstance);
  for (var i = 0; i < 4; i++) {
    fixture.detectChanges();
    await Future<void>.delayed(Duration.zero);
  }
  fixture.detectChanges();
}

/// The [ElementHandle] of [node].
ElementHandle handleOf(ComponentFixture<Object?> fixture, Object node) =>
    fixture.componentRef.injector.get<Renderer>(Renderer).elementHandle(node);

/// The handle of the first element matching [selector].
ElementHandle query(ComponentFixture<Object?> fixture, String selector) {
  final node = querySelector(fixture.nativeElement, selector);
  if (node == null) fail('No element matches $selector');
  return handleOf(fixture, node);
}

/// The handles of the elements matching [selector].
List<ElementHandle> queryAll(ComponentFixture<Object?> fixture, String selector) =>
    [for (final node in querySelectorAll(fixture.nativeElement, selector)) handleOf(fixture, node)];

/// Dispatches [type] on the element of [handle].
void dispatch(ElementHandle handle, String type) {
  dispatchEvent(handle.native, type);
}

Matcher throwsWith(String s) => throwsA(predicate((e) => e.toString().contains(s)));
