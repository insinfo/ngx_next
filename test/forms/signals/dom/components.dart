// Components of the cases of angular/packages/forms/signals/test/web/
// {form_field,focus}.spec.ts that need a real DOM.
import 'package:ngx_next/core.dart';
import 'package:ngx_next/forms.dart';

@Component(
  selector: 'dom-hidden-select',
  imports: [FormField],
  template: '''
@if (!f().hidden()) {
  <select [formField]="f">
    @for (opt of options; track opt) {
      <option [value]="opt">{{ opt }}</option>
    }
  </select>
}
@if (!f().hidden()) {
  <select [formField]="f">
    @for (opt of options; track opt) {
      <option>{{ opt }}</option>
    }
  </select>
}
''',
)
class HiddenSelect {
  final f = form(signal(''), (p) => hidden(p, when: (ctx) => ctx.value() == ''));
  final options = ['one', 'two', 'three'];
}

@Component(
  selector: 'dom-options-select',
  imports: [FormField],
  template: '''
<select [formField]="f">
  @for (opt of options(); track opt) {
    <option>{{ opt }}</option>
  }
</select>
''',
)
class OptionsSelect {
  final f = form(signal('four'));
  final options = signal(['one', 'two', 'three']);
}

@Component(
  selector: 'dom-label-select',
  imports: [FormField],
  template: '<select [formField]="f"><option><span>{{ label() }}</span></option></select>',
)
class LabelSelect {
  final f = form(signal('two'));
  final label = signal('pending');
}

@Component(
  selector: 'dom-value-select',
  imports: [FormField],
  template: '<select [formField]="f"><option [value]="value()">{{ label() }}</option></select>',
)
class ValueSelect {
  final f = form(signal('two'));
  final value = signal('two');
  final label = signal('Two');
}

@Component(
  selector: 'dom-date-input',
  imports: [FormField],
  template: '<input type="date" [formField]="f" />',
)
class DateInput {
  final f = form(signal('2024-01-01'));
}

@Component(
  selector: 'dom-shadow-input',
  imports: [FormField],
  encapsulation: ViewEncapsulation.shadowDom,
  template: '<input type="date" [formField]="f" />',
)
class ShadowInput {
  final f = form(signal('2024-01-01'));
}

@Component(
  selector: 'dom-focus-order',
  imports: [FormField],
  template: '''
@if (showFirst()) {
  <input [formField]="f" id="input1" />
}
<input [formField]="f" id="input2" />
''',
)
class FocusOrder {
  final f = form(signal(''));
  final showFirst = signal(false);
}

@Component(
  selector: 'dom-error-order',
  imports: [FormField],
  template: '''
@if (showFirst()) {
  <input [formField]="f['b']" />
}
<input [formField]="f['a']" />
<input [formField]="f['b']" />
''',
)
class ErrorOrder {
  final showFirst = signal(false);
  final f = form(signal<Map<String, Object?>>({'a': '', 'b': '', 'c': ''}), (p) {
    for (final name in ['c', 'b', 'a']) {
      required(p[name], message: name);
    }
  });
}

@Component(
  selector: 'dom-rendered-hidden',
  imports: [FormField],
  template: '<input [formField]="f" />',
)
class RenderedHidden {
  final f = form(signal(''), (p) => hidden(p, when: (_) => true));
}

@Component(
  selector: 'dom-null-text',
  imports: [FormField],
  template: '<input [formField]="f" name="nick" />',
)
class NullText {
  final f = form(signal<String?>(null));
}
