// Port of less.js `lib/less/tree/unicode-descriptor.js`. Apache License 2.0, see LICENSE.

import 'node.dart';

class UnicodeDescriptor extends Node {
  UnicodeDescriptor(String value) {
    this.value = value;
  }

  @override
  NodeType get type => NodeType.unicodeDescriptor;
}
