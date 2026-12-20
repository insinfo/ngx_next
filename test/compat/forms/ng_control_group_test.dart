// Port of ngx_forms 9.0.0-dev.2 (ngforms 5.0.0-dev.3)
// `test/ng_control_group_test.dart`.
// Copyright (c) 2014-2020 Dart Project Authors. MIT license: see
// lib/src/compat/forms/LICENSE.
//
// Adapted to ngx_next as integration_test.dart (TestBed over the server DOM,
// `imports:` instead of `directives:`, element handles instead of
// `dart:html` elements).
import 'package:ngx_next/compat/ngx_forms/ngx_forms.dart';
import 'package:ngx_next/core.dart';
import 'package:ngx_next/testing.dart';
import 'package:test/test.dart';

import 'ng_control_group_test.ngx.dart';
import 'util.dart';

void main() {
  registerTestBedHooks(setUp, tearDown);

  group('NgControlGroup', () {
    late ComponentFixture<NgControlGroupTest> fixture;

    setUp(() async {
      fixture = await create(NgControlGroupTestNgDef);
    });

    test('should reexport control properties', () async {
      await update(fixture, (cmp) {
        var controlGroup = cmp.controlGroup!;
        expect(controlGroup.control, cmp.groupModel);
        expect(controlGroup.value, cmp.groupModel.value);
        expect(controlGroup.valid, cmp.groupModel.valid);
        expect(controlGroup.errors, cmp.groupModel.errors);
        expect(controlGroup.pristine, cmp.groupModel.pristine);
        expect(controlGroup.dirty, cmp.groupModel.dirty);
        expect(controlGroup.touched, cmp.groupModel.touched);
        expect(controlGroup.untouched, cmp.groupModel.untouched);
      });
    });

    test('should disable child controls', () async {
      final input = query(fixture, 'input');
      await update(fixture, (cmp) {
        cmp.disabled = true;
      });
      expect(input.disabled, true);
      await update(fixture, (cmp) {
        cmp.disabled = false;
      });
      expect(input.disabled, false);
    });
  });
}

@Component(
  selector: 'ng-control-group-test',
  imports: [
    formDirectives,
  ],
  changeDetection: ChangeDetectionStrategy.eager,
  template: '''
<div [ngFormModel]="formModel">
  <div [ngControlGroup]="'group'" #controlGroup="ngForm" [ngDisabled]="disabled">
    <input [ngControl]="'login'" #input />
  </div>
</div>
''',
)
class NgControlGroupTest {
  @ViewChild('controlGroup')
  NgControlGroup? controlGroup;

  bool disabled = false;

  ControlGroup formModel = FormBuilder.controlGroup({
    'group': FormBuilder.controlGroup({'login': Control(null)})
  });

  ControlGroup get groupModel => formModel.controls['group'] as ControlGroup;
}
