// Components of angular/packages/core/test/acceptance/
// change_detection_transplanted_view_spec.ts.
import 'package:ngx_next/common.dart';
import 'package:ngx_next/core.dart';

/// Who was being checked when each transplanted view was refreshed.
final List<String?> viewExecutionLog = [];
String? logValue;

// ----- when declaration appears before insertion -----

@Component(
  selector: 'tv-onpush-insert',
  changeDetection: ChangeDetectionStrategy.onPush,
  imports: [NgTemplateOutlet],
  template: r'''
OnPushInsertComp({{ greeting }})
@if (true) {
  <ng-container [ngTemplateOutlet]="template()" [ngTemplateOutletContext]="{$implicit: greeting}" />
}
''',
)
class OnPushInsert implements DoCheck, AfterViewChecked {
  final template = input.required<TemplateRef<Object?>?>();
  final cdr = inject<ChangeDetectorRef>(ChangeDetectorRef);
  String greeting = 'Hello';

  @override
  void ngDoCheck() => logValue = 'Insert';
  @override
  void ngAfterViewChecked() => logValue = null;
}

abstract class DeclareBase implements DoCheck, AfterViewChecked {
  final cdr = inject<ChangeDetectorRef>(ChangeDetectorRef);
  Signal<TemplateRef<Object?>> get tmpl;
  String name = 'world';

  String logName() {
    viewExecutionLog.add(logValue);
    return name;
  }

  @override
  void ngDoCheck() => logValue = 'Declare';
  @override
  void ngAfterViewChecked() => logValue = null;
}

@Component(
  selector: 'tv-eager-declare',
  changeDetection: ChangeDetectionStrategy.eager,
  template: 'DeclareComp({{ name }}) <ng-template #tmpl let-greeting> {{ greeting }} {{ logName() }}! </ng-template>',
)
class EagerDeclare extends DeclareBase {
  @override
  final tmpl = viewChild.required<TemplateRef<Object?>>('tmpl');
}

@Component(
  selector: 'tv-onpush-declare',
  changeDetection: ChangeDetectionStrategy.onPush,
  template:
      'OnPushDeclareComp({{ name }}) <ng-template #tmpl let-greeting> {{ greeting }} {{ logName() }}! </ng-template>',
)
class OnPushDeclare extends DeclareBase {
  @override
  final tmpl = viewChild.required<TemplateRef<Object?>>('tmpl');
}

@Component(
  selector: 'tv-signal-declare',
  changeDetection: ChangeDetectionStrategy.onPush,
  template: '''
SignalDeclareComp({{ title() }})
<ng-template #tmpl let-greeting> {{ greeting }} {{ surname() }}{{ logContext() }}! </ng-template>
''',
)
class SignalDeclare implements AfterViewChecked {
  final tmpl = viewChild.required<TemplateRef<Object?>>('tmpl');
  final title = signal('world');
  final templateName = signal('templateName');
  late final surname = computed(() => templateName());

  String logContext() {
    viewExecutionLog.add(logValue);
    return '';
  }

  @override
  void ngAfterViewChecked() => logValue = null;
}

@Component(
  selector: 'tv-forward-app',
  changeDetection: ChangeDetectionStrategy.eager,
  imports: [EagerDeclare, OnPushDeclare, OnPushInsert, SignalDeclare],
  template: '''
@switch (declare) {
  @case ('eager') { <tv-eager-declare /> }
  @case ('onpush') { <tv-onpush-declare /> }
  @case ('signal') { <tv-signal-declare /> }
}
@if (showInsert) { <tv-onpush-insert [template]="template" /> }
''',
)
class ForwardApp {
  final eager = viewChild<EagerDeclare>(EagerDeclare);
  final onPush = viewChild<OnPushDeclare>(OnPushDeclare);
  final signals = viewChild<SignalDeclare>(SignalDeclare);
  final insert = viewChild<OnPushInsert>(OnPushInsert);
  String declare = '';
  bool showInsert = false;
  TemplateRef<Object?>? template;
}

// ----- backwards references -----

@Component(
  selector: 'tv-insertion',
  changeDetection: ChangeDetectionStrategy.onPush,
  imports: [NgTemplateOutlet],
  template: r'''
<div>Insertion({{ name }})</div>
<ng-container [ngTemplateOutlet]="template()" [ngTemplateOutletContext]="{$implicit: name}" />
''',
)
class Insertion {
  final template = input.required<TemplateRef<Object?>?>();
  final cdr = inject<ChangeDetectorRef>(ChangeDetectorRef);
  String name = 'initial';
}

@Component(
  selector: 'tv-declaration',
  changeDetection: ChangeDetectionStrategy.onPush,
  template: '''
<div>Declaration({{ name }})</div>
<ng-template #tmpl let-contextName>
  <div>{{ incrementChecks() }}</div>
  <div>TemplateDeclaration({{ name }})</div>
  <div>TemplateContext({{ contextName }})</div>
</ng-template>
''',
)
class Declaration {
  final tmpl = viewChild.required<TemplateRef<Object?>>('tmpl');
  final cdr = inject<ChangeDetectorRef>(ChangeDetectorRef);
  String name = 'initial';
  int refreshCount = 0;

  String incrementChecks() {
    refreshCount++;
    return '';
  }
}

