// Components of the event manager specs.
import 'package:ngx_next/core.dart';

@Component(
  template: '''
<button (click.once)="log.add('once')" (click)="log.add('click')"></button>
<input (keydown.enter)="log.add('enter')">''',
)
class EventsCmp {
  final List<String> log = [];

  @HostListener('window:resize.once')
  void resized() => log.add('resized');
}
