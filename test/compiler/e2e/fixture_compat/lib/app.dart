// An AngularDart application compiled by ngx (see compat_e2e_test.dart).
import 'package:ngx_next/compat/ngdart/angular.dart';

import 'v22.dart';

const appTitle = OpaqueToken<String>('appTitle');
const greetings = MultiToken<String>('greetings');

@Injectable()
class Logger {
  final List<String> lines = [];
  void log(String line) => lines.add(line);
}

String describe(String item, {int index = 0}) => '$index:$item';

@Component(selector: 'popup-comp', template: '<div class="popup">{{ message }}</div>')
class PopupComponent {
  String message = 'popup';
}

@Directive(selector: '[popupAnchor]')
class PopupAnchor {
  PopupAnchor(this.loader, this.logger);

  final ComponentLoader loader;
  final Logger logger;

  @HostListener('click')
  void open() {
    logger.log('open');
  }
}

@Component(
  selector: 'app-root',
  template: '''
<h1>{{ title }}</h1>
<template ngFor let-item [ngForOf]="items" let-i="index">
  <span class="item">{{ describe(item, index: i, ) }}</span>
</template>
<p>{{ \$pipe.uppercase(title) }}</p>
<v22-badge [text]="title"></v22-badge>
<button popupAnchor>open</button>
<p>@if (true) { text }</p>
''',
  directives: [coreDirectives, PopupAnchor, V22Badge],
  pipes: [commonPipes],
  exports: [describe],
  providers: [ClassProvider(Logger), ValueProvider.forToken(greetings, 'hello')],
)
class AppComponent {
  AppComponent(@appTitle this.title, @greetings this.greetingList);

  final String title;
  final List<String> greetingList;
  final items = ['a', 'b'];
}
