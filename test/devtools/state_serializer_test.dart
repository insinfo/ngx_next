import 'package:ngx_next/devtools.dart';
import 'package:ngx_next/src/core/signals/signals.dart';
import 'package:test/test.dart';

enum Color { red }

class Point {
  Point(this.x, this.y);
  final int x;
  final int y;
  Map<String, Object?> toJson() => {'x': x, 'y': y};
}

class Opaque {}

void main() {
  test('prop types', () {
    expect(getPropType(1), PropType.number);
    expect(getPropType(1.5), PropType.number);
    expect(getPropType('s'), PropType.string);
    expect(getPropType(null), PropType.nullType);
    expect(getPropType(true), PropType.boolean);
    expect(getPropType(BigInt.one), PropType.bigInt);
    expect(getPropType(#sym), PropType.symbol);
    expect(getPropType(() {}), PropType.function);
    expect(getPropType(DateTime(2020)), PropType.date);
    expect(getPropType([1]), PropType.array);
    expect(getPropType({1}), PropType.set);
    expect(getPropType({'a': 1}), PropType.object);
    expect(getPropType({1: 'a'}), PropType.map);
    expect(getPropType(Opaque()), PropType.object);
    expect(getPropType(signal(1)), PropType.number);
    expect(getPropType(computed<int>(() => throw StateError('x'))), PropType.unknown);
  });

  test('previews and editability', () {
    final state = serializeDirectiveState(<String, Object?>{
      'n': 1,
      's': 'hi',
      'b': false,
      'nil': null,
      'list': [1, 2, 3],
      'set': {1, 2},
      'map': {1: 2},
      'date': DateTime.utc(2020, 1, 2),
      'fn': () {},
      'big': BigInt.from(12345678901234567),
      'sig': signal(3),
      'ro': computed(() => 'x'),
      'enum': Color.red,
      'point': Point(1, 2),
      'opaque': Opaque(),
      'empty': <String, Object?>{},
    });
    expect(state['n']!.preview, '1');
    expect(state['n']!.editable, isTrue);
    expect(state['n']!.value, 1);
    expect(state['s']!.preview, '"hi"');
    expect(state['b']!.preview, 'false');
    expect(state['nil']!.preview, 'null');
    expect(state['nil']!.editable, isTrue);
    expect(state['list']!.preview, 'Array(3)');
    expect(state['list']!.expandable, isTrue);
    expect(state['list']!.editable, isFalse);
    expect(state['set']!.preview, 'Set(2)');
    expect(state['set']!.expandable, isFalse);
    expect(state['map']!.preview, 'Map(1)');
    expect(state['date']!.preview, 'Date(2020-01-02T00:00:00.000Z)');
    expect(state['date']!.editable, isFalse);
    expect(state['fn']!.preview, 'ƒ (...)');
    expect(state['big']!.preview, '12345678901234567n');
    expect(state['sig']!.preview, 'Signal(3)');
    expect(state['sig']!.containerType, ContainerType.writableSignal);
    expect(state['sig']!.editable, isTrue);
    expect(state['sig']!.value, 3);
    expect(state['ro']!.preview, 'Readonly Signal("x")');
    expect(state['ro']!.editable, isFalse);
    expect(state['enum']!.preview, 'Color.red');
    expect(state['point']!.preview, 'Point {...}');
    expect(state['point']!.expandable, isTrue);
    expect(state['opaque']!.preview, 'Opaque {}');
    expect(state['opaque']!.expandable, isFalse);
    expect(state['empty']!.preview, '{}');
  });

  test('depth limits: one level below a value, nested only on request', () {
    final value = {
      'a': {
        'b': {'c': 1}
      }
    };
    final d = serializeValue(value, 1);
    final level1 = d.nested! as Map<String, Descriptor>;
    expect(level1['a']!.expandable, isTrue);
    expect(level1['a']!.hasValue, isFalse);
    final deep = deeplySerializeSelectedProperties(value, const [
      NestedProp('a', [NestedProp('b', [])])
    ]);
    final a = deep['a']!.nested! as Map<String, Descriptor>;
    expect(a['b']!.type, PropType.object);
    final top = serializeDirectiveState(value);
    expect(top['a']!.hasValue, isFalse);
  });

  test('throwing getters serialize as errors', () {
    final state = serializeDirectiveState(<String, Object?>{'bad': computed<int>(() => throw StateError('boom'))});
    expect(state['bad']!.type, PropType.unknown);
    expect(state['bad']!.preview, startsWith('Signal(⚠️ Error)'));
  });

  test('toJson objects are read-only snapshots', () {
    final state = serializeDirectiveState(Point(3, 4));
    expect(state.keys, ['x', 'y']);
    expect(state['x']!.value, 3);
    expect(state['x']!.editable, isFalse);
  });

  test('mutateNestedProp', () {
    final list = [1, 2];
    final map = <String, Object?>{'list': list, 'sig': signal(<String, Object?>{'k': 1})};
    mutateNestedProp(map, ['list', '1'], 5);
    expect(list, [1, 5]);
    mutateNestedProp(map, ['sig', 'k'], 2);
    expect((map['sig']! as WritableSignal<Map<String, Object?>>)(), {'k': 2});
    expect(() => mutateNestedProp(map, ['nope'], 1), throwsA(isA<DevToolsError>()));
    expect(() => mutateNestedProp(map, ['list', '9'], 1), throwsA(isA<DevToolsError>()));
    expect(() => mutateNestedProp(map, ['__proto__'], 1), throwsA(isA<DevToolsError>()));
    expect(() => mutateNestedProp(<String, Object?>{'ro': computed(() => 1)}, ['ro'], 2), throwsA(isA<DevToolsError>()));
    expect(() => mutateNestedProp(map, [], 1), throwsA(isA<DevToolsError>()));
  });

  test('sanitizeObject', () {
    final cyclic = <String, Object?>{};
    cyclic['self'] = cyclic;
    expect(sanitizeObject({'f': () {}, 'n': 1, 'c': cyclic, 'p': Point(1, 2)}), {
      'f': '[Non-serializable data]',
      'n': 1,
      'c': {'self': '[Circular]'},
      'p': {'x': 1, 'y': 2},
    });
  });

  test('functionName', () {
    expect(functionName(_namedGuard), '_namedGuard');
    expect(functionName(() {}), '[Function]');
  });
}

bool _namedGuard() => true;
