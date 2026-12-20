// Port of ngx_forms 9.0.0-dev.2 (ngforms 5.0.0-dev.3)
// `test/ng_control_repeated_test.dart`.
// Copyright (c) 2014-2020 Dart Project Authors. MIT license: see
// lib/src/compat/forms/LICENSE.
//
// Adapted to ngx_next as integration_test.dart (TestBed over the server DOM,
// `imports:` instead of `directives:`, element handles instead of
// `dart:html` elements).
import 'dart:async';

import 'package:ngx_next/common.dart';
import 'package:ngx_next/compat/ngx_forms/ngx_forms.dart';
import 'package:ngx_next/core.dart';
import 'package:ngx_next/testing.dart';
import 'package:test/test.dart';

import 'ng_control_repeated_test.ngx.dart';
import 'util.dart';

void main() {
  registerTestBedHooks(setUp, tearDown);

  // Regression test for https://github.com/angulardart/angular/issues/164.
  test('should update an NgForm without throwing an NPE', () async {
    final fixture = await create(AppComponentNgDef);
    expect(
      outerHtmlOf(fixture.nativeElement),
      contains(r'title="Input #0:true"'),
    );
  });
}

@Component(
  selector: 'root',
  imports: [
    formDirectives,
    NgForOf,
  ],
  changeDetection: ChangeDetectionStrategy.eager,
  template: r'''
    <form>
      <input *ngFor="let val of values; let idx = index"
             [ngModel]="val"
             ngControl="input-{{idx}}"
             title="Input #{{idx}}:{{val}}">
    </form>
  ''',
)
class AppComponent {
  late Iterable<String> values;
  bool b = false;

  AppComponent() {
    _update();
    Timer.run(_update);
  }

  void _update() {
    values = List.from([b.toString()]);
    b = !b;
  }
}
