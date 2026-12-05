// Ported from angular/packages/compiler/src/property_mapping.ts
//
// Copyright Google LLC All Rights Reserved.
//
// Use of this source code is governed by an MIT-style license that can be
// found in the LICENSE file at https://angular.dev/license
//
// Dart port notes:
// * Lives under render3/ because it is (so far) only needed by the t2 binder.
// * `InputOrOutput` is a (non-final) class so that richer input/output metadata (e.g. inputs with
//   `required`/`transform`) can extend it.
// * `ClassPropertyMapping` is an `Iterable<T>` (TS: implements the iterator protocol).

/// The name of a class property that backs an input or output declared by a directive or component.
///
/// This type exists for documentation only.
typedef ClassPropertyName = String;

/// The name by which an input or output of a directive or component is bound in an Angular template.
///
/// This type exists for documentation only.
typedef BindingPropertyName = String;

/// An input or output of a directive that has both a named JavaScript class property on a component
/// or directive class, as well as an Angular template property name used for binding.
class InputOrOutput {
  const InputOrOutput({
    required this.classPropertyName,
    required this.bindingPropertyName,
    required this.isSignal,
  });

  /// The name of the JavaScript property on the component or directive instance for this input or
  /// output.
  final ClassPropertyName classPropertyName;

  /// The property name used to bind this input or output in an Angular template.
  final BindingPropertyName bindingPropertyName;

  /// Whether the input or output is signal based.
  final bool isSignal;
}

/// A mapping of component property and template binding property names, for example containing the
/// inputs of a particular directive or component.
///
/// A single component property has exactly one input/output annotation (and therefore one binding
/// property name) associated with it, but the same binding property name may be shared across many
/// component property names.
///
/// Allows bidirectional querying of the mapping - looking up all inputs/outputs with a given
/// property name, or mapping from a specific class property to its binding property name.
class ClassPropertyMapping<T extends InputOrOutput> extends Iterable<T> {
  ClassPropertyMapping._(this._forwardMap)
      : _reverseMap = _reverseMapFromForwardMap(_forwardMap);

  /// Mapping from class property names to the single `InputOrOutput` for that class property.
  final Map<ClassPropertyName, T> _forwardMap;

  /// Mapping from property names to one or more `InputOrOutput`s which share that name.
  final Map<BindingPropertyName, List<T>> _reverseMap;

  /// Construct a `ClassPropertyMapping` with no entries.
  static ClassPropertyMapping<T> empty<T extends InputOrOutput>() {
    return ClassPropertyMapping<T>._(<ClassPropertyName, T>{});
  }

  /// Construct a `ClassPropertyMapping` from a primitive JS object which maps class property names
  /// to either binding property names or an array that contains both names, which is used in on-disk
  /// metadata formats (e.g. in .d.ts files).
  ///
  /// Values of [obj] must be either a `String` (the binding property name) or a `T`.
  static ClassPropertyMapping<T> fromMappedObject<T extends InputOrOutput>(
      Map<String, Object> obj) {
    final forwardMap = <ClassPropertyName, T>{};

    for (final classPropertyName in obj.keys) {
      final value = obj[classPropertyName];
      InputOrOutput inputOrOutput;

      if (value is String) {
        inputOrOutput = InputOrOutput(
          classPropertyName: classPropertyName,
          bindingPropertyName: value,
          // Inputs/outputs not captured via an explicit `InputOrOutput` mapping
          // value are always considered non-signal. This is the string shorthand.
          isSignal: false,
        );
      } else {
        inputOrOutput = value as InputOrOutput;
      }

      forwardMap[classPropertyName] = inputOrOutput as T;
    }

    return ClassPropertyMapping<T>._(forwardMap);
  }

  /// Merge two mappings into one, with class properties from `b` taking precedence over class
  /// properties from `a`.
  static ClassPropertyMapping<T> merge<T extends InputOrOutput>(
    ClassPropertyMapping<T> a,
    ClassPropertyMapping<T> b,
  ) {
    final forwardMap = Map<ClassPropertyName, T>.of(a._forwardMap);
    b._forwardMap.forEach((classPropertyName, inputOrOutput) {
      forwardMap[classPropertyName] = inputOrOutput;
    });

    return ClassPropertyMapping<T>._(forwardMap);
  }

  /// All class property names mapped in this mapping.
  List<ClassPropertyName> get classPropertyNames => _forwardMap.keys.toList();

  /// All binding property names mapped in this mapping.
  List<BindingPropertyName> get propertyNames => _reverseMap.keys.toList();

  /// Check whether a mapping for the given property name exists.
  bool hasBindingPropertyName(BindingPropertyName propertyName) {
    return _reverseMap.containsKey(propertyName);
  }

  /// Lookup all `InputOrOutput`s that use this `propertyName`.
  List<T>? getByBindingPropertyName(String propertyName) {
    return _reverseMap.containsKey(propertyName)
        ? List<T>.unmodifiable(_reverseMap[propertyName]!)
        : null;
  }

  /// Lookup the `InputOrOutput` associated with a `classPropertyName`.
  T? getByClassPropertyName(String classPropertyName) {
    return _forwardMap.containsKey(classPropertyName)
        ? _forwardMap[classPropertyName]!
        : null;
  }

  /// Convert this mapping to a primitive JS object which maps each class property directly to the
  /// binding property name associated with it.
  Map<ClassPropertyName, BindingPropertyName> toDirectMappedObject() {
    final obj = <ClassPropertyName, BindingPropertyName>{};
    _forwardMap.forEach((classPropertyName, inputOrOutput) {
      obj[classPropertyName] = inputOrOutput.bindingPropertyName;
    });
    return obj;
  }

  /// Convert this mapping to a primitive JS object which maps each class property either to itself
  /// (for cases where the binding property name is the same) or to an array which contains both
  /// names if they differ.
  ///
  /// This object format is used when mappings are serialized (for example into .d.ts files).
  /// [transform] Function used to transform the values of the generated map.
  Map<ClassPropertyName, O> toJointMappedObject<O>(O Function(T value) transform) {
    final obj = <ClassPropertyName, O>{};
    _forwardMap.forEach((classPropertyName, inputOrOutput) {
      obj[classPropertyName] = transform(inputOrOutput);
    });
    return obj;
  }

  /// Implement the iterator protocol and return entry objects which contain the class and binding
  /// property names (and are useful for destructuring).
  @override
  Iterator<T> get iterator => _forwardMap.values.iterator;
}

Map<BindingPropertyName, List<T>> _reverseMapFromForwardMap<T extends InputOrOutput>(
  Map<ClassPropertyName, T> forwardMap,
) {
  final reverseMap = <BindingPropertyName, List<T>>{};
  for (final inputOrOutput in forwardMap.values) {
    reverseMap
        .putIfAbsent(inputOrOutput.bindingPropertyName, () => <T>[])
        .add(inputOrOutput);
  }
  return reverseMap;
}
