// Port of angular/packages/forms/signals/src/directive/form_root.ts.
import '../../../core/authoring.dart';
import '../../../core/metadata.dart';
import '../../../core/render/renderer.dart';
import '../../../core/signals/signals.dart';
import '../api/structure.dart';
import '../api/types.dart';
import '../field/node.dart';

/// Submits a form through its field tree:
/// `<form [formRoot]="f">` sets `novalidate` and, on submit, prevents the
/// native submission and calls [submit] when the form defines `submission`
/// options.
@Directive(
  selector: 'form[formRoot]',
  host: {
    'novalidate': '',
    '(submit)': 'onSubmit(\$event)',
  },
)
class FormRoot {
  final InputSignal<FieldTree<Object?>> fieldTree = input.required<FieldTree<Object?>>(alias: 'formRoot');

  void onSubmit(DomEvent event) {
    event.preventDefault();
    untracked(() {
      final tree = fieldTree();
      final node = tree as FieldNode;
      if (node.structure.fieldManager.submitOptions != null) submit(tree);
    });
  }
}
