// Port of angular/packages/core/primitives/dom-navigation/testing/test/
// fake_platform_navigation.spec.ts.
import 'dart:async';

import 'package:ngx_next/router.dart';
import 'package:ngx_next/router_testing.dart';
import 'package:test/test.dart';

late FakeNavigation navigation;
late List<FakeNavigateEvent> navigateEvents;
late List<NavigationCurrentEntryChangeEvent> entryChanges;
late List<LocationChangeEvent> popStates;
late List<NavigationInterceptOptions> pendingInterceptOptions;
late Completer<FakeNavigateEvent> _nextNavigateEvent;
void Function(FakeNavigateEvent event)? extraNavigateCallback;

Future<FakeNavigateEvent> nextNavigateEvent() => _nextNavigateEvent.future;

void clearEvents() {
  navigateEvents.clear();
  entryChanges.clear();
  popStates.clear();
}

Future<void> timeout([int ms = 0]) => Future<void>.delayed(Duration(milliseconds: ms));

/// Whether [future] is still pending after the microtasks have run.
Future<bool> isPending(Future<Object?> future) async {
  var done = false;
  future.then((_) => done = true, onError: (_) => done = true);
  await timeout();
  return !done;
}

Future<List<FakeNavigationHistoryEntry>> setUpEntries({bool hash = false}) async {
  final prefix = hash ? '#' : '/';
  final entries = <FakeNavigationHistoryEntry>[];
  for (var i = 1; i <= 3; i++) {
    pendingInterceptOptions.add(const NavigationInterceptOptions());
    entries.add(await navigation.navigate('${prefix}page$i', state: {'page$i': true}).finished
        as FakeNavigationHistoryEntry);
  }
  clearEvents();
  return entries;
}

List<FakeNavigationHistoryEntry> setUpEntriesWithHistory() {
  final entries = <FakeNavigationHistoryEntry>[];
  for (var i = 1; i <= 3; i++) {
    navigation.pushState({'page$i': true}, '', '/page$i');
    entries.add(navigation.currentEntry);
  }
  clearEvents();
  return entries;
}

void expectEntry(NavigationHistoryEntry entry, String url, String key, String id, int index) {
  expect((entry.url, entry.key, entry.id, entry.index, entry.sameDocument), (url, key, id, index, true));
}

void expectTraversal(FakeNavigateEvent event, FakeNavigationHistoryEntry entry) {
  expect(event.navigationType, NavigationType.traverse);
  expect((event.canIntercept, event.userInitiated, event.info), (true, false, null));
  final destination = event.destination;
  expect((destination.url, destination.key, destination.id, destination.index, destination.sameDocument),
      (entry.url, entry.key, entry.id, entry.index, true));
  expect(destination.getState(), entry.getState());
  expect(destination.getHistoryState(), entry.getHistoryState());
}

void expectCounts({required int navigates, required int changes, required int pops}) =>
    expect((navigateEvents.length, entryChanges.length, popStates.length), (navigates, changes, pops));

Matcher throwsNavigation(String name) =>
    throwsA(isA<FakeNavigationException>().having((e) => e.name, 'name', name));

