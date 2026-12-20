// Renders the forms fixture on the server, then with browser semantics over
// the server DOM (a renderer recording listeners so events can be
// dispatched), and prints one `PASS <scenario> <check>` / `FAIL ...` line
// per check, followed by the server HTML after `---`.
import 'package:fixture/app.ngx.dart';
import 'package:ngx_next/core.dart';
import 'package:ngx_next/forms.dart';
import 'package:ngx_next/src/core/application_ref.dart' show createApplicationRef;
import 'package:ngx_next/src/platform/server/dom.dart';
import 'package:ngx_next/src/platform/server/render.dart';
import 'package:ngx_next/src/platform/server/server_renderer.dart';

/// A server renderer recording listeners, so the test can dispatch events.
class EventRenderer extends ServerRenderer {
  EventRenderer(super.document);

  final List<(Object, String, void Function(DomEvent))> listeners = [];

  @override
  void Function() listen(Object target, String eventName, void Function(DomEvent event) callback, [ListenerOptions? options]) {
    final entry = (target, eventName, callback);
    listeners.add(entry);
    return () => listeners.remove(entry);
  }

  /// Dispatches [type] on [element] (no bubbling).
  void dispatch(SElement element, String type) {
    final event = TestEvent(type, elementHandle(element));
    for (final l in List.of(listeners)) {
      if (identical(l.$1, element) && l.$2 == type) l.$3(event);
    }
  }
}

class TestEvent implements DomEvent {
  TestEvent(this.type, this.target);
  @override
  final String type;
  @override
  final DomEventTarget? target;
  bool prevented = false;
  @override
  DomEventTarget? get currentTarget => target;
  @override
  String? get key => null;
  @override
  String? get code => null;
  @override
  bool get altKey => false;
  @override
  bool get ctrlKey => false;
  @override
  bool get metaKey => false;
  @override
  bool get shiftKey => false;
  @override
  num? get clientX => null;
  @override
  num? get clientY => null;
  @override
  int? get button => null;
  @override
  void preventDefault() => prevented = true;
  @override
  void stopPropagation() {}
  @override
  bool get defaultPrevented => prevented;
  @override
  Object get native => this;
}

var _scenario = '';
void scenario(String name) => _scenario = name;

void check(String name, Object? actual, Object? expected) {
  final ok = _equals(actual, expected);
  print(ok ? 'PASS $_scenario $name' : 'FAIL $_scenario $name: expected <$expected>, got <$actual>');
}

bool _equals(Object? a, Object? b) {
  if (a is List && b is List) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!_equals(a[i], b[i])) return false;
    }
    return true;
  }
  if (a is Map && b is Map) {
    if (a.length != b.length) return false;
    for (final k in a.keys) {
      if (!b.containsKey(k) || !_equals(a[k], b[k])) return false;
    }
    return true;
  }
  return a == b;
}

Future<void> guard(String name, Future<void> Function() body) async {
  try {
    await body();
  } catch (e, st) {
    print('FAIL $_scenario $name: threw $e\n$st'.replaceAll('\n', ' | '));
  }
}

SElement byId(SParentNode root, String id) {
  final found = find(root, (e) => e.getAttribute('id') == id);
  if (found.isEmpty) throw StateError('no #$id');
  return found.first;
}

List<SElement> find(SParentNode root, bool Function(SElement) test) {
  final out = <SElement>[];
  void walk(SParentNode n) {
    for (final c in n.children) {
      if (c is SElement) {
        if (test(c)) out.add(c);
        walk(c);
      }
    }
  }

  walk(root);
  return out;
}

String text(SElement e) => e.textContent.trim();

bool hasClass(SElement e, String name) => (e.getAttribute('class') ?? '').split(' ').contains(name);

