// Port of angular/packages/platform-browser/test/dom/events/
// event_manager_spec.ts (the specs on plugins).
import 'package:ngx_next/core.dart';
import 'package:ngx_next/testing.dart';
import 'package:test/test.dart';

import 'components.ngx.dart';

class OncePlugin extends EventManagerPlugin {
  @override
  bool supports(String eventName) => eventName.endsWith('.once');

  @override
  void Function() addEventListener(Object target, String eventName, void Function(DomEvent event) handler, [ListenerOptions? options]) {
    late final void Function() remove;
    return remove = manager.addEventListener(target, eventName.substring(0, eventName.length - 5), (event) {
      remove();
      handler(event);
    });
  }
}

class FakePlugin extends EventManagerPlugin {
  FakePlugin(this.events);

  final List<String> events;
  final Map<String, void Function(DomEvent)> handlers = {};

  @override
  bool supports(String eventName) => events.contains(eventName);

  @override
  void Function() addEventListener(Object target, String eventName, void Function(DomEvent event) handler, [ListenerOptions? options]) {
    handlers[eventName] = handler;
    return () => handlers.remove(eventName);
  }
}

void main() {
  registerTestBedHooks(setUp, tearDown);

  test('the last plugin that supports the event handles it', () {
    final first = FakePlugin(['click', 'dblclick']);
    final last = FakePlugin(['dblclick']);
    TestBed.configureTestingModule(providers: [
      provideEventManagerPlugins([() => first, () => last]),
    ]);
    final manager = TestBed.inject<EventManager>(EventManager);
    expect(first.manager, same(manager));
    void click(DomEvent _) {}
    void dblclick(DomEvent _) {}
    final remove = manager.addEventListener('document', 'click', click);
    manager.addEventListener('document', 'dblclick', dblclick);
    expect(first.handlers, {'click': click});
    expect(last.handlers, {'dblclick': dblclick});
    remove();
    expect(first.handlers, isEmpty);
  });

  test('templates and host listeners use the plugins, other events the renderer', () {
    TestBed.configureTestingModule(providers: [
      provideEventManagerPlugins([OncePlugin.new]),
    ]);
    final fixture = TestBed.createComponent(EventsCmpNgDef)..detectChanges();
    final log = fixture.componentInstance.log;
    final button = querySelector(fixture.nativeElement, 'button')!;
    dispatchEvent(button, 'click');
    dispatchEvent(button, 'click');
    expect(log, ['once', 'click', 'click']);
    log.clear();
    final input = querySelector(fixture.nativeElement, 'input')!;
    dispatchEvent(input, 'keydown', key: 'a');
    dispatchEvent(input, 'keydown', key: 'Enter');
    expect(log, ['enter']);
    log.clear();
    // Bubbles up to the window.
    dispatchEvent(input, 'resize');
    dispatchEvent(input, 'resize');
    expect(log, ['resized']);
  });

  test('Renderer.listen with once', () {
    final fixture = TestBed.createComponent(EventsCmpNgDef)..detectChanges();
    final button = querySelector(fixture.nativeElement, 'button')!;
    var count = 0;
    TestBed.inject<Renderer>(Renderer).listen(button, 'ping', (_) => count++, const ListenerOptions(once: true));
    dispatchEvent(button, 'ping');
    dispatchEvent(button, 'ping');
    expect(count, 1);
  });
}
