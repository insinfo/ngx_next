// Shared fixture sources for the language service tests.

const String widgetsDart = r"""
import 'package:ngx_next/core.dart';

/// Shouts its input.
@Pipe('shout')
class ShoutPipe {
  /// Upper-cases [value] and appends [suffix].
  String transform(String value, [String suffix = '!']) => '${value.toUpperCase()}$suffix';
}

/// A counter component.
@Component(selector: 'x-counter', template: '<button (click)="inc()">{{ label() }}: {{ count() }}</button>')
class Counter {
  /// The label of the counter.
  final label = input.required<String>();
  final count = model(0);
  final changed = output<int>();
  @Input()
  String? note;

  void inc() {}
}

@Directive(selector: '[highlight]')
class Highlight {
  final on = input(true, alias: 'highlight');
}

@Directive(selector: '[xUnless]')
class Unless {
  final TemplateRef<Object?> _tpl = inject<TemplateRef<Object?>>(TemplateRef);

  @Input()
  set xUnless(bool hide) {}
}
""";

const String otherDart = r"""
import 'package:ngx_next/core.dart';

/// A badge.
@Component(selector: 'x-badge', template: '<b>{{ text() }}</b>')
class Badge {
  final text = input('');
}

@Pipe('lower')
class LowerPipe {
  String transform(String value) => value.toLowerCase();
}
""";
