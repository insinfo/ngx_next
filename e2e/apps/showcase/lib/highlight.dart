import 'package:ngx_next/core.dart';

/// Attribute directive with host bindings and a host listener.
@Directive(
  selector: '[appHighlight]',
  host: {
    'class': 'hl',
    '[class.hl-on]': 'on()',
    '[style.border-left-color]': 'color()',
    '[attr.data-hl]': 'appHighlight()',
    '(click)': 'toggle()',
  },
)
class Highlight {
  final appHighlight = input<String>('');
  final on = signal(false);
  late final color = computed(() => on() ? '#e91e63' : '#c7d2fe');

  void toggle() => on.update((v) => !v);
}
