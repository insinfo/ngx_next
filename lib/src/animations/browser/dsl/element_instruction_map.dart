// Port of angular/packages/animations/browser/src/dsl/element_instruction_map.ts.
import 'animation_timeline_instruction.dart';

/// Timeline instructions collected per element.
class ElementInstructionMap {
  final Map<Object, List<AnimationTimelineInstruction>> _map = {};

  /// The instructions of [element]; an empty (unmodifiable) list when there
  /// are none (Angular returns a new empty array).
  List<AnimationTimelineInstruction> get(Object element) => _map[element] ?? const <AnimationTimelineInstruction>[];

  void append(Object element, List<AnimationTimelineInstruction> instructions) {
    (_map[element] ??= <AnimationTimelineInstruction>[]).addAll(instructions);
  }

  bool has(Object element) => _map.containsKey(element);

  void clear() {
    _map.clear();
  }
}
