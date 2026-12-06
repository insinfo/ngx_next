import 'package:ngx_next/common.dart';
import 'package:ngx_next/core.dart';
import 'package:ngx_next/forms.dart';

/// Signal forms: form(), schema validators, [formField].
@Component(
  selector: 'app-signal-form',
  imports: [FormField, JsonPipe],
  template: '''
<h2>Signal forms</h2>
<label>Name <input id="sf-name" [formField]="f['name']"></label>
<label>Email <input id="sf-email" [formField]="f['email']"></label>
<label>Age <input id="sf-age" type="number" [formField]="f['age']"></label>
<div class="errors">
  @for (e of f['name']().errors(); track e.kind) { <p class="error sf-name-error">name: {{ e.kind }}</p> }
  @for (e of f['email']().errors(); track e.kind) { <p class="error sf-email-error">email: {{ e.kind }}</p> }
  @for (e of f['age']().errors(); track e.kind) { <p class="error sf-age-error">age: {{ e.kind }}</p> }
</div>
<p class="state" id="sf-state">valid={{ f().valid() }} touched={{ f().touched() }} dirty={{ f().dirty() }}</p>
<pre id="sf-value">{{ model() | json }}</pre>
''',
)
class SignalForm {
  final model = signal<Map<String, Object?>>({'name': '', 'email': '', 'age': 20});
  late final FieldTree<Map<String, Object?>> f;

  SignalForm() {
    f = form(model, (p) {
      required(p['name']);
      minLength(p.child<String>('name'), 3);
      required(p['email']);
      email(p.child<String>('email'));
      min(p.child<num?>('age'), 18);
    });
  }
}
