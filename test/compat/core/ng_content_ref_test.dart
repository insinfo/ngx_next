// ngdart's `NgContentRef` (its _tests/test/core/linker/ng_content_ref_test.dart).
import 'package:ngx_next/compat/ngdart/angular.dart';
import 'package:ngx_next/testing.dart';
import 'package:test/test.dart';

import 'ng_content_ref_test.ngx.dart';

@Component(
  selector: 'card',
  template: '''
<header><ng-content select="h1" #title></ng-content></header>
<ng-content #body></ng-content>
<p *ngIf="!body.hasContent">empty{{ title.hasContent ? ', titled' : '' }}</p>
''',
  directives: [NgIf],
)
class Card {
  @ViewChild('body')
  NgContentRef? body;
  @ViewChild(NgContentRef)
  NgContentRef? first;
  @ViewChildren(NgContentRef)
  List<NgContentRef>? all;
}

/// Without a reference it is not selected, as in ngdart.
@Component(selector: 'plain', template: '<ng-content></ng-content>')
class Plain {
  @ViewChild(NgContentRef)
  NgContentRef? ref;
}

@Component(
  selector: 'forward',
  template: '<card><ng-content></ng-content></card>',
  directives: [Card],
)
class Forward {
  @ViewChild(Card)
  Card? card;
}

@Component(
  selector: 'cards',
  template: '''
<card #none></card>
<card #titled><h1>T</h1></card>
<card #text>text</card>
<card #cond><b *ngIf="show">b</b></card>
<forward #fwd><b *ngIf="show">b</b></forward>
<plain>x</plain>
''',
  directives: [Card, Forward, Plain, NgIf],
)
class Cards {
  bool show = false;
  @ViewChild('none')
  Card? none;
  @ViewChild('titled')
  Card? titled;
  @ViewChild('text')
  Card? text;
  @ViewChild('cond')
  Card? cond;
  @ViewChild(Forward)
  Forward? forward;
  @ViewChild(Plain)
  Plain? plain;
}

void main() {
  late ComponentFixture<Cards> fixture;
  late Cards comp;
  setUp(() {
    fixture = TestBed.createComponent(CardsNgDef)..detectChanges();
    comp = fixture.componentInstance;
  });

  test('tells whether there are projected nodes', () {
    expect(comp.none!.body!.hasContent, isFalse);
    expect(comp.text!.body!.hasContent, isTrue);
    expect(comp.titled!.body!.hasContent, isFalse);
    expect(comp.titled!.first!.hasContent, isTrue);
  });

  test('is a reference of the template', () {
    final cards = querySelectorAll(fixture.nativeElement, 'card');
    String message(int i) {
      final p = querySelector(cards[i], 'p');
      return p == null ? '' : textContentOf(p);
    }

    expect([for (var i = 0; i < 3; i++) message(i)], ['empty', 'empty, titled', '']);
  });

  test('a template counts once it is rendered', () {
    final body = comp.cond!.body!;
    final forwarded = comp.forward!.card!.body!;
    expect((body.hasContent, forwarded.hasContent), (false, false));
    comp.show = true;
    fixture.detectChanges();
    expect((body.hasContent, forwarded.hasContent), (true, true));
    comp.show = false;
    fixture.detectChanges();
    expect((body.hasContent, forwarded.hasContent), (false, false));
  });

  test('is the result of a view query when it has a reference', () {
    expect(comp.text!.all, hasLength(2));
    expect(comp.text!.all!.last, same(comp.text!.body));
    expect(comp.text!.first, same(comp.text!.all!.first));
    expect(comp.plain!.ref, isNull);
  });
}
