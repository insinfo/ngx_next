// The ngtest entry point in browsers compiled with dart:html: as in ngtest
// 5.0.0-dev.3, `NgTestFixture.rootElement` and the host of `NgTestBed` are
// `dart:html` elements, so tests infer the types they did with ngtest.
@TestOn('browser && !dart2wasm')
library;

// ignore: deprecated_member_use
import 'dart:html';

import 'package:ngx_next/compat/ngdart/angular.dart';
import 'package:ngx_next/compat/ngtest/ngtest.dart';
import 'package:test/test.dart';

import 'html_test.template.dart' as ng;

@Component(
  selector: 'chip-list',
  template: '<span class="chip" *ngFor="let c of chips">{{ c }}</span>',
  directives: [NgFor],
)
class ChipList {
  final chips = ['Suggestions', 'All'];
}

void main() {
  tearDown(disposeAnyRunningTest);

  test('rootElement is a dart:html Element', () async {
    final host = DivElement();
    document.body!.append(host);
    addTearDown(host.remove);
    final fixture = await NgTestBed<ChipList>(ng.ChipListNgFactory, host: host).create();
    // Analysis sees the platform-neutral (dynamic) API; dart2js the
    // dart:html one.
    expect(fixture.rootElement, isA<Element>());
    expect(fixture.rootElement.parent, same(host));
    // Inferred as with ngtest: List<String>, whose `any` takes a
    // `bool Function(String)`.
    final chips = fixture.rootElement.querySelectorAll('.chip').map((e) => e.text?.trim() ?? '').toList();
    expect(chips.any((t) => t.startsWith('Sug')), isTrue);
    expect(chips, ['Suggestions', 'All']);
    await fixture.dispose();
  });
}
