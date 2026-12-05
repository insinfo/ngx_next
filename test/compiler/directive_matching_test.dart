// Ported from angular/packages/compiler/test/selector/selector_spec.ts

import 'package:ngx_next/src/compiler/directive_matching.dart';
import 'package:test/test.dart';

CssSelector getSelectorFor({
  String tag = '',
  List<List<String>> attrs = const [],
  String classes = '',
}) {
  final selector = CssSelector();
  selector.setElement(tag);
  for (final nameValue in attrs) {
    selector.addAttribute(nameValue[0], nameValue[1]);
  }
  for (final cName in classes.trim().split(RegExp(r'\s+'))) {
    selector.addClassName(cName);
  }
  return selector;
}

Matcher throwsMessage(String message) => throwsA(
    predicate((Object? e) => e is StateError && e.message == message, 'StateError("$message")'));

void main() {
  group('SelectorMatcher', () {
    late SelectorMatcher<Object?> matcher;
    late void Function(CssSelector, Object?) selectableCollector;
    late List<CssSelector> s1, s2, s3, s4;
    late List<Object?> matched;

    void reset() {
      matched = [];
    }

    setUp(() {
      reset();
      selectableCollector = (selector, context) {
        matched.addAll([selector, context]);
      };
      matcher = SelectorMatcher<Object?>();
    });

    test('should select by element name case sensitive', () {
      matcher.addSelectables(s1 = CssSelector.parse('someTag'), 1);
      expect(matcher.match(getSelectorFor(tag: 'SOMEOTHERTAG'), selectableCollector), isFalse);
      expect(matched, isEmpty);
      expect(matcher.match(getSelectorFor(tag: 'SOMETAG'), selectableCollector), isFalse);
      expect(matched, isEmpty);
      expect(matcher.match(getSelectorFor(tag: 'someTag'), selectableCollector), isTrue);
      expect(matched, [s1[0], 1]);
    });

    test('should select by class name case insensitive', () {
      matcher.addSelectables(s1 = CssSelector.parse('.someClass'), 1);
      matcher.addSelectables(s2 = CssSelector.parse('.someClass.class2'), 2);
      expect(
          matcher.match(getSelectorFor(classes: 'SOMEOTHERCLASS'), selectableCollector), isFalse);
      expect(matched, isEmpty);
      expect(matcher.match(getSelectorFor(classes: 'SOMECLASS'), selectableCollector), isTrue);
      expect(matched, [s1[0], 1]);
      reset();
      expect(matcher.match(getSelectorFor(classes: 'someClass class2'), selectableCollector),
          isTrue);
      expect(matched, [s1[0], 1, s2[0], 2]);
    });

    test('should not throw for class name "constructor"', () {
      expect(matcher.match(getSelectorFor(classes: 'constructor'), selectableCollector), isFalse);
      expect(matched, isEmpty);
    });

    test('should select by attr name case sensitive independent of the value', () {
      matcher.addSelectables(s1 = CssSelector.parse('[someAttr]'), 1);
      matcher.addSelectables(s2 = CssSelector.parse('[someAttr][someAttr2]'), 2);
      expect(
          matcher.match(
              getSelectorFor(attrs: [
                ['SOMEOTHERATTR', '']
              ]),
              selectableCollector),
          isFalse);
      expect(matched, isEmpty);
      expect(
          matcher.match(
              getSelectorFor(attrs: [
                ['SOMEATTR', '']
              ]),
              selectableCollector),
          isFalse);
      expect(matched, isEmpty);
      expect(
          matcher.match(
              getSelectorFor(attrs: [
                ['SOMEATTR', 'someValue']
              ]),
              selectableCollector),
          isFalse);
      expect(matched, isEmpty);
      for (final attrs in [
        [
          ['someAttr', ''],
          ['someAttr2', '']
        ],
        [
          ['someAttr', 'someValue'],
          ['someAttr2', '']
        ],
        [
          ['someAttr2', ''],
          ['someAttr', 'someValue']
        ],
        [
          ['someAttr2', 'someValue'],
          ['someAttr', '']
        ],
      ]) {
        reset();
        expect(matcher.match(getSelectorFor(attrs: attrs), selectableCollector), isTrue);
        expect(matched, [s1[0], 1, s2[0], 2]);
      }
    });

    test('should support "." in attribute names', () {
      matcher.addSelectables(s1 = CssSelector.parse('[foo.bar]'), 1);
      expect(
          matcher.match(
              getSelectorFor(attrs: [
                ['barfoo', '']
              ]),
              selectableCollector),
          isFalse);
      expect(matched, isEmpty);
      reset();
      expect(
          matcher.match(
              getSelectorFor(attrs: [
                ['foo.bar', '']
              ]),
              selectableCollector),
          isTrue);
      expect(matched, [s1[0], 1]);
    });

    test('should support "\$" in attribute names', () {
      matcher.addSelectables(s1 = CssSelector.parse(r'[someAttr\$]'), 1);
      expect(
          matcher.match(
              getSelectorFor(attrs: [
                ['someAttr', '']
              ]),
              selectableCollector),
          isFalse);
      expect(matched, isEmpty);
      reset();
      expect(
          matcher.match(
              getSelectorFor(attrs: [
                [r'someAttr$', '']
              ]),
              selectableCollector),
          isTrue);
      expect(matched, [s1[0], 1]);
      reset();

      matcher.addSelectables(s1 = CssSelector.parse(r'[some\$attr]'), 1);
      expect(
          matcher.match(
              getSelectorFor(attrs: [
                ['someattr', '']
              ]),
              selectableCollector),
          isFalse);
      expect(matched, isEmpty);
      expect(
          matcher.match(
              getSelectorFor(attrs: [
                [r'some$attr', '']
              ]),
              selectableCollector),
          isTrue);
      expect(matched, [s1[0], 1]);
      reset();

      matcher.addSelectables(s1 = CssSelector.parse(r'[\$someAttr]'), 1);
      expect(
          matcher.match(
              getSelectorFor(attrs: [
                ['someAttr', '']
              ]),
              selectableCollector),
          isFalse);
      expect(matched, isEmpty);
      expect(
          matcher.match(
              getSelectorFor(attrs: [
                [r'$someAttr', '']
              ]),
              selectableCollector),
          isTrue);
      expect(matched, [s1[0], 1]);
      reset();

      matcher.addSelectables(s1 = CssSelector.parse(r'[some-\$Attr]'), 1);
      matcher.addSelectables(s2 = CssSelector.parse(r'[some-\$Attr][some-\$-attr]'), 2);
      expect(
          matcher.match(
              getSelectorFor(attrs: [
                [r'some\$Attr', '']
              ]),
              selectableCollector),
          isFalse);
      expect(matched, isEmpty);
      expect(
          matcher.match(
              getSelectorFor(attrs: [
                [r'some-$-attr', 'someValue'],
                [r'some-$Attr', ''],
              ]),
              selectableCollector),
          isTrue);
      expect(matched, [s1[0], 1, s2[0], 2]);
      reset();
      expect(
          matcher.match(
              getSelectorFor(attrs: [
                [r'someattr$', '']
              ]),
              selectableCollector),
          isFalse);
      expect(matched, isEmpty);
      expect(
          matcher.match(
              getSelectorFor(attrs: [
                ['some-simple-attr', '']
              ]),
              selectableCollector),
          isFalse);
      expect(matched, isEmpty);
    });

    test('should select by attr name only once if the value is from the DOM', () {
      matcher.addSelectables(s1 = CssSelector.parse('[some-decor]'), 1);
      final elementSelector = CssSelector();
      // TS: `el('<div attr></div>').getAttribute('attr')` is the empty string.
      elementSelector.addAttribute('some-decor', '');
      matcher.match(elementSelector, selectableCollector);
      expect(matched, [s1[0], 1]);
    });

    test('should select by attr name case sensitive and value case insensitive', () {
      matcher.addSelectables(s1 = CssSelector.parse('[someAttr=someValue]'), 1);
      expect(
          matcher.match(
              getSelectorFor(attrs: [
                ['SOMEATTR', 'SOMEOTHERATTR']
              ]),
              selectableCollector),
          isFalse);
      expect(matched, isEmpty);
      expect(
          matcher.match(
              getSelectorFor(attrs: [
                ['SOMEATTR', 'SOMEVALUE']
              ]),
              selectableCollector),
          isFalse);
      expect(matched, isEmpty);
      expect(
          matcher.match(
              getSelectorFor(attrs: [
                ['someAttr', 'SOMEVALUE']
              ]),
              selectableCollector),
          isTrue);
      expect(matched, [s1[0], 1]);
    });

    test('should select by element name, class name and attribute name with value', () {
      matcher.addSelectables(s1 = CssSelector.parse('someTag.someClass[someAttr=someValue]'), 1);
      expect(
          matcher.match(
              getSelectorFor(tag: 'someOtherTag', classes: 'someOtherClass', attrs: [
                ['someOtherAttr', '']
              ]),
              selectableCollector),
          isFalse);
      expect(
          matcher.match(
              getSelectorFor(tag: 'someTag', classes: 'someOtherClass', attrs: [
                ['someOtherAttr', '']
              ]),
              selectableCollector),
          isFalse);
      expect(
          matcher.match(
              getSelectorFor(tag: 'someTag', classes: 'someClass', attrs: [
                ['someOtherAttr', '']
              ]),
              selectableCollector),
          isFalse);
      expect(
          matcher.match(
              getSelectorFor(tag: 'someTag', classes: 'someClass', attrs: [
                ['someAttr', '']
              ]),
              selectableCollector),
          isFalse);
      expect(matched, isEmpty);
      expect(
          matcher.match(
              getSelectorFor(tag: 'someTag', classes: 'someClass', attrs: [
                ['someAttr', 'someValue']
              ]),
              selectableCollector),
          isTrue);
      expect(matched, [s1[0], 1]);
    });

    test('should select by many attributes and independent of the value', () {
      matcher.addSelectables(s1 = CssSelector.parse('input[type=text][control]'), 1);
      final cssSelector = CssSelector();
      cssSelector.setElement('input');
      cssSelector.addAttribute('type', 'text');
      cssSelector.addAttribute('control', 'one');
      expect(matcher.match(cssSelector, selectableCollector), isTrue);
      expect(matched, [s1[0], 1]);
    });

    test('should select independent of the order in the css selector', () {
      matcher.addSelectables(s1 = CssSelector.parse('[someAttr].someClass'), 1);
      matcher.addSelectables(s2 = CssSelector.parse('.someClass[someAttr]'), 2);
      matcher.addSelectables(s3 = CssSelector.parse('.class1.class2'), 3);
      matcher.addSelectables(s4 = CssSelector.parse('.class2.class1'), 4);
      expect(matcher.match(CssSelector.parse('[someAttr].someClass')[0], selectableCollector),
          isTrue);
      expect(matched, [s1[0], 1, s2[0], 2]);
      reset();
      expect(matcher.match(CssSelector.parse('.someClass[someAttr]')[0], selectableCollector),
          isTrue);
      expect(matched, [s1[0], 1, s2[0], 2]);
      reset();
      expect(matcher.match(CssSelector.parse('.class1.class2')[0], selectableCollector), isTrue);
      expect(matched, [s3[0], 3, s4[0], 4]);
      reset();
      expect(matcher.match(CssSelector.parse('.class2.class1')[0], selectableCollector), isTrue);
      expect(matched, [s4[0], 4, s3[0], 3]);
    });

    test('should not select with a matching :not selector', () {
      matcher.addSelectables(CssSelector.parse('p:not(.someClass)'), 1);
      matcher.addSelectables(CssSelector.parse('p:not([someAttr])'), 2);
      matcher.addSelectables(CssSelector.parse(':not(.someClass)'), 3);
      matcher.addSelectables(CssSelector.parse(':not(p)'), 4);
      matcher.addSelectables(CssSelector.parse(':not(p[someAttr])'), 5);
      expect(
          matcher.match(
              getSelectorFor(tag: 'p', classes: 'someClass', attrs: [
                ['someAttr', '']
              ]),
              selectableCollector),
          isFalse);
      expect(matched, isEmpty);
    });

    test('should select with a non matching :not selector', () {
      matcher.addSelectables(s1 = CssSelector.parse('p:not(.someClass)'), 1);
      matcher.addSelectables(s2 = CssSelector.parse('p:not(.someOtherClass[someAttr])'), 2);
      matcher.addSelectables(s3 = CssSelector.parse(':not(.someClass)'), 3);
      matcher.addSelectables(s4 = CssSelector.parse(':not(.someOtherClass[someAttr])'), 4);
      expect(
          matcher.match(
              getSelectorFor(tag: 'p', attrs: [
                ['someOtherAttr', '']
              ], classes: 'someOtherClass'),
              selectableCollector),
          isTrue);
      expect(matched, [s1[0], 1, s2[0], 2, s3[0], 3, s4[0], 4]);
    });

    test('should match * with :not selector', () {
      matcher.addSelectables(CssSelector.parse(':not([a])'), 1);
      expect(matcher.match(getSelectorFor(tag: 'div'), (_, __) {}), isTrue);
    });

    test('should match with multiple :not selectors', () {
      matcher.addSelectables(CssSelector.parse('div:not([a]):not([b])'), 1);
      expect(
          matcher.match(
              getSelectorFor(tag: 'div', attrs: [
                ['a', '']
              ]),
              selectableCollector),
          isFalse);
      expect(
          matcher.match(
              getSelectorFor(tag: 'div', attrs: [
                ['b', '']
              ]),
              selectableCollector),
          isFalse);
      expect(
          matcher.match(
              getSelectorFor(tag: 'div', attrs: [
                ['c', '']
              ]),
              selectableCollector),
          isTrue);
    });

    test('should select with one match in a list', () {
      matcher.addSelectables(s1 = CssSelector.parse('input[type=text], textbox'), 1);
      expect(matcher.match(getSelectorFor(tag: 'textbox'), selectableCollector), isTrue);
      expect(matched, [s1[1], 1]);
      reset();
      expect(
          matcher.match(
              getSelectorFor(tag: 'input', attrs: [
                ['type', 'text']
              ]),
              selectableCollector),
          isTrue);
      expect(matched, [s1[0], 1]);
    });

    test('should not select twice with two matches in a list', () {
      matcher.addSelectables(s1 = CssSelector.parse('input, .someClass'), 1);
      expect(
          matcher.match(getSelectorFor(tag: 'input', classes: 'someclass'), selectableCollector),
          isTrue);
      expect(matched.length, 2);
      expect(matched, [s1[0], 1]);
    });

    test('should accept a null callback', () {
      matcher.addSelectables(CssSelector.parse('div'), 1);
      expect(matcher.match(getSelectorFor(tag: 'div'), null), isTrue);
    });
  });

  group('CssSelector.parse', () {
    test('should detect element names', () {
      final cssSelector = CssSelector.parse('sometag')[0];
      expect(cssSelector.element, 'sometag');
      expect(cssSelector.toString(), 'sometag');
    });

    test('should detect attr names with escaped \$', () {
      var cssSelector = CssSelector.parse(r'[attrname\$]')[0];
      expect(cssSelector.attrs, [r'attrname$', '']);
      expect(cssSelector.toString(), r'[attrname\$]');
      cssSelector = CssSelector.parse(r'[\$attrname]')[0];
      expect(cssSelector.attrs, [r'$attrname', '']);
      expect(cssSelector.toString(), r'[\$attrname]');
      cssSelector = CssSelector.parse(r'[foo\$bar]')[0];
      expect(cssSelector.attrs, [r'foo$bar', '']);
      expect(cssSelector.toString(), r'[foo\$bar]');
    });

    test('should error on attr names with unescaped \$', () {
      expect(
          () => CssSelector.parse(r'[attrname$]'),
          throwsMessage(
              r'Error in attribute selector "attrname$". Unescaped "$" is not supported. Please escape with "\$".'));
      expect(
          () => CssSelector.parse(r'[$attrname]'),
          throwsMessage(
              r'Error in attribute selector "$attrname". Unescaped "$" is not supported. Please escape with "\$".'));
      expect(
          () => CssSelector.parse(r'[foo$bar]'),
          throwsMessage(
              r'Error in attribute selector "foo$bar". Unescaped "$" is not supported. Please escape with "\$".'));
      expect(
          () => CssSelector.parse(r'[foo\$bar$]'),
          throwsMessage(
              r'Error in attribute selector "foo\$bar$". Unescaped "$" is not supported. Please escape with "\$".'));
    });

    test('should detect class names', () {
      final cssSelector = CssSelector.parse('.someClass')[0];
      expect(cssSelector.classNames, ['someclass']);
      expect(cssSelector.toString(), '.someclass');
    });

    test('should detect attr names', () {
      final cssSelector = CssSelector.parse('[attrname]')[0];
      expect(cssSelector.attrs, ['attrname', '']);
      expect(cssSelector.toString(), '[attrname]');
    });

    test('should detect attr values', () {
      final cssSelector = CssSelector.parse('[attrname=attrvalue]')[0];
      expect(cssSelector.attrs, ['attrname', 'attrvalue']);
      expect(cssSelector.toString(), '[attrname=attrvalue]');
    });

    test('should detect attr values with double quotes', () {
      final cssSelector = CssSelector.parse('[attrname="attrvalue"]')[0];
      expect(cssSelector.attrs, ['attrname', 'attrvalue']);
      expect(cssSelector.toString(), '[attrname=attrvalue]');
    });

    test('should detect #some-value syntax and treat as attribute', () {
      final cssSelector = CssSelector.parse('#some-value')[0];
      expect(cssSelector.attrs, ['id', 'some-value']);
      expect(cssSelector.toString(), '[id=some-value]');
    });

    test('should detect attr values with single quotes', () {
      final cssSelector = CssSelector.parse("[attrname='attrvalue']")[0];
      expect(cssSelector.attrs, ['attrname', 'attrvalue']);
      expect(cssSelector.toString(), '[attrname=attrvalue]');
    });

    test('should detect multiple parts', () {
      final cssSelector = CssSelector.parse('sometag[attrname=attrvalue].someclass')[0];
      expect(cssSelector.element, 'sometag');
      expect(cssSelector.attrs, ['attrname', 'attrvalue']);
      expect(cssSelector.classNames, ['someclass']);
      expect(cssSelector.toString(), 'sometag.someclass[attrname=attrvalue]');
    });

    test('should detect multiple attributes', () {
      final cssSelector = CssSelector.parse('input[type=text][control]')[0];
      expect(cssSelector.element, 'input');
      expect(cssSelector.attrs, ['type', 'text', 'control', '']);
      expect(cssSelector.toString(), 'input[type=text][control]');
    });

    test('should detect :not', () {
      final cssSelector = CssSelector.parse('sometag:not([attrname=attrvalue].someclass)')[0];
      expect(cssSelector.element, 'sometag');
      expect(cssSelector.attrs, isEmpty);
      expect(cssSelector.classNames, isEmpty);
      final notSelector = cssSelector.notSelectors[0];
      expect(notSelector.element, isNull);
      expect(notSelector.attrs, ['attrname', 'attrvalue']);
      expect(notSelector.classNames, ['someclass']);
      expect(cssSelector.toString(), 'sometag:not(.someclass[attrname=attrvalue])');
    });

    test('should detect :not without truthy', () {
      final cssSelector = CssSelector.parse(':not([attrname=attrvalue].someclass)')[0];
      expect(cssSelector.element, '*');
      final notSelector = cssSelector.notSelectors[0];
      expect(notSelector.attrs, ['attrname', 'attrvalue']);
      expect(notSelector.classNames, ['someclass']);
      expect(cssSelector.toString(), '*:not(.someclass[attrname=attrvalue])');
    });

    test('should throw when nested :not', () {
      expect(() => CssSelector.parse('sometag:not(:not([attrname=attrvalue].someclass))'),
          throwsMessage('Nesting :not in a selector is not allowed'));
    });

    test('should throw when multiple selectors in :not', () {
      expect(() => CssSelector.parse('sometag:not(a,b)'),
          throwsMessage('Multiple selectors in :not are not supported'));
    });

    test('should detect lists of selectors', () {
      final cssSelectors = CssSelector.parse('.someclass,[attrname=attrvalue], sometag');
      expect(cssSelectors.length, 3);
      expect(cssSelectors[0].classNames, ['someclass']);
      expect(cssSelectors[1].attrs, ['attrname', 'attrvalue']);
      expect(cssSelectors[2].element, 'sometag');
    });

    test('should detect lists of selectors with :not', () {
      final cssSelectors =
          CssSelector.parse('input[type=text], :not(textarea), textbox:not(.special)');
      expect(cssSelectors.length, 3);
      expect(cssSelectors[0].element, 'input');
      expect(cssSelectors[0].attrs, ['type', 'text']);
      expect(cssSelectors[1].element, '*');
      expect(cssSelectors[1].notSelectors[0].element, 'textarea');
      expect(cssSelectors[2].element, 'textbox');
      expect(cssSelectors[2].notSelectors[0].classNames, ['special']);
    });
  });

  group('CssSelector helpers', () {
    test('should report element selectors', () {
      expect(CssSelector.parse('div')[0].isElementSelector(), isTrue);
      expect(CssSelector.parse('div.a')[0].isElementSelector(), isFalse);
      expect(CssSelector.parse('[a]')[0].hasElementSelector(), isFalse);
    });

    test('should expose attributes for directive matching via getAttrs', () {
      final selector = CssSelector.parse('div.a.b[x=y]')[0];
      expect(selector.getAttrs(), ['class', 'a b', 'x', 'y']);
    });

    test('should escape and unescape attribute names', () {
      expect(CssSelector().escapeAttribute(r'a$b'), r'a\$b');
      expect(CssSelector().unescapeAttribute(r'a\$b'), r'a$b');
    });
  });

  group('SelectorlessMatcher', () {
    test('should match by exact name', () {
      final m = SelectorlessMatcher<String>({
        'Foo': ['foo-meta']
      });
      expect(m.match('Foo'), ['foo-meta']);
      expect(m.match('foo'), isEmpty);
    });
  });
}
