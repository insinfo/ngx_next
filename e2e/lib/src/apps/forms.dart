import '../app_spec.dart';

final forms = AppSpec(
  'forms',
  angularRef: true,
  flows: [
    Flow('initial', (c) async {
      final ui = c.ui;
      await ui.goto('/');
      await ui.expectText('#td-state', 'valid=false dirty=false touched=false plan=free');
      await ui.expectText('#rf-state', 'status=INVALID pristine=true submits=0');
      await ui.expectText('#sf-state', 'valid=false touched=false dirty=false');
      await ui.snap('initial');
    }),
    Flow('template-driven', (c) async {
      final ui = c.ui;
      await ui.goto('/');
      await ui.click('#td-name');
      await ui.blur('#td-name');
      await ui.expectText('#td-name-error', 'Name is required.');
      await ui.fill('#td-name', 'Al');
      await ui.expectText('#td-name-error', 'Name needs at least 3 characters.');
      await ui.fill('#td-email', 'not-an-email');
      await ui.expectText('#td-email-error', 'Email is not valid.');
      await ui.snap('errors');
      // Key by key into the emptied field (keydown/input/keyup per key).
      await ui.fill('#td-name', '');
      await ui.type('#td-name', 'Alice');
      await ui.fill('#td-email', 'alice@example.com');
      await ui.expectCount('#td-name-error', 0);
      await ui.expectCount('#td-email-error', 0);
      await ui.check('#td-news');
      await ui.select('#td-plan', 'pro');
      await ui.check('#td-size-m');
      await ui.expectText('#td-state', 'valid=true dirty=true touched=true plan=pro');
      await ui.click('#td-submit');
      await ui.expectText('#td-result',
          '{ "name": "Alice", "email": "alice@example.com", "newsletter": true, "plan": "pro", "size": "m" }');
      await ui.snap('submitted');
    }),
    Flow('reactive', (c) async {
      final ui = c.ui;
      await ui.goto('/');
      await ui.fill('#rf-user', 'bo');
      await ui.expectText('#rf-user-error', 'User needs at least 3 characters.');
      await ui.fill('#rf-user', 'bob');
      await ui.fill('#rf-pass', 'secret');
      await ui.fill('#rf-confirm', 'secreT');
      await ui.expectText('#rf-mismatch', 'Passwords do not match.');
      await ui.click('#rf-add-tag');
      await ui.click('#rf-add-tag');
      await ui.fill('.tag:nth-child(2) .rf-tag', 'web');
      await ui.fill('.tag:nth-child(3) .rf-tag', 'wasm');
      await ui.snap('mismatch');
      await ui.fill('#rf-confirm', 'secret');
      await ui.click('.tag:nth-child(1) .rm-tag');
      await ui.expectCount('.rf-tag', 2);
      await ui.expectText('#rf-state', 'status=VALID pristine=false submits=0');
      await ui.click('#rf-submit');
      await ui.expectText('#rf-state', 'status=VALID pristine=false submits=1');
      await ui.expectText('#rf-value',
          '{ "username": "bob", "password": "secret", "confirm": "secret", "tags": [ "web", "wasm" ] }');
      await ui.snap('submitted');
      await ui.click('#rf-reset');
      await ui.expectText('#rf-state', 'status=INVALID pristine=true submits=0');
      await ui.expectText('#rf-value', '{ "username": null, "password": null, "confirm": null, "tags": [ null, null ] }');
      await ui.snap('reset');
    }),
    Flow('signal-forms', (c) async {
      final ui = c.ui;
      await ui.goto('/');
      await ui.expectCount('.sf-name-error', 1);
      await ui.fill('#sf-name', 'Jo');
      await ui.expectText('.sf-name-error', 'name: minLength');
      await ui.fill('#sf-email', 'jo@');
      await ui.expectText('.sf-email-error', 'email: email');
      await ui.fill('#sf-age', '15');
      await ui.blur('#sf-age');
      await ui.expectText('.sf-age-error', 'age: min');
      await ui.expectText('#sf-value', '{ "name": "Jo", "email": "jo@", "age": 15 }');
      await ui.snap('errors');
      await ui.fill('#sf-name', 'Joan');
      await ui.fill('#sf-email', 'joan@example.com');
      await ui.fill('#sf-age', '30');
      await ui.expectCount('.error', 0);
      await ui.expectText('#sf-state', 'valid=true touched=true dirty=true');
      await ui.snap('valid');
    }),
  ],
);
