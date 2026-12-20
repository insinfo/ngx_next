import 'dart:convert';
import 'dart:io';

/// The text of a source file made of [bytes]. Those that are not UTF-8 are
/// replaced by U+FFFD, as by TypeScript and esbuild.
String decodeText(List<int> bytes) => utf8.decode(bytes, allowMalformed: true);

/// The text of the file at [path], or null if it is not a file that can be
/// read.
String? readTextFile(String path) {
  try {
    return decodeText(File(path).readAsBytesSync());
  } on FileSystemException {
    return null;
  }
}
