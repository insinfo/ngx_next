import 'package:ngx_next/core.dart';

/// Multi-slot content projection with a fallback, OnPush.
@Component(
  selector: 'app-card',
  changeDetection: ChangeDetectionStrategy.onPush,
  styleUrl: 'card.scss',
  template: '''
<header><ng-content select="[card-title]"></ng-content></header>
<div class="body"><ng-content></ng-content></div>
<footer><ng-content select="app-card-footer, [card-footer]">No footer.</ng-content></footer>
''',
)
class Card {}

@Component(selector: 'app-card-footer', template: '<small>footer: <ng-content></ng-content></small>')
class CardFooter {}