@Component(
  selector: 'tv-backward-app',
  changeDetection: ChangeDetectionStrategy.eager,
  imports: [Declaration, Insertion],
  template: '''
@if (showInsertion) { <tv-insertion [template]="template" /> }
<tv-declaration />
''',
)
class BackwardApp {
  final declaration = viewChild.required<Declaration>(Declaration);
  final insertion = viewChild<Insertion>(Insertion);
  bool showInsertion = false;
  TemplateRef<Object?>? template;
}

// ----- transplanted views shielded by OnPush -----

@Component(
  selector: 'tv-eager-insertion',
  changeDetection: ChangeDetectionStrategy.eager,
  imports: [NgTemplateOutlet],
  template: '<ng-container [ngTemplateOutlet]="template()" />',
)
class EagerInsertion {
  final template = input.required<TemplateRef<Object?>>();
}

@Component(
  selector: 'tv-onpush-host',
  changeDetection: ChangeDetectionStrategy.onPush,
  imports: [EagerInsertion],
  template: '<tv-eager-insertion [template]="template()" />',
)
class OnPushInsertionHost {
  final template = input.required<TemplateRef<Object?>>();
  final cdr = inject<ChangeDetectorRef>(ChangeDetectorRef);
}

@Component(
  selector: 'tv-shielded-onpush',
  changeDetection: ChangeDetectionStrategy.onPush,
  imports: [OnPushInsertionHost],
  template: '<ng-template #tmpl>{{ value }}</ng-template><tv-onpush-host [template]="tmpl" />',
)
class ShieldedOnPush {
  final host = viewChild.required<OnPushInsertionHost>(OnPushInsertionHost);
  final cdr = inject<ChangeDetectorRef>(ChangeDetectorRef);
  bool throwErrorInView = false;
  String _value = 'initial';
  set value(String v) => _value = v;
  String get value => throwErrorInView ? throw StateError('error getting value in transplanted view') : _value;
}

@Component(
  selector: 'tv-shielded-eager',
  changeDetection: ChangeDetectionStrategy.eager,
  imports: [OnPushInsertionHost],
  template: '<ng-template #tmpl>{{ value }}</ng-template><tv-onpush-host [template]="tmpl" />',
)
class ShieldedEager {
  final host = viewChild.required<OnPushInsertionHost>(OnPushInsertionHost);
  String value = 'initial';
}

@Component(
  selector: 'tv-triple',
  changeDetection: ChangeDetectionStrategy.onPush,
  imports: [NgFor],
  template: '<div *ngFor="let unused of [1, 2, 3]; template: template()"></div>',
)
class Triple {
  final template = input.required<TemplateRef<Object?>>();
}

@Component(
  selector: 'tv-triple-app',
  changeDetection: ChangeDetectionStrategy.eager,
  imports: [Triple],
  template: '<ng-template #tmpl>{{ name }}</ng-template><tv-triple [template]="tmpl" />',
)
class TripleApp {
  String name = 'Penny';
}

// ----- ViewRef and ViewContainerRef operations -----

@Component(
  selector: 'tv-root-vcr',
  changeDetection: ChangeDetectionStrategy.eager,
  template: '<ng-template #tmpl>{{ incrementChecks() }}</ng-template>',
)
class RootVcr {
  final tmpl = viewChild.required<TemplateRef<Object?>>('tmpl');
  final vcr = inject<ViewContainerRef>(ViewContainerRef);
  final cdr = inject<ChangeDetectorRef>(ChangeDetectorRef);
  int checks = 0;

  String incrementChecks() {
    checks++;
    return '';
  }
}

// ----- when detached -----

abstract class TemplateHost {
  InputSignal<TemplateRef<Object?>> get template;
  Signal<ViewContainerRef> get vc;

  EmbeddedViewRef<Object?> createTemplate() => vc().createEmbeddedView(template(), null);
}

@Component(
  selector: 'tv-onpush-vc',
  changeDetection: ChangeDetectionStrategy.onPush,
  template: '<ng-container #vc />',
)
class OnPushVc extends TemplateHost {
  @override
  final template = input.required<TemplateRef<Object?>>();
  @override
  final vc = viewChild.required<ViewContainerRef>('vc', read: ViewContainerRef);
}

@Component(
  selector: 'tv-eager-vc',
  changeDetection: ChangeDetectionStrategy.eager,
  template: '<ng-container #vc />',
)
class EagerVc extends TemplateHost {
  @override
  final template = input.required<TemplateRef<Object?>>();
  @override
  final vc = viewChild.required<ViewContainerRef>('vc', read: ViewContainerRef);
}

@Component(
  selector: 'tv-detach-app',
  changeDetection: ChangeDetectionStrategy.eager,
  imports: [EagerVc, OnPushVc],
  template: '''
<ng-template #tmpl>{{ incrementChecks() }}</ng-template>
<tv-onpush-vc [template]="tmpl" />
<tv-eager-vc [template]="tmpl" />
''',
)
class DetachApp {
  final tmpl = viewChild.required<TemplateRef<Object?>>('tmpl');
  final onPush = viewChild.required<OnPushVc>(OnPushVc);
  final eager = viewChild.required<EagerVc>(EagerVc);
  int refreshCount = 0;

  String incrementChecks() {
    refreshCount++;
    return '';
  }
}

// ----- ChangeDetectorRef -----

@Component(
  selector: 'tv-counter',
  changeDetection: ChangeDetectionStrategy.onPush,
  template: '{{ count }}',
)
class Counter {
  final cdr = inject<ChangeDetectorRef>(ChangeDetectorRef);
  int count = 0;
}
