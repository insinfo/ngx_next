// VM tests for the VM-safe event-dispatch (JSAction) primitives: event types
// and the inline early event contract script.
import 'package:ngx_next/src/core/primitives/event_dispatch/event_dispatch_shared.dart';
import 'package:test/test.dart';

void main() {
  group('event types', () {
    test('capture event types', () {
      expect(captureEventTypes, ['focus', 'blur', 'error', 'load', 'toggle']);
      for (final type in captureEventTypes) {
        expect(isCaptureEventType(type), isTrue, reason: type);
      }
      expect(isCaptureEventType('click'), isFalse);
      expect(isCaptureEventType('mouseenter'), isFalse);
    });

    test('early event types are bubble + capture event types', () {
      expect(earlyEventTypes, [...bubbleEventTypes, ...captureEventTypes]);
      for (final type in ['click', 'keydown', 'input', 'focus', 'blur']) {
        expect(isEarlyEventType(type), isTrue, reason: type);
      }
      // Non-bubbling mouse events need the (late) EventContract polyfill.
      for (final type in mouseSpecialEventTypes) {
        expect(isEarlyEventType(type), isFalse, reason: type);
      }
      expect(isEarlyEventType('animationend'), isFalse);
      expect(isEarlyEventType(EventType.custom), isFalse);
    });

    test('bubble event types match Angular', () {
      expect(bubbleEventTypes, hasLength(49));
      expect(bubbleEventTypes.toSet(), hasLength(bubbleEventTypes.length));
      expect(bubbleEventTypes.first, 'click');
      expect(bubbleEventTypes.last, 'beforematch');
      expect(bubbleEventTypes, containsAll(<String>['touchcancel', 'wheel']));
    });

    test('constants', () {
      expect(jsactionAttribute, 'jsaction');
      expect(Attribute.jsaction, 'jsaction');
      expect(Property.jsaction, '__jsaction');
      expect(Property.owner, '__owner');
      expect(Char.eventActionSeparator, ':');
      expect(Char.namespaceActionSeparator, '.');
      expect(KeyCode.enter, 13);
      expect(KeyCode.space, 32);
      expect(KeyCode.macEnter, 3);
      expect(mouseSpecialSupport, isFalse);
      expect(EventType.clickmod, 'clickmod');
      expect(EventType.clickonly, 'clickonly');
    });
  });

  group('contract binary', () {
    test('defines window.__jsaction_bootstrap', () {
      expect(EarlyJsactionGlobal.bootstrapFunction, '__jsaction_bootstrap');
      expect(
        eventDispatchContractScript,
        contains('w.${EarlyJsactionGlobal.bootstrapFunction}=function('),
      );
      expect(eventDispatchContractScript, endsWith('})(window);'));
    });

    test('stores app scoped data on window._ejsas[appId]', () {
      expect(EarlyJsactionGlobal.appScopedData, '_ejsas');
      expect(
          eventDispatchContractScript, contains('if(!w._ejsas)w._ejsas={};'));
      expect(eventDispatchContractScript, contains('w._ejsas[id]=x;'));
    });

    test('creates EarlyJsactionData with Angular property names', () {
      expect(EarlyJsactionDataProperty.all, ['c', 'q', 'et', 'etc', 'd', 'h']);
      final literal = RegExp(r'x=\{([^}]*)\}').firstMatch(
        eventDispatchContractScript,
      );
      expect(literal, isNotNull);
      expect(_keysOf(literal!.group(1)!), EarlyJsactionDataProperty.all);
    });

    test('creates EventInfo objects with Angular property names', () {
      expect(EventInfoProperty.fromParameters, [
        'eventType',
        'event',
        'targetElement',
        'eic',
        'timeStamp',
        'eia',
        'eirp',
        'eiack',
      ]);
      final literal = RegExp(r'd\(\{([^}]*)\}\)').firstMatch(
        eventDispatchContractScript,
      );
      expect(literal, isNotNull);
      expect(_keysOf(literal!.group(1)!), EventInfoProperty.fromParameters);
      expect(literal.group(1), contains('eventType:e.type'));
      expect(literal.group(1), contains('targetElement:e.target'));
      expect(literal.group(1), contains('eic:c'));
      expect(literal.group(1), contains('timeStamp:Date.now()'));
    });

    test('registers bubble listeners and capture listeners', () {
      expect(
        eventDispatchContractScript,
        contains('(p?x.etc:x.et).push(e);x.c.addEventListener(e,x.h,p)'),
      );
      expect(eventDispatchContractScript, contains('a(x,b);a(x,p,true)'));
    });

    test('is plain ES5 without dependencies', () {
      for (final token in ['=>', 'let ', 'const ', 'class ', '`', 'import']) {
        expect(eventDispatchContractScript, isNot(contains(token)));
      }
      expect(eventDispatchContractScript.length, lessThan(600));
    });

    test('builds the bootstrap call like platform-server', () {
      expect(eventDispatchScriptId, 'ng-event-dispatch-contract');
      expect(
        buildEventDispatchBootstrapCall('ng', ['click', 'keydown'], ['focus']),
        'window.__jsaction_bootstrap(document.body,"ng",'
        '["click","keydown"],["focus"]);',
      );
      expect(
        buildEventDispatchBootstrapCall('app', const [], const []),
        'window.__jsaction_bootstrap(document.body,"app",[],[]);',
      );
    });
  });
}

/// The property names of a JS object literal body `a:x,b:y`.
List<String> _keysOf(String objectLiteralBody) => [
      for (final entry in objectLiteralBody.split(','))
        entry.substring(0, entry.indexOf(':')).trim(),
    ];
