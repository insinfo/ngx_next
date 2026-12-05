// Ported from angular/packages/compiler/test/schema/dom_element_schema_registry_spec.ts

import 'package:ngx_next/src/compiler/core.dart';
import 'package:ngx_next/src/compiler/ml_parser/ast.dart';
import 'package:ngx_next/src/compiler/ml_parser/html_parser.dart';
import 'package:ngx_next/src/compiler/schema/dom_element_schema_registry.dart';
import 'package:test/test.dart';

void main() {
  group('DOMElementSchema', () {
    late DomElementSchemaRegistry registry;
    setUp(() {
      registry = DomElementSchemaRegistry();
    });

    test('should detect elements', () {
      expect(registry.hasElement('div', []), isTrue);
      expect(registry.hasElement('b', []), isTrue);
      expect(registry.hasElement('ng-container', []), isTrue);
      expect(registry.hasElement('ng-content', []), isTrue);
      expect(registry.hasElement('ng-template', []), isTrue);

      expect(registry.hasElement('my-cmp', []), isFalse);
      expect(registry.hasElement('abc', []), isFalse);
    });

    // https://github.com/angular/angular/issues/11219
    test('should detect elements missing from chrome', () {
      expect(registry.hasElement('data', []), isTrue);
      expect(registry.hasElement('menuitem', []), isTrue);
      expect(registry.hasElement('summary', []), isTrue);
      expect(registry.hasElement('time', []), isTrue);
    });

    test('should detect properties on regular elements', () {
      expect(registry.hasProperty('div', 'id', []), isTrue);
      expect(registry.hasProperty('div', 'title', []), isTrue);
      expect(registry.hasProperty('div', 'inert', []), isTrue);
      expect(registry.hasProperty('div', 'popover', []), isTrue);
      expect(registry.hasProperty('button', 'popoverTargetAction', []), isTrue);
      expect(
          registry.hasProperty('button', 'popoverTargetElement', []), isTrue);
      expect(registry.hasProperty('input', 'popoverTargetAction', []), isTrue);
      expect(registry.hasProperty('input', 'popoverTargetElement', []), isTrue);
      expect(registry.hasProperty('h1', 'align', []), isTrue);
      expect(registry.hasProperty('h2', 'align', []), isTrue);
      expect(registry.hasProperty('h3', 'align', []), isTrue);
      expect(registry.hasProperty('h4', 'align', []), isTrue);
      expect(registry.hasProperty('h5', 'align', []), isTrue);
      expect(registry.hasProperty('h6', 'align', []), isTrue);
      expect(registry.hasProperty('h7', 'align', []), isFalse);
      expect(registry.hasProperty('textarea', 'disabled', []), isTrue);
      expect(registry.hasProperty('input', 'disabled', []), isTrue);
      expect(registry.hasProperty('div', 'unknown', []), isFalse);
    });

    // https://github.com/angular/angular/issues/11219
    test('should detect properties on elements missing from Chrome', () {
      expect(registry.hasProperty('data', 'value', []), isTrue);

      expect(registry.hasProperty('menuitem', 'type', []), isTrue);
      expect(registry.hasProperty('menuitem', 'default', []), isTrue);

      expect(registry.hasProperty('time', 'dateTime', []), isTrue);
    });

    test('should detect different kinds of types', () {
      // inheritance: video => media => [HTMLElement] => [Element]
      expect(registry.hasProperty('video', 'className', []),
          isTrue); // from [Element]
      expect(registry.hasProperty('video', 'id', []), isTrue); // string
      expect(registry.hasProperty('video', 'scrollLeft', []), isTrue); // number
      expect(registry.hasProperty('video', 'height', []), isTrue); // number
      expect(registry.hasProperty('video', 'autoplay', []), isTrue); // boolean
      expect(registry.hasProperty('video', 'classList', []), isTrue); // object
      // from *; but events are not properties
      expect(registry.hasProperty('video', 'click', []), isFalse);
    });

    test('should treat custom elements as an unknown element by default', () {
      expect(registry.hasProperty('custom-like', 'unknown', []), false);
      expect(registry.hasProperty('custom-like', 'className', []), isTrue);
      expect(registry.hasProperty('custom-like', 'style', []), isTrue);
      expect(registry.hasProperty('custom-like', 'id', []), isTrue);
    });

    test(
        'should return true for custom-like elements if the CUSTOM_ELEMENTS_SCHEMA was used',
        () {
      expect(
          registry
              .hasProperty('custom-like', 'unknown', [CUSTOM_ELEMENTS_SCHEMA]),
          isTrue);

      expect(
          registry.hasElement('custom-like', [CUSTOM_ELEMENTS_SCHEMA]), isTrue);
    });

    test('should return true for all elements if the NO_ERRORS_SCHEMA was used',
        () {
      expect(registry.hasProperty('custom-like', 'unknown', [NO_ERRORS_SCHEMA]),
          isTrue);
      expect(registry.hasProperty('a', 'unknown', [NO_ERRORS_SCHEMA]), isTrue);

      expect(registry.hasElement('custom-like', [NO_ERRORS_SCHEMA]), isTrue);
      expect(registry.hasElement('unknown', [NO_ERRORS_SCHEMA]), isTrue);
    });

    test('should re-map property names that are specified in DOM facade', () {
      expect(registry.getMappedPropName('readonly'), 'readOnly');
    });

    test(
        'should not re-map property names that are not specified in DOM facade',
        () {
      expect(registry.getMappedPropName('title'), 'title');
      expect(registry.getMappedPropName('exotic-unknown'), 'exotic-unknown');
    });

    test('should return an error message when asserting event properties', () {
      var report = registry.validateProperty('onClick');
      expect(report.error, isTrue);
      expect(
        report.msg,
        'Binding to event property \'onClick\' is disallowed for security reasons, please use (Click)=...\nIf \'onClick\' is a directive input, make sure the directive is imported by the current module.',
      );

      report = registry.validateProperty('onAnything');
      expect(report.error, isTrue);
      expect(
        report.msg,
        'Binding to event property \'onAnything\' is disallowed for security reasons, please use (Anything)=...\nIf \'onAnything\' is a directive input, make sure the directive is imported by the current module.',
      );

      report = registry.validateProperty(':onClick');
      expect(report.error, isTrue);
      expect(
        report.msg,
        'Invalid property name \':onClick\'. Property names cannot start with a colon.',
      );

      report = registry.validateProperty('svg:onclick');
      expect(report.error, isTrue);
      expect(
        report.msg,
        'Binding to event property \'svg:onclick\' is disallowed for security reasons, please use (click)=...\nIf \'svg:onclick\' is a directive input, make sure the directive is imported by the current module.',
      );
    });

    test('should return an error message when asserting event attributes', () {
      var report = registry.validateAttribute('onClick');
      expect(report.error, isTrue);
      expect(
        report.msg,
        'Binding to event attribute \'onClick\' is disallowed for security reasons, please use (Click)=...',
      );

      report = registry.validateAttribute('onAnything');
      expect(report.error, isTrue);
      expect(
        report.msg,
        'Binding to event attribute \'onAnything\' is disallowed for security reasons, please use (Anything)=...',
      );

      report = registry.validateAttribute(':onclick');
      expect(report.error, isTrue);
      expect(
        report.msg,
        'Invalid attribute name \':onclick\'. Attribute names cannot start with a colon.',
      );

      report = registry.validateAttribute(':onClick');
      expect(report.error, isTrue);
      expect(
        report.msg,
        'Invalid attribute name \':onClick\'. Attribute names cannot start with a colon.',
      );

      report = registry.validateAttribute('svg:onclick');
      expect(report.error, isTrue);
      expect(
        report.msg,
        'Binding to event attribute \'svg:onclick\' is disallowed for security reasons, please use (click)=...',
      );

      report = registry.validateAttribute(':svg:onclick');
      expect(report.error, isTrue);
      expect(
        report.msg,
        'Invalid attribute name \':svg:onclick\'. Attribute names cannot start with a colon.',
      );
    });

    test(
        'should return an error message when property or attribute names start with a colon',
        () {
      var report = registry.validateProperty(':title');
      expect(report.error, isTrue);
      expect(
        report.msg,
        'Invalid property name \':title\'. Property names cannot start with a colon.',
      );

      report = registry.validateAttribute(':title');
      expect(report.error, isTrue);
      expect(
        report.msg,
        'Invalid attribute name \':title\'. Attribute names cannot start with a colon.',
      );
    });

    test(
        'should not return an error message when asserting non-event properties or attributes',
        () {
      var report = registry.validateProperty('title');
      expect(report.error, isFalse);
      expect(report.msg, isNull);

      report = registry.validateProperty('exotic-unknown');
      expect(report.error, isFalse);
      expect(report.msg, isNull);
    });

    test('should return security contexts for elements', () {
      expect(registry.securityContext('iframe', 'srcdoc', false),
          SecurityContext.HTML);
      expect(registry.securityContext('p', 'innerHTML', false),
          SecurityContext.HTML);
      expect(registry.securityContext('a', 'href', false), SecurityContext.URL);
      expect(
          registry.securityContext('a', 'style', false), SecurityContext.STYLE);
      expect(registry.securityContext('base', 'href', false),
          SecurityContext.RESOURCE_URL);
      expect(
        registry.securityContext('iframe', 'credentialless', false),
        SecurityContext.ATTRIBUTE_NO_BINDING,
      );

      // SVG animate and set attributes
      expect(
        registry.securityContext(':svg:animate', 'to', false),
        SecurityContext.ATTRIBUTE_NO_BINDING,
      );
      expect(
        registry.securityContext(':svg:animate', 'from', false),
        SecurityContext.ATTRIBUTE_NO_BINDING,
      );
      expect(
        registry.securityContext(':svg:animate', 'values', false),
        SecurityContext.ATTRIBUTE_NO_BINDING,
      );
      expect(
        registry.securityContext(':svg:set', 'to', false),
        SecurityContext.ATTRIBUTE_NO_BINDING,
      );

      // SVG animation elements are sensitive when their namespace is omitted at compile time.
      expect(registry.securityContext('set', 'to', true),
          SecurityContext.ATTRIBUTE_NO_BINDING);
      expect(
        registry.securityContext('set', 'attributeName', true),
        SecurityContext.ATTRIBUTE_NO_BINDING,
      );
      expect(
        registry.securityContext('animate', 'to', true),
        SecurityContext.ATTRIBUTE_NO_BINDING,
      );
      expect(
        registry.securityContext('animate', 'from', true),
        SecurityContext.ATTRIBUTE_NO_BINDING,
      );
      expect(
        registry.securityContext('animate', 'values', true),
        SecurityContext.ATTRIBUTE_NO_BINDING,
      );
      expect(
        registry.securityContext('animate', 'attributeName', true),
        SecurityContext.ATTRIBUTE_NO_BINDING,
      );
      expect(
        registry.securityContext('animateMotion', 'attributeName', true),
        SecurityContext.ATTRIBUTE_NO_BINDING,
      );
      expect(
        registry.securityContext('animateTransform', 'attributeName', true),
        SecurityContext.ATTRIBUTE_NO_BINDING,
      );

      // The defensive SVG lookup must not apply to elements in an explicit foreign namespace.
      expect(registry.securityContext(':math:set', 'to', true),
          SecurityContext.NONE);

      // SVG link attributes
      expect(registry.securityContext(':svg:a', 'href', false),
          SecurityContext.URL);
      expect(registry.securityContext(':svg:a', 'xlink:href', false),
          SecurityContext.URL);
      expect(registry.securityContext(':svg:a', 'href', true),
          SecurityContext.URL);
      expect(registry.securityContext(':svg:a', 'xlink:href', true),
          SecurityContext.URL);

      // MathML link attributes
      expect(registry.securityContext(':math:math', 'href', false),
          SecurityContext.URL);
      expect(registry.securityContext(':math:math', 'xlink:href', false),
          SecurityContext.URL);
      expect(registry.securityContext(':math:math', 'href', true),
          SecurityContext.URL);
      expect(registry.securityContext(':math:math', 'xlink:href', true),
          SecurityContext.URL);
      // Making sure we're have a wild card match for MathML elements with the correct security context
      expect(registry.securityContext(':math:foobar', 'href', true),
          SecurityContext.URL);
      expect(registry.securityContext(':math:foobar', 'xlink:href', true),
          SecurityContext.URL);
      expect(registry.securityContext(':math:foobar', 'href', false),
          SecurityContext.URL);
      expect(registry.securityContext(':math:foobar', 'xlink:href', false),
          SecurityContext.URL);
      // Ensure MathML wildcard does not apply outside of the MathML namespace.
      expect(registry.securityContext(':svg:foobar', 'href', false),
          SecurityContext.NONE);
      expect(registry.securityContext(':svg:foobar', 'xlink:href', false),
          SecurityContext.NONE);

      expect(
          registry.securityContext('p', 'href', false), SecurityContext.NONE);
    });

    test('should detect properties on namespaced elements', () {
      final htmlAst = HtmlParser().parse('<svg:style>', 'TestComp');
      final nodeName = (htmlAst.rootNodes[0] as Element).name;
      expect(registry.hasProperty(nodeName, 'type', []), isTrue);
    });

    test('should check security contexts case insensitive', () {
      expect(registry.securityContext('p', 'iNnErHtMl', false),
          SecurityContext.HTML);
      expect(registry.securityContext('p', 'formaction', false),
          SecurityContext.URL);
      expect(registry.securityContext('p', 'formAction', false),
          SecurityContext.URL);
    });

    test('should check security contexts for attributes', () {
      expect(registry.securityContext('p', 'innerHtml', true),
          SecurityContext.HTML);
      expect(registry.securityContext('p', 'formaction', true),
          SecurityContext.URL);
      expect(registry.securityContext('a', ':href', true), SecurityContext.URL);
      expect(
          registry.securityContext('a', '::href', true), SecurityContext.URL);
      expect(registry.securityContext('iframe', '::srcdoc', true),
          SecurityContext.HTML);
      expect(registry.securityContext(':svg:a', ':xlink:href', true),
          SecurityContext.URL);
    });

    group('Angular custom elements', () {
      test('should support <ng-container>', () {
        expect(registry.hasProperty('ng-container', 'id', []), isFalse);
      });

      test('should support <ng-content>', () {
        expect(registry.hasProperty('ng-content', 'id', []), isFalse);
        expect(registry.hasProperty('ng-content', 'select', []), isFalse);
      });

      test('should support <ng-template>', () {
        expect(registry.hasProperty('ng-template', 'id', []), isFalse);
        expect(
            registry.hasProperty('ng-template', 'id', [CUSTOM_ELEMENTS_SCHEMA]),
            isFalse);
        expect(registry.hasProperty(':svg:ng-template', 'id', []), isFalse);
        expect(
            registry.hasProperty(
                ':svg:ng-template', 'id', [CUSTOM_ELEMENTS_SCHEMA]),
            isFalse);
      });
    });

    group('Custom XML / XHTML namespaces', () {
      test('should support elements with custom namespaces', () {
        expect(registry.hasElement(':xhtml:a', []), isTrue);
        expect(registry.hasElement(':foo:div', []), isTrue);
      });

      test('should support properties on custom namespaced elements', () {
        expect(registry.hasProperty(':xhtml:a', 'href', []), isTrue);
        expect(registry.hasProperty(':foo:div', 'id', []), isTrue);
      });

      test(
          'should return correct security contexts for custom namespaced elements',
          () {
        expect(registry.securityContext(':xhtml:a', 'href', false),
            SecurityContext.URL);
        expect(registry.securityContext(':foo:div', 'innerHTML', false),
            SecurityContext.HTML);
      });
    });

    // Uncomment to see the generated schema which can then be pasted to the DomElementSchemaRegistry
    // if (!isNode) {
    //   test('generate a schema', () {
    //     var schema = '\n';
    //     extractSchema().forEach((props, name) => {
    //       schema += `'${name}|${props.join(',')}',\n`;
    //     });
    //     console.log(schema);
    //   });
    // }

    group('normalizeAnimationStyleProperty', () {
      test('should normalize the given CSS property to camelCase', () {
        expect(registry.normalizeAnimationStyleProperty('border-radius'),
            'borderRadius');
        expect(registry.normalizeAnimationStyleProperty('zIndex'), 'zIndex');
        expect(registry.normalizeAnimationStyleProperty('-webkit-animation'),
            'WebkitAnimation');
      });
    });

    group('normalizeAnimationStyleValue', () {
      test(
          'should normalize the given dimensional CSS style value to contain a PX value when numeric',
          () {
        expect(
            registry
                .normalizeAnimationStyleValue(
                    'borderRadius', 'border-radius', 10)
                .value,
            '10px');
      });

      test('should not normalize any values that are of zero', () {
        expect(
            registry
                .normalizeAnimationStyleValue('opacity', 'opacity', 0)
                .value,
            '0');
        expect(registry.normalizeAnimationStyleValue('width', 'width', 0).value,
            '0');
      });

      test(
          'should retain the given dimensional CSS style value\'s unit if it already exists',
          () {
        expect(
            registry
                .normalizeAnimationStyleValue(
                    'borderRadius', 'border-radius', '10em')
                .value,
            '10em');
      });

      test('should trim the provided CSS style value', () {
        expect(
          registry
              .normalizeAnimationStyleValue('color', 'color', '   red ')
              .value,
          'red',
        );
      });

      test('should stringify all non dimensional numeric style values', () {
        expect(
            registry.normalizeAnimationStyleValue('zIndex', 'zIndex', 10).value,
            '10');
        expect(
            registry
                .normalizeAnimationStyleValue('opacity', 'opacity', 0.5)
                .value,
            '0.5');
      });
    });

    test('should support aria property if attribute is also supported', () {
      final elementschema = SCHEMA[0];

      ATTR_TO_PROP.values
          .where((prop) => prop.startsWith('aria'))
          .forEach((prop) {
        expect(elementschema, contains(prop));
      });
    });
  });
}
