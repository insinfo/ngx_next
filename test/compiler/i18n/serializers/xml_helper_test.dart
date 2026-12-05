// Ported from angular/packages/compiler/test/i18n/serializers/xml_helper_spec.ts
//
// Copyright Google LLC All Rights Reserved.
//
// Use of this source code is governed by an MIT-style license that can be
// found in the LICENSE file at https://angular.dev/license

import 'package:ngx_next/src/compiler/i18n/serializers/xml_helper.dart' as xml;
import 'package:test/test.dart';

void main() {
  group('XML helper', () {
    test('should serialize XML declaration', () {
      expect(xml.serialize([xml.Declaration({'version': '1.0'})]), '<?xml version="1.0" ?>');
    });

    test('should serialize text node', () {
      expect(xml.serialize([xml.Text('foo bar')]), 'foo bar');
    });

    test('should escape text nodes', () {
      expect(xml.serialize([xml.Text('<>')]), '&lt;&gt;');
    });

    test('should serialize xml nodes without children', () {
      expect(xml.serialize([xml.Tag('el', {'foo': 'bar'}, [])]), '<el foo="bar"/>');
    });

    test('should serialize xml nodes with children', () {
      expect(
        xml.serialize([
          xml.Tag('parent', {}, [
            xml.Tag('child', {}, [xml.Text('content')]),
          ]),
        ]),
        '<parent><child>content</child></parent>',
      );
    });

    test('should serialize node lists', () {
      expect(
        xml.serialize([xml.Tag('el', {'order': '0'}, []), xml.Tag('el', {'order': '1'}, [])]),
        '<el order="0"/><el order="1"/>',
      );
    });

    test('should escape attribute values', () {
      expect(xml.serialize([xml.Tag('el', {'foo': '<">'}, [])]), '<el foo="&lt;&quot;&gt;"/>');
    });

    // Not upstream: the single-pass `escapeXml` must match the chained TS replacements.
    test('should escape all special characters once', () {
      expect(xml.escapeXml('a&b"c\'d<e>f&amp;'), 'a&amp;b&quot;c&apos;d&lt;e&gt;f&amp;amp;');
      expect(xml.escapeXml('plain'), 'plain');
    });

    // Not upstream: a CR is a newline followed by `ws` spaces.
    test('should serialize CR', () {
      expect(xml.serialize([xml.CR(), xml.CR(3)]), '\n\n   ');
    });

    test('should serialize doctype', () {
      expect(xml.serialize([xml.Doctype('root', 'dtd')]), '<!DOCTYPE root [\ndtd\n]>');
    });
  });
}