void main() {
  setUp(() {
    navigation = FakeNavigation('https://test.com');
    navigateEvents = [];
    entryChanges = [];
    popStates = [];
    pendingInterceptOptions = [];
    extraNavigateCallback = null;
    _nextNavigateEvent = Completer<FakeNavigateEvent>();
    navigation.onNavigate((e) {
      final event = e as FakeNavigateEvent;
      final next = _nextNavigateEvent;
      _nextNavigateEvent = Completer<FakeNavigateEvent>();
      next.complete(event);
      navigateEvents.add(event);
      if (pendingInterceptOptions.isNotEmpty) event.intercept(pendingInterceptOptions.removeAt(0));
      extraNavigateCallback?.call(event);
    });
    navigation.onCurrentEntryChange((event) => entryChanges.add(event));
    navigation.onPopState((event) => popStates.add(event));
  });

  group('navigate', () {
    test('push URL', () async {
      final initialEntry = navigation.currentEntry;
      expectEntry(initialEntry, 'https://test.com/', '0', '0', 0);
      expect(initialEntry.getState(), isNull);
      pendingInterceptOptions.add(const NavigationInterceptOptions());
      final result = navigation.navigate('/test');
      expect(navigateEvents, hasLength(1));
      final event = navigateEvents[0];
      expect((event.canIntercept, event.hashChange, event.info, event.navigationType, event.userInitiated),
          (true, false, null, NavigationType.push, false));
      final destination = event.destination;
      expect((destination.url, destination.key, destination.id, destination.index, destination.sameDocument),
          ('https://test.com/test', '', '', -1, false));
      final committed = await result.committed;
      expectEntry(committed, 'https://test.com/test', '1', '1', 1);
      expect(committed.getState(), isNull);
      expectCounts(navigates: 1, changes: 1, pops: 0);
      expect(entryChanges[0].navigationType, NavigationType.push);
      expect(entryChanges[0].from, same(initialEntry));
      expect(await result.finished, same(committed));
      expect(navigation.currentEntry, same(committed));
      expectCounts(navigates: 1, changes: 1, pops: 0);
    });

    test('replace URL', () async {
      final initialEntry = navigation.currentEntry;
      pendingInterceptOptions.add(const NavigationInterceptOptions());
      final result = navigation.navigate('/test', history: NavigationHistoryBehavior.replace);
      expect(navigateEvents.single.navigationType, NavigationType.replace);
      final committed = await result.committed;
      expectEntry(committed, 'https://test.com/test', '0', '1', 0);
      expect(entryChanges.single.navigationType, NavigationType.replace);
      expect(entryChanges.single.from, same(initialEntry));
      expect(await result.finished, same(committed));
      expect(popStates, isEmpty);
    });

    for (final history in [NavigationHistoryBehavior.auto, NavigationHistoryBehavior.replace]) {
      test('${history.name} URL with state, info and hashchange', () async {
        pendingInterceptOptions.add(const NavigationInterceptOptions());
        const state = {'test': true};
        const info = {'info': true};
        final result = navigation.navigate('/test', state: state, info: info, history: history);
        expect(navigateEvents.single.destination.getState(), state);
        expect(navigateEvents.single.info, same(info));
        final committed = await result.committed;
        expect(committed.getState(), state);
        expect(await result.finished, same(committed));
        expectCounts(navigates: 1, changes: 1, pops: 0);

        final hash = navigation.navigate('#hash', history: history);
        expect(navigateEvents.last.destination.url, 'https://test.com/test#hash');
        expect(navigateEvents.last.hashChange, isTrue);
        final hashEntry = await hash.committed;
        expect(hashEntry.url, 'https://test.com/test#hash');
        expect(await hash.finished, same(hashEntry));
        expectCounts(navigates: 2, changes: 2, pops: 0);
      });

      test('${history.name} URL with handler', () async {
        final handler = Completer<void>();
        pendingInterceptOptions.add(NavigationInterceptOptions(handler: () => handler.future));
        final result = navigation.navigate('/test', history: history);
        final committed = await result.committed;
        final push = history == NavigationHistoryBehavior.auto;
        expectEntry(committed, 'https://test.com/test', push ? '1' : '0', '1', push ? 1 : 0);
        expectCounts(navigates: 1, changes: 1, pops: 0);
        expect(await isPending(result.finished), isTrue);
        handler.complete();
        expect(await result.finished, same(committed));
      });

      test('${history.name} with interruption', () async {
        pendingInterceptOptions.add(NavigationInterceptOptions(handler: () => Completer<void>().future));
        final result = navigation.navigate('/test', history: history);
        final event = navigateEvents.single;
        await result.committed;
        expect(await isPending(result.finished), isTrue);
        pendingInterceptOptions.add(const NavigationInterceptOptions());
        final interrupt = navigation.navigate('/interrupt');
        await expectLater(result.finished, throwsNavigation('AbortError'));
        expect(event.signal.aborted, isTrue);
        await interrupt.committed;
        expectCounts(navigates: 2, changes: 2, pops: 0);
        await interrupt.finished;
      });

      test('${history.name} with handler reject', () async {
        final handler = Completer<void>();
        pendingInterceptOptions.add(NavigationInterceptOptions(handler: () => handler.future));
        final result = navigation.navigate('/test', history: history);
        await result.committed;
        expect(await isPending(result.finished), isTrue);
        final error = Exception('rejected');
        handler.completeError(error);
        await expectLater(result.finished, throwsA(same(error)));
        expect(navigateEvents.single.signal.aborted, isTrue);
      });
    }

    test('deferred commit', () async {
      final handler = Completer<void>();
      final precommit = Completer<void>();
      pendingInterceptOptions.add(
          NavigationInterceptOptions(handler: () => handler.future, precommitHandler: (_) => precommit.future));
      final result = navigation.navigate('/test');
      expect(await isPending(result.committed), isTrue);
      expect(navigation.currentEntry.url, 'https://test.com/');
      precommit.complete();
      final committed = await result.committed;
      expectEntry(committed, 'https://test.com/test', '1', '1', 1);
      expectCounts(navigates: 1, changes: 1, pops: 0);
      expect(await isPending(result.finished), isTrue);
      handler.complete();
      expect(await result.finished, same(committed));
    });

    test('deferred commit without a handler finishes after the commit', () async {
      final precommit = Completer<void>();
      pendingInterceptOptions.add(NavigationInterceptOptions(precommitHandler: (_) => precommit.future));
      final result = navigation.navigate('/test');
      expect(await isPending(result.committed), isTrue);
      precommit.complete();
      expect(await result.finished, same(await result.committed));
    });

    for (final (name, handler) in <(String, Future<void> Function(Object))>[
      ('rejects', Future<void>.error),
      ('throws', (error) => throw error),
    ]) {
      test('precommitHandler $name', () async {
        final error = Exception('precommitHandler');
        pendingInterceptOptions.add(NavigationInterceptOptions(precommitHandler: (_) => handler(error)));
        final result = navigation.navigate('/test');
        await expectLater(result.committed, throwsA(same(error)));
        await expectLater(result.finished, throwsA(same(error)));
        expect(navigation.currentEntry.url, 'https://test.com/');
        expectCounts(navigates: 1, changes: 0, pops: 0);
      });

      test('precommitHandler $name during pushState and replaceState', () async {
        final error = Exception('precommitHandler');
        for (final change in [navigation.pushState, navigation.replaceState]) {
          pendingInterceptOptions.add(NavigationInterceptOptions(precommitHandler: (_) => handler(error)));
          change(null, '', '/test');
          await timeout();
          expect(navigateEvents.last.signal.aborted, isTrue);
          expect(navigateEvents.last.signal.reason, same(error));
          expect(navigation.currentEntry.url, 'https://test.com/');
          expect(entryChanges, isEmpty);
        }
      });
    }

    test('push, finish, push does not result in abort of first', () async {
      pendingInterceptOptions.add(const NavigationInterceptOptions());
      await navigation.navigate('/test').finished;
      final event = navigateEvents.single;
      pendingInterceptOptions.add(const NavigationInterceptOptions());
      await navigation.navigate('/other').finished;
      expect(event.signal.aborted, isFalse);
    });

    // Not in Angular's spec.
    test('a navigation superseded before its commit does not change the URL', () async {
      final precommit = Completer<void>();
      pendingInterceptOptions.add(NavigationInterceptOptions(precommitHandler: (_) => precommit.future));
      final result = navigation.navigate('/test');
      await navigation.navigate('/other').finished;
      precommit.complete();
      await expectLater(result.committed, throwsNavigation('AbortError'));
      expect(navigation.currentEntry.url, 'https://test.com/other');
    });

    // Not in Angular's spec.
    test('preventDefault cancels the navigation', () async {
      extraNavigateCallback = (event) => event.preventDefault();
      final result = navigation.navigate('/test');
      await expectLater(result.committed, throwsNavigation('AbortError'));
      await expectLater(result.finished, throwsNavigation('AbortError'));
      expect(navigation.currentEntry.url, 'https://test.com/');
      expect(navigation.transition, isNull);
    });
  });

  group('precommitHandler with history API', () {
    test('is invoked', () async {
      for (final (change, url) in [(navigation.pushState, 'pushed'), (navigation.replaceState, 'replaced')]) {
        var called = false;
        pendingInterceptOptions.add(NavigationInterceptOptions(precommitHandler: (_) async => called = true));
        change(null, '', '/$url');
        await timeout();
        expect(called, isTrue);
        expect(navigation.currentEntry.url, 'https://test.com/$url');
      }
    });

    for (final replace in [false, true]) {
      final name = replace ? 'replaceState' : 'pushState';
      void change(String url) =>
          replace ? navigation.replaceState(null, '', url) : navigation.pushState(null, '', url);

      test('redirect during $name changes the URL and the history', () async {
        navigation.pushState(null, '', '/initial');
        await timeout();
        for (final (history, added) in [(NavigationHistoryBehavior.push, 1), (NavigationHistoryBehavior.replace, 0)]) {
          pendingInterceptOptions.add(NavigationInterceptOptions(
              precommitHandler: (controller) async => controller.redirect('/redirected', history: history)));
          final entries = navigation.entries().length;
          change('/changed');
          await timeout();
          expect(navigation.currentEntry.url, 'https://test.com/redirected');
          expect(navigation.entries(), hasLength(entries + added));
        }
      });

      test('redirect during $name changes info and state', () async {
        const info = {'isRedirected': true};
        const state = {'redirected': 1};
        pendingInterceptOptions.add(NavigationInterceptOptions(
            precommitHandler: (controller) async => controller.redirect('/redirected', info: info, state: state)));
        change('/changed');
        final event = navigateEvents.last;
        await timeout();
        expect(event.info, same(info));
        expect(navigation.currentEntry.getState(), state);
      });
    }
  });

  group('traversal', () {
    test('traverses back and forward', () async {
      expect((navigation.canGoBack, navigation.canGoForward), (false, false));
      final [first, _, third] = await setUpEntries();
      expect((navigation.canGoBack, navigation.canGoForward), (true, false));
      for (final (from, to) in [(third, first), (first, third)]) {
        clearEvents();
        final result = navigation.traverseTo(to.key);
        final event = await nextNavigateEvent();
        expectTraversal(event, to);
        expect(event.hashChange, isFalse);
        expect(await result.committed, same(to));
        expect(entryChanges.single.navigationType, NavigationType.traverse);
        expect(entryChanges.single.from, same(from));
        expect(popStates.single.state, isNull);
        expect(popStates.single.hasUAVisualTransition, isFalse);
        expect(await result.finished, same(to));
        expect(navigation.currentEntry, same(to));
        expectCounts(navigates: 1, changes: 1, pops: 1);
        expect((navigation.canGoBack, navigation.canGoForward), (true, to == first));
      }
    });

    test('propagates a UA visual transition to the popstate event', () async {
      await setUpEntries();
      extraNavigateCallback = (event) => event.hasUAVisualTransition = true;
      await navigation.back().finished;
      expect(popStates.single.hasUAVisualTransition, isTrue);
    });

    test('traverses with hashchange', () async {
      final [first, _, third] = await setUpEntries(hash: true);
      final hashChanges = <LocationChangeEvent>[];
      navigation.onHashChange(hashChanges.add);
      for (final entry in [first, third]) {
        clearEvents();
        final result = navigation.traverseTo(entry.key);
        expect((await nextNavigateEvent()).hashChange, isTrue);
        await result.committed;
        expect(navigation.currentEntry, same(entry));
        expectCounts(navigates: 1, changes: 1, pops: 1);
        await result.finished;
      }
      expect(hashChanges.map((e) => e.newUrl), ['https://test.com/#page1', 'https://test.com/#page3']);
    });

    test('traverses with info', () async {
      final [first, ...] = await setUpEntries();
      const info = {'test': true};
      for (final traverse in [
        () => navigation.traverseTo(first.key, info: info),
        () => navigation.forward(info: info),
        () => navigation.back(info: info),
      ]) {
        final result = traverse();
        expect((await nextNavigateEvent()).info, same(info));
        await result.finished;
      }
    });

    test('traverses with history state', () async {
      final [first, ...] = setUpEntriesWithHistory();
      final result = navigation.traverseTo(first.key);
      expect((await nextNavigateEvent()).destination.getHistoryState(), {'page1': true});
      await result.committed;
      expect(popStates.single.state, {'page1': true});
      await result.finished;
    });

    test('traverses with handler', () async {
      final [first, ...] = await setUpEntries();
      final handler = Completer<void>();
      pendingInterceptOptions.add(NavigationInterceptOptions(handler: () => handler.future));
      final result = navigation.traverseTo(first.key);
      expect(await result.committed, same(first));
      expectCounts(navigates: 1, changes: 1, pops: 1);
      expect(await isPending(result.finished), isTrue);
      handler.complete();
      expect(await result.finished, same(first));
    });

    test('traverses with interruption', () async {
      final [first, ...] = await setUpEntries();
      pendingInterceptOptions.add(NavigationInterceptOptions(handler: () => Completer<void>().future));
      final result = navigation.traverseTo(first.key);
      final event = await nextNavigateEvent();
      await result.committed;
      expect(event.signal.aborted, isFalse);
      pendingInterceptOptions.add(const NavigationInterceptOptions());
      final interrupt = navigation.navigate('/interrupt');
      await expectLater(result.finished, throwsNavigation('AbortError'));
      expect(event.signal.aborted, isTrue);
      await interrupt.finished;
      expectCounts(navigates: 2, changes: 2, pops: 1);
    });

    test('traverses with reject', () async {
      final [first, ...] = await setUpEntries();
      final handler = Completer<void>();
      pendingInterceptOptions.add(NavigationInterceptOptions(handler: () => handler.future));
      final result = navigation.traverseTo(first.key);
      await result.committed;
      final error = Exception('rejected');
      handler.completeError(error);
      await expectLater(result.finished, throwsA(same(error)));
      expect(navigateEvents.single.signal.aborted, isTrue);
      expect(navigation.currentEntry, same(first));
    });

    test('invalid traversals', () async {
      for (final result in [navigation.traverseTo('non-existent'), navigation.back(), navigation.forward()]) {
        await expectLater(result.committed, throwsNavigation('InvalidStateError'));
        await expectLater(result.finished, throwsNavigation('InvalidStateError'));
      }
      expectCounts(navigates: 0, changes: 0, pops: 0);
    });

    test('back and forward', () async {
      final [first, second, _] = await setUpEntries();
      final back = navigation.back();
      expectTraversal(await nextNavigateEvent(), second);
      expect(await back.finished, same(second));
      await navigation.traverseTo(first.key).finished;
      final forward = navigation.forward();
      expectTraversal(await nextNavigateEvent(), second);
      expect(await forward.finished, same(second));
    });

    test('traverses synchronously', () async {
      final [_, second, _] = await setUpEntries();
      navigation.setSynchronousTraversalsForTesting(true);
      final result = navigation.back();
      expect(navigation.currentEntry, same(second));
      expect(await result.committed, same(second));
      expect(await result.finished, same(second));
    });

    test('traversal to the current entry', () async {
      final result = navigation.traverseTo(navigation.currentEntry.key);
      expect(await result.committed, same(navigation.currentEntry));
      expect(await result.finished, same(navigation.currentEntry));
      expectCounts(navigates: 0, changes: 0, pops: 0);
    });

    test('second traversal to same entry', () async {
      final [first, ...] = await setUpEntries();
      final result = navigation.traverseTo(first.key);
      final duplicate = navigation.traverseTo(first.key);
      expect(result.committed, same(duplicate.committed));
      expect(result.finished, same(duplicate.finished));
      await Future.wait([result.finished, duplicate.finished]);
      expectCounts(navigates: 1, changes: 1, pops: 1);
    });

    test('queues traversals', () async {
      final [first, second, _] = await setUpEntries();
      final firstResult = navigation.traverseTo(first.key);
      final secondResult = navigation.traverseTo(second.key);
      expect(await firstResult.committed, same(first));
      expectCounts(navigates: 1, changes: 1, pops: 1);
      expect(await firstResult.finished, same(first));
      expect(navigation.currentEntry, same(first));
      expect(await secondResult.committed, same(second));
      expectCounts(navigates: 2, changes: 2, pops: 2);
      expect(await secondResult.finished, same(second));
    });
  });

  group('integration', () {
    test('queues traversals after navigate', () async {
      final [first, second, _] = await setUpEntries();
      final firstResult = navigation.traverseTo(first.key);
      final secondResult = navigation.traverseTo(second.key);
      pendingInterceptOptions.add(const NavigationInterceptOptions());
      final navigateResult = navigation.navigate('/page4', state: {'page4': true});
      final entry = await navigateResult.committed;
      expect(entry.url, 'https://test.com/page4');
      expectCounts(navigates: 1, changes: 1, pops: 0);
      expect(await navigateResult.finished, same(entry));
      expect(await firstResult.finished, same(first));
      expectCounts(navigates: 2, changes: 2, pops: 1);
      expect(await secondResult.finished, same(second));
      expectCounts(navigates: 3, changes: 3, pops: 2);
      expect(navigation.currentEntry, same(second));
    });

    test('subsequent traversal works after cancelled traversal', () async {
      final [first, second, third] = await setUpEntries();
      await navigation.traverseTo(first.key).finished;
      final error = Exception('cancelled');
      pendingInterceptOptions.add(NavigationInterceptOptions(precommitHandler: (_) => Future.error(error)));
      final result = navigation.traverseTo(second.key);
      await expectLater(result.committed, throwsA(same(error)));
      await expectLater(result.finished, throwsA(same(error)));
      expect(navigation.currentEntry, same(first));
      navigation.go(2);
      expect((await nextNavigateEvent()).destination.key, third.key);
      await timeout();
      expect(navigation.currentEntry, same(third));
    });
  });

  group('history API', () {
    for (final replace in [false, true]) {
      final name = replace ? 'replace' : 'push';
      void change(Object? state, String url) =>
          replace ? navigation.replaceState(state, '', url) : navigation.pushState(state, '', url);

      test('$name URL', () {
        final initialEntry = navigation.currentEntry;
        change({'test': true}, '/test');
        final event = navigateEvents.single;
        expect((event.canIntercept, event.hashChange, event.info, event.navigationType, event.userInitiated),
            (true, false, null, replace ? NavigationType.replace : NavigationType.push, false));
        final destination = event.destination;
        expect((destination.url, destination.key, destination.id, destination.index, destination.sameDocument),
            ('https://test.com/test', '', '', -1, true));
        expect(destination.getState(), isNull);
        expect(destination.getHistoryState(), {'test': true});
        final entry = navigation.currentEntry;
        expectEntry(entry, 'https://test.com/test', replace ? '0' : '1', '1', replace ? 0 : 1);
        expect(entry.getState(), isNull);
        expect(entry.getHistoryState(), {'test': true});
        expectCounts(navigates: 1, changes: 1, pops: 0);
        expect(entryChanges.single.from, same(initialEntry));

        change(null, '#test');
        expect(navigateEvents.last.hashChange, isTrue);
        expect(navigation.currentEntry.url, 'https://test.com/test#test');
      });

      test('$name with interruption and reject', () async {
        pendingInterceptOptions.add(NavigationInterceptOptions(handler: () => Completer<void>().future));
        change(null, '/test');
        expect(navigation.currentEntry.url, 'https://test.com/test');
        final event = navigateEvents.single;
        pendingInterceptOptions.add(const NavigationInterceptOptions());
        final interrupt = navigation.navigate('/interrupt');
        expect(event.signal.aborted, isTrue);
        await interrupt.finished;

        pendingInterceptOptions.add(NavigationInterceptOptions(handler: () => Future.error(Exception('rejected'))));
        change(null, '/reject');
        await timeout();
        expect(navigateEvents.last.signal.aborted, isTrue);
      });
    }

    test('go back and forward', () async {
      final [first, _, third] = await setUpEntries();
      for (final (from, to, direction) in [(third, first, -2), (first, third, 2)]) {
        clearEvents();
        navigation.go(direction);
        expectTraversal(await nextNavigateEvent(), to);
        expect(entryChanges.single.navigationType, NavigationType.traverse);
        expect(entryChanges.single.from, same(from));
        expect(navigation.currentEntry, same(to));
        expectCounts(navigates: 1, changes: 1, pops: 1);
      }
    });

    test('go with hashchange and history state', () async {
      final [first, ...] = setUpEntriesWithHistory();
      navigation.go(-2);
      expect((await nextNavigateEvent()).destination.getHistoryState(), first.getHistoryState());
      expect(popStates.single.state, {'page1': true});
      await setUpEntries(hash: true);
      navigation.go(-2);
      expect((await nextNavigateEvent()).hashChange, isTrue);
    });

    test('go with interruption', () async {
      final [first, ...] = await setUpEntries();
      pendingInterceptOptions.add(NavigationInterceptOptions(handler: () => Completer<void>().future));
      navigation.go(-2);
      final event = await nextNavigateEvent();
      expect(navigation.currentEntry, same(first));
      expect(event.signal.aborted, isFalse);
      pendingInterceptOptions.add(const NavigationInterceptOptions());
      await navigation.navigate('/interrupt').finished;
      expect(event.signal.aborted, isTrue);
    });

    test('go with reject', () async {
      final [first, ...] = await setUpEntries();
      final handler = Completer<void>();
      pendingInterceptOptions.add(NavigationInterceptOptions(handler: () => handler.future));
      navigation.go(-2);
      final event = await nextNavigateEvent();
      expect(event.signal.aborted, isFalse);
      handler.completeError(Exception('rejected'));
      await event.signal.whenAborted;
      expect(navigation.currentEntry, same(first));
    });

    test('go synchronously', () async {
      final [_, second, _] = await setUpEntries();
      navigation.setSynchronousTraversalsForTesting(true);
      navigation.go(-1);
      expect(navigation.currentEntry, same(second));
    });

    test('go out of bounds', () async {
      navigation.go(-1);
      navigation.go(1);
      await timeout();
      expect(navigateEvents, isEmpty);
    });

    Future<void> expectQueue(List<FakeNavigationHistoryEntry> entries) async {
      for (final (i, entry) in entries.indexed) {
        expect((await nextNavigateEvent()).destination.key, entry.key);
        expect(navigation.currentEntry, same(entry));
        expectCounts(navigates: i + 1, changes: i + 1, pops: i + 1);
      }
    }

    test('go queues', () async {
      final [first, second, _] = await setUpEntries();
      navigation
        ..go(-1)
        ..go(-1);
      await expectQueue([second, first]);
      clearEvents();
      navigation
        ..go(2)
        ..go(-1);
      await expectQueue([navigation.entries()[3], second]);
    });

    test('go queues with back and forward', () async {
      final [first, second, third] = await setUpEntries();
      navigation.back();
      navigation.go(-1);
      await expectQueue([second, first]);
      clearEvents();
      navigation.forward();
      navigation.go(1);
      await expectQueue([second, third]);
    });

    test('go after synchronous navigate', () async {
      final [_, second, third] = await setUpEntries();
      navigation.go(-1); // To /page2.
      pendingInterceptOptions.add(const NavigationInterceptOptions());
      final interrupt = navigation.navigate('/interrupt'); // On top of /page3.
      navigation.go(-1); // From /interrupt to /page3.
      expect(navigation.currentEntry, same(await interrupt.finished));
      expectCounts(navigates: 1, changes: 1, pops: 0);
      expect((await nextNavigateEvent()).destination.key, second.key);
      expect((await nextNavigateEvent()).destination.key, third.key);
      expect(navigation.currentEntry, same(third));
      expectCounts(navigates: 3, changes: 3, pops: 2);
    });
  });

  group('redirect', () {
    test('changes the destination, the history and the state', () async {
      for (final (history, length) in [
        (NavigationHistoryBehavior.auto, 2),
        (NavigationHistoryBehavior.push, 3),
        (NavigationHistoryBehavior.replace, 3),
      ]) {
        pendingInterceptOptions.add(NavigationInterceptOptions(
            precommitHandler: (controller) async =>
                controller.redirect('/redirected', state: {'a': 1}, history: history)));
        final entry = await navigation.navigate('/initial').committed;
        expect(entry.url, 'https://test.com/redirected');
        expect(entry.getState(), {'a': 1});
        expect(navigation.entries(), hasLength(length));
      }
    });

    test('keeps the state when it is omitted', () async {
      pendingInterceptOptions.add(
          NavigationInterceptOptions(precommitHandler: (controller) async => controller.redirect('/redirected')));
      expect((await navigation.navigate('/initial', state: {'a': 1}).committed).getState(), {'a': 1});
    });

    test('throws for traversals', () async {
      await setUpEntries();
      pendingInterceptOptions.add(NavigationInterceptOptions(
          precommitHandler: (controller) async =>
              expect(() => controller.redirect('/redirected'), throwsNavigation('InvalidStateError'))));
      await navigation.back().finished;
      expect(navigateEvents, hasLength(1));
    });
  });

  group('addHandler', () {
    test('executes post-commit handlers registered during precommit', () async {
      final order = <String>[];
      pendingInterceptOptions.add(NavigationInterceptOptions(
        precommitHandler: (controller) {
          order.add('precommit');
          controller.addHandler(() => order.add('postcommit-from-precommit'));
        },
        handler: () => order.add('postcommit'),
      ));
      await navigation.navigate('/test').finished;
      expect(order, ['precommit', 'postcommit', 'postcommit-from-precommit']);
    });

    test('waits for the added handlers', () async {
      final handler = Completer<void>();
      late NavigationPrecommitController controller;
      pendingInterceptOptions.add(NavigationInterceptOptions(precommitHandler: (c) {
        controller = c;
        c.addHandler(() => handler.future);
      }));
      final result = navigation.navigate('/test');
      expect(await isPending(result.finished), isTrue);
      handler.complete();
      await result.finished;
      expect(() => controller.addHandler(() {}), throwsNavigation('InvalidStateError'));
    });
  });

  group('updateCurrentEntry', () {
    test('changes a copy of the state', () {
      final entry = navigation.currentEntry;
      final state = {'count': 1};
      navigation.updateCurrentEntry(state: state);
      state['count'] = 2;
      (entry.getState()! as Map)['count'] = 3;
      expect(navigation.currentEntry, same(entry));
      expect(entry.getState(), {'count': 1});
      expect(entryChanges.single.from, same(entry));
      expect(entryChanges.single.navigationType, isNull);
    });
  });

  group('reload', () {
    test('dispatches a navigate event and keeps the entry', () async {
      final entry = navigation.currentEntry;
      var disposed = false;
      entry.onDispose(() => disposed = true);
      var handled = false;
      pendingInterceptOptions.add(NavigationInterceptOptions(handler: () => handled = true));
      final result = navigation.reload(info: 'reloadInfo');
      final event = navigateEvents.single;
      expect((event.navigationType, event.info), (NavigationType.reload, 'reloadInfo'));
      final destination = event.destination;
      expect((destination.url, destination.key, destination.id, destination.index), (entry.url, '', '', -1));
      expect(await result.finished, same(entry));
      expect(handled, isTrue);
      expect(disposed, isFalse);
    });

    test('keeps or changes the state', () async {
      navigation.updateCurrentEntry(state: {'a': 1});
      expect((await navigation.reload().finished).getState(), {'a': 1});
      expect((await navigation.reload(state: {'b': 2}).finished).getState(), {'b': 2});
      expect((await navigation.reload(state: null).finished).getState(), isNull);
    });
  });

  group('events', () {
    test('an entry is disposed when it is replaced', () async {
      final entry = navigation.currentEntry;
      final events = <String>[];
      entry.onDispose(() => events.add('kept'));
      entry.onDispose(() => events.add('removed'))();
      await navigation.navigate('/replaced', history: NavigationHistoryBehavior.replace).finished;
      expect(events, ['kept']);
    });

    test('navigatesuccess, once and removed listeners', () async {
      final events = <String>[];
      navigation.onNavigate((_) => events.add('once'), once: true);
      navigation.onNavigate((_) => events.add('removed'))();
      navigation.onNavigateSuccess(() => events.add('success'));
      await navigation.navigate('/a').finished;
      await timeout();
      await navigation.navigate('/b').finished;
      await timeout();
      expect(events, ['once', 'success', 'success']);
    });

    test('navigateerror', () async {
      final error = Exception('handler failure');
      Object? reported;
      navigation.onNavigateError((e) => reported = e);
      pendingInterceptOptions.add(NavigationInterceptOptions(handler: () => throw error));
      await expectLater(navigation.navigate('/test').finished, throwsA(same(error)));
      expect(reported, same(error));
    });
  });
}
