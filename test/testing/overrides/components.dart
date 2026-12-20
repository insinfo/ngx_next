// Components of the TestBed override specs.
import 'package:ngx_next/core.dart';
import 'package:ngx_next/router.dart';

@Injectable(providedIn: null)
class Greeter {
  String greet(String name) => 'hello $name';
}

class FakeGreeter implements Greeter {
  @override
  String greet(String name) => 'fake $name';
}

@Pipe('shout')
class ShoutPipe {
  String transform(String value) => '$value!';
}

@Pipe('shout')
class QuietPipe extends ShoutPipe {
  @override
  String transform(String value) => '($value)';
}

@Pipe('shout', pure: false)
class ImpureShoutPipe extends ShoutPipe {
  @override
  String transform(String value) => value;
}

@Directive(selector: '[mark]', host: {'[class.marked]': 'on'})
class MarkDir {
  @Input()
  bool on = true;

  String get label => 'real';
}

@Directive(selector: '[mark]', host: {'[class.stub]': 'on'})
class MarkDirStub extends MarkDir {
  @override
  String get label => 'stub';
}

@Directive(selector: '[mark]', providers: [ClassProvider(Greeter, FakeGreeter.new)])
class MarkDirWithProviders extends MarkDir {}

/// Injects its parent component by its type.
@Component(selector: 'card-item', changeDetection: ChangeDetectionStrategy.eager, template: '{{ card.name }}/{{ card.kind }}')
class CardItem {
  final UserCard card = inject<UserCard>(UserCard);
}

@Component(
  selector: 'user-card',
  template: '{{ greeter.greet(name) }}[<ng-content select="b"/>|<ng-content/>]<card-item/>',
  imports: [CardItem],
  changeDetection: ChangeDetectionStrategy.eager,
  providers: [Greeter],
)
class UserCard {
  final Greeter greeter = inject<Greeter>(Greeter);

  @Input()
  String name = '';

  final OutputEmitterRef<String> picked = output<String>();

  String get kind => 'card';
}

/// Other template, imports and providers.
@Component(
  selector: 'user-card',
  template: 'stub {{ greeter.greet(name) }}(<ng-content/>)<card-item/>',
  imports: [CardItem],
  changeDetection: ChangeDetectionStrategy.eager,
  providers: [ClassProvider(Greeter, FakeGreeter.new)],
)
class UserCardStub extends UserCard {
  @override
  String get kind => 'stub';
}

@Component(
  selector: 'users-page',
  template: '<user-card mark [name]="name" (picked)="last = \$event"><b>B</b>text</user-card>'
      '{{ name | shout }}',
  changeDetection: ChangeDetectionStrategy.eager,
  imports: [UserCard, MarkDir, ShoutPipe],
)
class UsersPage {
  String name = 'Ann';
  String last = '';
  final Signal<UserCard> card = viewChild.required<UserCard>(UserCard);
  final Signal<MarkDir> mark = viewChild.required<MarkDir>(MarkDir);
}

@Component(template: '<router-outlet/>', changeDetection: ChangeDetectionStrategy.eager, imports: [RouterOutlet])
class Shell {}
