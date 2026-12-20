// Port of ngx_forms 9.0.0-dev.2 (ngforms 5.0.0-dev.3)
// `test/validator_directives_test.dart`.
// Copyright (c) 2014-2020 Dart Project Authors. MIT license: see
// lib/src/compat/forms/LICENSE.
//
// Adapted to ngx_next as integration_test.dart (TestBed over the server DOM,
// `imports:` instead of `directives:`).
import 'package:ngx_next/compat/ngx_forms/ngx_forms.dart';
import 'package:ngx_next/core.dart';
import 'package:ngx_next/testing.dart';
import 'package:test/test.dart';

import 'util.dart';
import 'validator_directives_test.ngx.dart';

void main() {
  registerTestBedHooks(setUp, tearDown);

  group('RequiredValidator', () {
    late ComponentFixture<DynamicRequiredComponent> fixture;

    setUp(() async {
      fixture = await create(DynamicRequiredComponentNgDef);
    });

    Future<void> updateRequired({required bool required}) async {
      await update(fixture, (cmp) => cmp.required = required);
      // We have to do this in a separate turn, so that new required value has
      // propagated.
      await update(fixture, (cmp) => cmp.dynamicControl!.control!.updateValueAndValidity());
    }

    bool dynamicControlValid() => fixture.componentInstance.dynamicControl!.valid!;

    test('can be triggered dynamically', () async {
      expect(dynamicControlValid(), true);

      await updateRequired(required: true);

      expect(dynamicControlValid(), false);

      await update(fixture, (cmp) => cmp.value = 'abc');

      expect(dynamicControlValid(), true);

      await updateRequired(required: false);

      expect(dynamicControlValid(), true);

      await update(fixture, (cmp) => cmp.value = '');

      expect(dynamicControlValid(), true);
    });

    test('can be set statically', () {
      expect(fixture.componentInstance.staticControl!.valid, false);
    });
  });

  group('PatternValidator', () {
    late ComponentFixture<DynamicPatternComponent> fixture;

    setUp(() async {
      fixture = await create(DynamicPatternComponentNgDef);
    });

    Future<void> updatePattern({required String pattern}) async {
      await update(fixture, (cmp) => cmp.pattern = pattern);
      // We have to do this in a separate turn, so that new required value has
      // propagated.
      await update(fixture, (cmp) => cmp.dynamicControl!.control!.updateValueAndValidity());
    }

    bool dynamicControlValid() => fixture.componentInstance.dynamicControl!.valid!;

    test('can be triggered dynamically', () async {
      expect(dynamicControlValid(), true);

      await updatePattern(pattern: '[A-Za-z]*');

      expect(dynamicControlValid(), true);

      await update(fixture, (cmp) => cmp.value = '123');

      expect(dynamicControlValid(), false);

      await update(fixture, (cmp) => cmp.value = 'abc');

      expect(dynamicControlValid(), true);

      await updatePattern(pattern: '[1-9]*');

      expect(dynamicControlValid(), false);

      await updatePattern(pattern: '[a-z]*');

      expect(dynamicControlValid(), true);

      await update(fixture, (cmp) => cmp.value = '123');

      expect(dynamicControlValid(), false);
    });

    test('can be set statically', () {
      expect(fixture.componentInstance.staticControl!.valid, true);
    });
  });
}

@Component(
  selector: 'dynamic-required',
  template: '''
<div ngForm>
  <input
      [(ngModel)]="value"
      ngControl="dynamic"
      #dynamicControl="ngForm"
      [required]="required" />
  <input
      [(ngModel)]="value"
      ngControl="static"
      #staticControl="ngForm"
      required />
</div>
  ''',
  changeDetection: ChangeDetectionStrategy.eager,
  imports: [formDirectives],
)
class DynamicRequiredComponent {
  String value = '';
  bool required = false;

  @ViewChild('dynamicControl')
  NgControl? dynamicControl;

  @ViewChild('staticControl')
  NgControl? staticControl;
}

@Component(selector: 'dynamic-pattern', template: '''
<form ngForm>
  <input
      [(ngModel)]="value"
      ngControl="dynamic"
      #dynamicControl="ngForm"
      [pattern]="pattern" />
  <input
      [(ngModel)]="value"
      ngControl="static"
      #staticControl="ngForm"
      pattern="[A-Za-z]" />
</form>
''', changeDetection: ChangeDetectionStrategy.eager, imports: [formDirectives])
class DynamicPatternComponent {
  String value = '';
  String pattern = '';

  @ViewChild('dynamicControl')
  NgControl? dynamicControl;

  @ViewChild('staticControl')
  NgControl? staticControl;
}
