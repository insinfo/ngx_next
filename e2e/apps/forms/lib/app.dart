import 'package:ngx_next/core.dart';

import 'reactive_form.dart';
import 'signal_form.dart';
import 'template_form.dart';

@Component(
  selector: 'app-root',
  imports: [TemplateForm, ReactiveForm, SignalForm],
  template: '''
<h1>Forms</h1>
<section id="td"><app-template-form></app-template-form></section>
<section id="rf"><app-reactive-form></app-reactive-form></section>
<section id="sf"><app-signal-form></app-signal-form></section>
''',
)
class App {}
