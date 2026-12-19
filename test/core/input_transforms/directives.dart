// Directives with transformed decorator inputs, in a library of their own:
// the transforms are not in scope in the library of the component using them.
import 'package:ngx_next/core.dart';

String upper(String value) => value.toUpperCase();

class Parsers {
  static int parse(Object? value) => value is int ? value : int.parse('$value');
}

@Directive(selector: '[upper]')
class UpperDir implements OnChanges {
  @Input('upper', false, upper)
  String value = '';

  @Input(null, false, booleanAttribute)
  bool disabled = false;

  final List<String> changes = [];
  int _size = 0;
  int get size => _size;

  @Input(null, false, Parsers.parse)
  set size(int value) => _size = value;

  @override
  void ngOnChanges(Map<String, SimpleChange> changes) {
    changes.forEach((k, c) => this.changes.add('$k: ${c.previousValue} -> ${c.currentValue}'));
  }
}

@Directive()
class HostUpper {
  @Input(null, false, upper)
  String name = '';
}
