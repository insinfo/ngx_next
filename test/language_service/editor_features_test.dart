import 'package:ngx_next/src/language_service/api.dart';
import 'package:test/test.dart';

import 'fixture_files.dart';
import 'support.dart';

void main() {
  late Fixture f;
  const rel = 'lib/app.dart';

  setUp(() {
    f = Fixture({
      'lib/widgets.dart': widgetsDart,
      'lib/plain.dart': 'class Plain {}\n',
      rel: r"""
import 'package:ngx_next/core.dart';

import 'widgets.dart';

@Component(
  selector: 'app-root',
  imports: [Counter, ShoutPipe],
  template: r'''
<div>
  @if (user; as u) {
    <x-counter #ctr label="a" (changed)="onChange($event)"></x-counter>
  }
  @for (item of items; track item; let i = $index) {
    <span>{{ item | shout: '?' }}</span>
  }
</div>
@let total = items.length;
<p>{{ greet(title, 2) }}</p>
''',
)
class App {
  String title = 'Hello';
  String? user;
  final items = <String>[];
  void onChange(int v) {}
  String greet(String name, int times) => name;
}
""",
    });
  });

  tearDown(() => f.dispose());

  test('isAngularFile', () {
    expect(f.service.isAngularFile(f.path(rel)), isTrue);
    expect(f.service.isAngularFile(f.path('lib/widgets.dart')), isTrue);
    expect(f.service.isAngularFile(f.path('lib/plain.dart')), isFalse);
    expect(f.service.isAngularFile(f.path('README.md')), isFalse);
  });

  test('folding ranges cover blocks and multi-line elements', () {
    final ranges = f.service.getFoldingRanges(f.path(rel));
    final texts = [for (final r in ranges) f.textAt(rel, r)];
    expect(texts.where((t) => t.contains('<x-counter') && !t.contains('<div>') && !t.contains('@for')), isNotEmpty,
        reason: 'the @if body folds');
    expect(texts.where((t) => t.contains('<span>') && !t.contains('@if')), isNotEmpty, reason: 'the @for body folds');
    expect(texts.any((t) => t.contains('@if') && t.contains('@for')), isTrue, reason: 'the <div> folds');
  });

  test('semantic tokens classify component tags and template symbols', () {
    final result = f.service.getSemanticTokens(f.path(rel));
    final lines = f.texts[rel]!.split('\n');
    final tokens = <(String, String)>[];
    var line = 0;
    var char = 0;
    for (var i = 0; i < result.data.length; i += 5) {
      line += result.data[i];
      char = result.data[i] == 0 ? char + result.data[i + 1] : result.data[i + 1];
      final text = lines[line].substring(char, char + result.data[i + 2]);
      tokens.add((text, result.tokenTypes[result.data[i + 3]]));
    }
    expect(tokens, contains(('x-counter', 'class')));
    expect(tokens, contains(('ctr', 'variable')));
    expect(tokens, contains(('item', 'variable')));
    expect(tokens, contains(('shout', 'function')));
    expect(tokens, contains(('greet', 'member')));
    expect(tokens, contains(('title', 'property')));
    expect(tokens, isNot(contains(('span', 'class'))));
  });

  test('linked editing of start and end tags', () {
    final ranges = f.service.getLinkedEditingRanges(f.path(rel), f.at(rel, 'span>', delta: 2));
    expect(ranges, hasLength(2));
    expect(ranges.map((r) => f.textAt(rel, r)), ['span', 'span']);
    expect(f.service.getLinkedEditingRanges(f.path(rel), f.at(rel, 'title,')), isEmpty);
  });

  test('inlay hints show local, event, pipe and parameter types', () {
    final start = f.at(rel, "template: r'''");
    final end = f.at(rel, "''',");
    final hints = f.service.getInlayHints(f.path(rel), LsRange(start, end));
    final labels = hints.map((h) => h.label).toList();
    expect(labels, containsAll([': String', ': int', ': Counter', 'suffix:', 'times:']));
    final text = f.texts[rel]!;
    String before(({LsPosition position, String label}) h) {
      final off = offsetOf(text, h.position);
      final s = text.lastIndexOf(RegExp(r'[\s(;]'), off - 1) + 1;
      return text.substring(s, off);
    }

    expect(hints.where((h) => h.label == ': String').map(before), containsAll(['u', 'item', "'?'"]),
        reason: '@if alias, @for item and the pipe result');
    expect(hints.where((h) => h.label == ': int').map(before), containsAll(['i', 'total', 'changed']));
    expect(hints.where((h) => h.label == ': Counter').map(before), ['#ctr']);
    expect(hints.where((h) => h.label == 'name:'), hasLength(1));
  });

  test('document symbols outline the template', () {
    final symbols = f.service.getDocumentSymbols(f.path(rel));
    expect(symbols, hasLength(1));
    expect(symbols.single.name, 'App template');
    final root = symbols.single.children.cast<({String name, String kind, LsRange range, List<Object> children})>();
    expect(root.map((s) => s.name), ['<div>', '@let total', '<p>']);
    final div = root.first.children.cast<({String name, String kind, LsRange range, List<Object> children})>();
    expect(div.map((s) => s.name), ['@if (user; as u)', '@for (item of items)']);
    expect(div.first.kind, 'function');
    final forChildren = div.last.children.cast<({String name, String kind, LsRange range, List<Object> children})>();
    expect(forChildren.map((s) => s.name), containsAll(['let item', 'let i', '<span>']));
  });

  test('signature help for method calls and pipes', () {
    final help = f.service.getSignatureHelp(f.path(rel), f.at(rel, '2) }}'))!;
    expect(help.label, 'greet(String name, int times): String');
    expect(help.parameters, ['String name', 'int times']);
    expect(help.activeParameter, 1);
    final first = f.service.getSignatureHelp(f.path(rel), f.at(rel, 'title, 2'))!;
    expect(first.activeParameter, 0);
  });

  test('selection ranges expand from an identifier to the template', () {
    final ranges = f.service.getSelectionRanges(f.path(rel), f.at(rel, 'item | shout', delta: 1));
    final texts = [for (final r in ranges) f.textAt(rel, r)];
    expect(texts.first, 'item');
    expect(texts, contains("item | shout: '?'"));
    expect(texts.any((t) => t.startsWith('<span>') && t.endsWith('</span>')), isTrue);
    expect(texts.last, startsWith('<div>'));
    for (var i = 1; i < texts.length; i++) {
      expect(texts[i].length, greaterThanOrEqualTo(texts[i - 1].length), reason: 'ranges grow outward');
    }
  });
}
