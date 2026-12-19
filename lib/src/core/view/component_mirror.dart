// Port of `reflectComponentType` (angular/packages/core/src/render3/
// component.ts).
import 'view.dart';

/// The metadata of a component (Angular's `ComponentMirror`). Every
/// component of ngx is standalone.
class ComponentMirror<C> {
  const ComponentMirror._(this._def);
  final ComponentDef<C> _def;

  String get selector => _def.selector;
  Type get type => _def.type;
  bool get isStandalone => true;

  /// The inputs: property and template names, and the `transform:` function
  /// of the `@Input` annotation (signal inputs apply their own).
  List<({String propName, String templateName, Object? Function(Object? value)? transform})> get inputs => [
        for (final e in _def.inputs.entries)
          (propName: e.value, templateName: e.key, transform: _def.inputTransforms[e.key]),
      ];

  /// The outputs: property and template names.
  List<({String propName, String templateName})> get outputs =>
      [for (final e in _def.outputs.entries) (propName: e.value, templateName: e.key)];

  /// The selectors of the `<ng-content>` of the component (`*` by default).
  List<String> get ngContentSelectors => List.unmodifiable(_def.ngContentSelectors);
}

/// Gives access to the metadata of [component].
ComponentMirror<C> reflectComponentType<C>(ComponentDef<C> component) => ComponentMirror<C>._(component);
