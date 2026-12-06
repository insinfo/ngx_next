import 'package:ngx_next/common.dart';
import 'package:ngx_next/core.dart';

/// i18n messages (translated to French at build time: i18n/messages.fr.json),
/// an ICU plural, a translated attribute and locale-aware pipes.
@Component(
  selector: 'app-i18n',
  imports: [DatePipe, DecimalPipe, CurrencyPipe],
  template: '''
<h2 i18n="@@i18nTitle">Internationalization</h2>
<p id="greeting" i18n="@@greeting">Hello {{ name }}, welcome back!</p>
<p id="cart" i18n="@@cart">{count(), plural, =0 {Your cart is empty} =1 {One item in your cart} other {{{count()}} items in your cart}}</p>
<p><button id="add-cart" i18n-title="@@addTitle" title="Add an item" (click)="count.set(count() + 1)" i18n="@@add">Add</button></p>
<p id="fr-date">{{ when | date: 'fullDate' : 'UTC' }} · {{ when | date: 'short' : 'UTC' }}</p>
<p id="fr-number">{{ big | number: '1.2-2' }} · {{ price | currency: 'EUR' }}</p>
''',
)
class I18nDemo {
  final name = 'Marie';
  final count = signal(0);
  final when = DateTime.utc(2024, 3, 15, 13, 45, 30);
  final big = 1234567.891;
  final price = 1234.5;
}
