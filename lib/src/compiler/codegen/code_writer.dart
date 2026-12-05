/// Minimal indenting writer for generated Dart code.
class CodeWriter {
  final StringBuffer _b = StringBuffer();
  int _level = 0;

  void line([String text = '']) {
    if (text.isEmpty) {
      _b.writeln();
      return;
    }
    for (var i = 0; i < _level; i++) {
      _b.write('  ');
    }
    _b.writeln(text);
  }

  void blank() => _b.writeln();

  /// Appends pre-formatted text verbatim.
  void raw(String text) => _b.write(text);

  void indent(void Function() body) {
    _level++;
    try {
      body();
    } finally {
      _level--;
    }
  }

  /// `header {` ... `}` with an indented body.
  void block(String header, void Function() body, {String close = '}'}) {
    line('$header {');
    indent(body);
    line(close);
  }

  @override
  String toString() => _b.toString();
}
