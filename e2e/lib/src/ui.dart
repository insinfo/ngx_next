import 'dart:async';

import 'package:playwright/playwright.dart';

import 'page_scripts.dart';

/// A screenshot and DOM snapshot taken by a flow step.
class Snapshot {
  Snapshot(this.name, this.png, this.dom);
  final String name;
  final List<int> png;
  final String dom;
}

/// A failed expectation of a flow.
class FlowFailure implements Exception {
  FlowFailure(this.message);
  final String message;
  @override
  String toString() => message;
}

/// What flows drive: the same flow runs against every ngx_next variant and
/// against the Angular reference app, so it only uses selectors and
/// framework-independent checks.
class Ui {
  Ui(this.page, this.origin, {required this.framework, this.hydration = false});

  final Page page;
  final String origin;

  /// `ngx` or `angular`.
  final String framework;

  final List<Snapshot> snapshots = [];

  /// Whether pages are server-rendered and hydrated: the first [goto]
  /// records [hydrationReport].
  final bool hydration;

  /// Server nodes the client re-created and client nodes the server did not
  /// render, right after the first hydration (see `hydrationReportScript`).
  Map<String, Object?>? hydrationReport;

  /// Console messages and page errors (`[type] text`).
  final List<String> console = [];

  Duration timeout = const Duration(seconds: 10);

  Future<void> goto(String path) async {
    await page.goto('$origin$path', timeout: const Duration(seconds: 60));
    await settle();
    if (hydration && hydrationReport == null) {
      hydrationReport = (await page.evaluate(hydrationReportScript) as Map<Object?, Object?>).cast<String, Object?>();
    }
  }

  /// Waits until the app rendered: rAF + macrotask, until every running
  /// animation finished, then the same again.
  /// Opens [path], which redirects to [to] (with the router, or with the
  /// meta refresh of a redirect page of `ngx build`), and settles there.
  Future<void> gotoAndFollow(String path, String to) async {
    await page.goto('$origin$path', timeout: const Duration(seconds: 60));
    await expectPath(to);
    await page.waitForLoadState();
    await settle();
  }

  Future<void> settle() async {
    await page.evaluate(settleScript);
    await page.evaluate(animationsDoneScript);
    await page.evaluate(settleScript);
  }

  Future<void> click(String selector) async {
    await page.locator(selector).click(timeout: timeout);
    await settle();
  }

  Future<void> fill(String selector, String text) async {
    await page.locator(selector).fill(text, timeout: timeout);
    await settle();
  }

  /// Types [text] key by key (keydown/keypress/input/keyup events).
  Future<void> type(String selector, String text) async {
    await page.locator(selector).pressSequentially(text, timeout: timeout);
    await settle();
  }

  Future<void> press(String selector, String key) async {
    await page.locator(selector).press(key, timeout: timeout);
    await settle();
  }

  Future<void> check(String selector, [bool checked = true]) async {
    await page.locator(selector).setChecked(checked, timeout: timeout);
    await settle();
  }

  Future<void> select(String selector, String value) async {
    await page.locator(selector).selectOption(value, timeout: timeout);
    await settle();
  }

  Future<void> blur(String selector) async {
    await page.locator(selector).blur();
    await settle();
  }

  Future<void> back() async {
    await page.goBack();
    await settle();
  }

  Future<void> forward() async {
    await page.goForward();
    await settle();
  }

  String get path => Uri.parse(page.url()).path;

  Future<String> text(String selector) async => page.locator(selector).first.textContent(timeout: timeout);

  Future<int> count(String selector) => page.locator(selector).count();

  /// Waits until the trimmed, whitespace-collapsed text of [selector] equals
  /// [expected] (a String) or matches it (a RegExp).
  Future<void> expectText(String selector, Pattern expected) async {
    // Whitespace (also U+202F, used by CLDR time formats) is collapsed on both sides.
    final deadline = DateTime.now().add(timeout);
    var last = '<missing>';
    if (expected is String) expected = expected.replaceAll(RegExp(r'\s+'), ' ').trim();
    while (true) {
      if (await count(selector) > 0) {
        last = (await text(selector)).replaceAll(RegExp(r'\s+'), ' ').trim();
        final ok = expected is RegExp ? expected.hasMatch(last) : last == expected;
        if (ok) return;
      }
      if (DateTime.now().isAfter(deadline)) {
        throw FlowFailure('expected text of $selector to ${expected is RegExp ? 'match ${expected.pattern}' : 'be "$expected"'}, got "$last"');
      }
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
  }

  /// Waits until [selector] matches [n] elements.
  Future<void> expectCount(String selector, int n) async {
    final deadline = DateTime.now().add(timeout);
    while (true) {
      final c = await count(selector);
      if (c == n) return;
      if (DateTime.now().isAfter(deadline)) throw FlowFailure('expected $n × $selector, found $c');
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
  }

  Future<void> expectPath(String expected) async {
    final deadline = DateTime.now().add(timeout);
    while (path != expected) {
      if (DateTime.now().isAfter(deadline)) throw FlowFailure('expected path $expected, at $path');
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
  }

  Future<void> expectTitle(String expected) async {
    final t = await page.title();
    if (t != expected) throw FlowFailure('expected document title "$expected", got "$t"');
  }

  /// Evaluates [js] (a function expression) in the page.
  Future<Object?> eval(String js) async => await page.evaluate(js) as Object?;

  /// Records a full-page screenshot and the normalized DOM as step [name].
  Future<void> snap(String name) async {
    await settle();
    final png = await page.screenshot(fullPage: true, animations: 'disabled', caret: 'hide', timeout: const Duration(seconds: 30));
    final dom = await page.evaluate(domSnapshotScript) as String;
    snapshots.add(Snapshot(name, png, dom));
  }
}