Future<void> main() async {
  // Server rendering.
  final serverDoc = SDocument();
  serverDoc.body.appendChild(SElement('app-root'));
  final server = await bootstrapServerApplication(serverDoc);
  server.bootstrap(AppNgDef);
  await server.whenStable();
  final serverHtml = serverDoc.body.outerHtml;

  // Browser semantics over the server DOM.
  final doc = SDocument();
  doc.body.appendChild(SElement('app-root'));
  final renderer = EventRenderer(doc);
  final app = await createApplicationRef(renderer: renderer, platformId: 'browser', document: doc);
  final ref = app.bootstrap(AppNgDef);
  Future<void> settle() async {
    for (var i = 0; i < 5; i++) {
      await Future<void>.delayed(Duration.zero);
      await app.whenStable();
    }
  }

  await settle();
  final root = ref.instance;
  final body = doc.body;

  void type(String id, String value) {
    final el = byId(body, id);
    renderer.setProperty(el, 'value', value);
    renderer.dispatch(el, 'input');
  }

  // ---------------------------------------------------------------------
  scenario('td');
  await guard('template-driven', () async {
    final td = root.td!;
    final form = td.form!;
    check('model to view', byId(body, 'first').getAttribute('value'), 'Nancy');
    check('form value', form.value, {
      // A bare `ngModel` attribute binds the empty string.
      'person': {'first': 'Nancy', 'last': ''},
      'agree': false,
      'color': 'red',
      'size': 's',
      'checked': '',
      'count': 3,
      'nested': 'inner',
    });
    check('group exportAs', text(byId(body, 'group-name')), 'person');
    check('control valid', text(byId(body, 'first-valid')), 'true');

    type('first', 'N');
    await settle();
    check('view to model', td.first, 'N');
    check('minlength validator', form.control.get('person.first')!.errors?.keys.toList(), ['minlength']);
    check('invalid rendered', text(byId(body, 'first-valid')), 'false');
    check('ng-invalid class', hasClass(byId(body, 'first'), 'ng-invalid'), true);
    check('ng-dirty class', hasClass(byId(body, 'first'), 'ng-dirty'), true);

    type('first', '');
    await settle();
    check('required validator', form.control.get('person.first')!.errors?.keys.toList(), ['required']);
    check('form invalid', text(byId(body, 'form-valid')), 'false');

    renderer.dispatch(byId(body, 'first'), 'blur');
    await settle();
    check('touched on blur', hasClass(byId(body, 'first'), 'ng-touched'), true);

    td.first = 'Drew';
    app.tick();
    await settle();
    check('model change written', byId(body, 'first').getAttribute('value'), 'Drew');
    check('form valid again', text(byId(body, 'form-valid')), 'true');

    final agree = byId(body, 'agree');
    renderer.setProperty(agree, 'checked', true);
    renderer.dispatch(agree, 'change');
    await settle();
    check('checkbox', td.agree, true);

    final color = byId(body, 'color');
    final blueId = find(color, (e) => e.tagName == 'option' && e.getAttribute('value') != null)
        .firstWhere((e) => text(e) == 'Blue')
        .getAttribute('value');
    renderer.setProperty(color, 'value', blueId);
    renderer.dispatch(color, 'change');
    await settle();
    check('select', td.color, 'blue');

    final large = byId(body, 'size-l');
    renderer.setProperty(large, 'checked', true);
    renderer.dispatch(large, 'change');
    await settle();
    check('radio', td.size, 'l');
    check('radio unchecks the other', byId(body, 'size-s').hasAttribute('checked'), false);

    type('checked', 'foobar');
    await settle();
    check('merged multi NG_VALIDATORS', form.control.get('checked')!.errors?.keys.toList()?..sort(), ['noBar']);
    type('checked', 'foo');
    await settle();
    check('merged multi NG_VALIDATORS (2)', form.control.get('checked')!.errors?.keys.toList(), ['noFoo']);

    final counter = byId(body, 'counter');
    check('custom accessor written', text(counter), '3');
    renderer.dispatch(find(counter, (e) => hasClass(e, 'inc')).single, 'click');
    await settle();
    check('custom accessor to model', td.count, 4);

    type('nested', 'outer');
    await settle();
    check('ngModel in a nested component (viewProviders)', (form.value! as Map<String, Object?>)['nested'], 'outer');

    renderer.dispatch(find(body, (e) => e.tagName == 'form').first, 'submit');
    await settle();
    check('ngSubmit', td.submits, 1);
    check('submitted', form.submitted, true);
  });

  // ---------------------------------------------------------------------
  scenario('reactive');
  await guard('reactive', () async {
    final r = root.reactive!;
    check('formControlName', byId(body, 'r-name').getAttribute('value'), 'Bess');
    check('formGroupName', byId(body, 'r-city').getAttribute('value'), 'Paris');
    final tags = find(body, (e) => hasClass(e, 'r-tag'));
    check('formArrayName', [for (final t in tags) t.getAttribute('value')], ['a', 'b']);
    check('formControl', byId(body, 'r-standalone').getAttribute('value'), 'solo');
    check('custom accessor', text(byId(body, 'r-counter')), '7');

    type('r-name', 'Ann');
    type('r-city', 'Rome');
    renderer.setProperty(tags[1], 'value', 'z');
    renderer.dispatch(tags[1], 'input');
    renderer.dispatch(find(byId(body, 'r-counter'), (e) => hasClass(e, 'inc')).single, 'click');
    type('r-standalone', 'alone');
    await settle();
    check('view to model', r.form.value, {
      'name': 'Ann',
      'address': {'city': 'Rome'},
      'tags': ['a', 'z'],
      'count': 8,
    });
    check('standalone view to model', r.standalone.value, 'alone');

    r.form.get('name')!.setValue('');
    await settle();
    check('validators', text(byId(body, 'r-valid')), 'false');
    check('model to view', byId(body, 'r-name').getAttribute('value'), '');

    r.tags.push(FormControl<Object?>('c'));
    app.tick();
    await settle();
    check('array grows', [for (final t in find(body, (e) => hasClass(e, 'r-tag'))) t.getAttribute('value')],
        ['a', 'z', 'c']);

    r.standalone.reset();
    await settle();
    check('non-nullable reset', byId(body, 'r-standalone').getAttribute('value'), 'solo');

    renderer.dispatch(find(body, (e) => e.tagName == 'form')[1], 'submit');
    await settle();
    check('ngSubmit', r.submits, 1);
  });

  // ---------------------------------------------------------------------
  scenario('signal');
  await guard('signal forms', () async {
    final s = root.signals!;
    check('native model to view', byId(body, 's-name').getAttribute('value'), 'Ann');
    check('number model to view', byId(body, 's-age').getAttribute('value'), '30');
    type('s-name', 'Bob');
    type('s-age', '41');
    await settle();
    check('native view to model', s.model()['name'], 'Bob');
    check('number view to model', s.model()['age'], 41);

    type('s-name', '');
    await settle();
    check('required', s.f['name']().invalid(), true);

    final rating = s.rating!;
    check('custom control value', rating.value(), 2);
    rating.rate(5);
    await settle();
    check('custom control to model', s.model()['rating'], 5);
    s.model.set({...s.model(), 'rating': 1});
    app.tick();
    await settle();
    check('model to custom control', rating.value(), 1);
    check('custom control rendered', text(byId(body, 's-rating')), '1');

    check('state forwarded to directive inputs', s.probe!.disabled(), false);
    rating.blur();
    await settle();
    check('touch output', s.f['rating']().touched(), true);
    check('touched forwarded', s.probe!.touched(), true);
    s.disableRating.set(true);
    app.tick();
    await settle();
    check('disabled forwarded to the custom control', rating.disabled(), true);
    check('disabled forwarded to directive inputs', s.probe!.disabled(), true);

    final named = s.named();
    check('CVA bound name', named[0].name(), 'override');
    s.nameOverride.set('override-changed');
    app.tick();
    await settle();
    check('CVA bound name changes', named[0].name(), 'override-changed');
    check('CVA static name kept', named[1].name(), 'fixed');
    check('CVA value', named[0].value, '');

    check('pass-through host not bound', s.f['name']().formFieldBindings().length, 3);
    check('pass-through directive gets the input', s.pass!.formField() != null, true);
  });

  print('---');
  print(serverHtml);
}
