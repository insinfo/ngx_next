// Port of angular/packages/platform-browser/test/dom/shared_styles_host_spec.ts
// over the server DOM (SharedStylesHost is platform-neutral).
import 'package:ngx_next/src/core/render/shared_styles_host.dart';
import 'package:ngx_next/src/platform/server/dom.dart';
import 'package:ngx_next/src/platform/server/server_renderer.dart';
import 'package:test/test.dart';

String innerHtml(SParentNode node) {
  final b = StringBuffer();
  node.writeChildren(b);
  return b.toString();
}

void main() {
  late SDocument doc;
  late StyleDom dom;
  late SharedStylesHost ssh;
  late SElement someHost;

  setUp(() {
    doc = SDocument();
    doc.head; // creates <html><head>
    dom = ServerRenderer(doc).styleDom;
    ssh = SharedStylesHost(dom, 'app-id');
    someHost = SElement('div');
  });

  group('inline', () {
    test('should add existing styles to new hosts', () {
      ssh.addStyles(['a {};']);
      ssh.addHost(someHost);
      expect(innerHtml(someHost), '<style>a {};</style>');
    });

    test('should add new styles to hosts', () {
      ssh.addHost(someHost);
      ssh.addStyles(['a {};']);
      expect(innerHtml(someHost), '<style>a {};</style>');
    });

    test('should add styles only once to hosts', () {
      ssh.addStyles(['a {};']);
      ssh.addHost(someHost);
      ssh.addStyles(['a {};']);
      expect(innerHtml(someHost), '<style>a {};</style>');
    });

    test('should remove style nodes on destroy', () {
      ssh.addStyles(['a {};']);
      ssh.addHost(someHost);
      expect(innerHtml(someHost), '<style>a {};</style>');
      ssh.ngOnDestroy();
      expect(innerHtml(someHost), '');
    });

    test("should add 'nonce' attribute when a nonce value is provided", () {
      ssh = SharedStylesHost(dom, 'app-id', nonce: '{% nonce %}');
      ssh.addStyles(['a {};']);
      ssh.addHost(someHost);
      expect(innerHtml(someHost), '<style nonce="{% nonce %}">a {};</style>');
    });

    test('debugClear removes the styles, which the next usage adds again', () {
      ssh
        ..addHost(someHost)
        ..addStyles(['a {};', 'b {};']);
      SharedStylesHost.debugClear();
      expect(innerHtml(someHost), '');
      final other = SElement('div');
      ssh
        ..addHost(other)
        ..addStyles(['a {};']);
      expect(innerHtml(someHost), '<style>a {};</style>');
      expect(innerHtml(other), '<style>a {};</style>');
      // The usages from before still count.
      ssh.removeStyles(['a {};']);
      expect(innerHtml(someHost), '<style>a {};</style>');
      ssh.removeStyles(['a {};']);
      expect(innerHtml(someHost), '');
    });

    test('should reuse SSR generated element', () {
      doc.head.appendChild(SElement('style')
        ..setAttribute('ng-app-id', 'app-id')
        ..appendChild(SText('a {};')));
      ssh = SharedStylesHost(dom, 'app-id');
      ssh.addStyles(['a {};']);
      expect(innerHtml(doc.head), contains('<style ng-style-reused="">a {};</style>'));
      expect(innerHtml(doc.head), isNot(contains('ng-app-id')));
    });

    test('should not duplicate styles when the same host is added multiple times', () {
      ssh.addStyles(['a {};']);
      ssh.addHost(doc.head);
      ssh.addHost(doc.head);
      expect(doc.head.querySelectorAll('style'), hasLength(1));
    });

    test('should not duplicate styles from prerendering', () {
      doc.head.appendChild(SElement('style')
        ..appendChild(SText('a {};'))
        ..setAttribute('ng-app-id', 'app-id'));
      ssh = SharedStylesHost(dom, 'app-id');
      ssh.addHost(doc.head);
      expect(doc.head.querySelectorAll('style'), hasLength(1));
    });

    test('should not duplicate styles from prerendering during subsequent renders', () {
      const styleContent = 'a {};';
      doc.head.appendChild(SElement('style')
        ..appendChild(SText(styleContent))
        ..setAttribute('ng-app-id', 'app-id'));
      ssh = SharedStylesHost(dom, 'app-id');
      ssh.addHost(doc.head);
      expect(doc.head.querySelectorAll('style'), hasLength(1));
      ssh.addStyles([styleContent]);
      expect(doc.head.querySelectorAll('style'), hasLength(1));
    });

    test('ignores the styles rendered on the server for another application', () {
      doc.head.appendChild(SElement('style')
        ..setAttribute('ng-app-id', 'other')
        ..appendChild(SText('a {};')));
      ssh = SharedStylesHost(dom, 'app-id');
      ssh.addHost(doc.head);
      ssh.addStyles(['a {};']);
      expect(doc.head.querySelectorAll('style'), hasLength(2));
    });

    test('marks the elements with the application id on the server', () {
      ssh = SharedStylesHost(dom, 'app-id', nonce: 'n', serverMode: true);
      ssh.addHost(someHost);
      ssh.addStyles(['a {};'], ['c.css']);
      expect(innerHtml(someHost),
          '<style nonce="n" ng-app-id="app-id">a {};</style><link rel="stylesheet" href="c.css" nonce="n" ng-app-id="app-id">');
    });
  });

  group('external', () {
    test('should add existing styles to new hosts', () {
      ssh.addStyles([], ['component-1.css']);
      ssh.addHost(someHost);
      expect(innerHtml(someHost), '<link rel="stylesheet" href="component-1.css">');
    });

    test('should add new styles to hosts', () {
      ssh.addHost(someHost);
      ssh.addStyles([], ['component-1.css']);
      expect(innerHtml(someHost), '<link rel="stylesheet" href="component-1.css">');
    });

    test('should add styles only once to hosts', () {
      ssh.addStyles([], ['component-1.css']);
      ssh.addHost(someHost);
      ssh.addStyles([], ['component-1.css']);
      expect(innerHtml(someHost), '<link rel="stylesheet" href="component-1.css">');
    });

    test('should remove style nodes on destroy', () {
      ssh.addStyles([], ['component-1.css']);
      ssh.addHost(someHost);
      expect(innerHtml(someHost), '<link rel="stylesheet" href="component-1.css">');
      ssh.ngOnDestroy();
      expect(innerHtml(someHost), '');
    });

    test("should add 'nonce' attribute when a nonce value is provided", () {
      ssh = SharedStylesHost(dom, 'app-id', nonce: '{% nonce %}');
      ssh.addStyles([], ['component-1.css']);
      ssh.addHost(someHost);
      expect(innerHtml(someHost), '<link rel="stylesheet" href="component-1.css" nonce="{% nonce %}">');
    });

    test('should keep search parameters of urls', () {
      ssh.addHost(someHost);
      ssh.addStyles([], ['component-1.css?ngcomp=ng-app-c123456789']);
      expect(innerHtml(someHost), '<link rel="stylesheet" href="component-1.css?ngcomp=ng-app-c123456789">');
    });

    test('should reuse SSR generated element', () {
      doc.head.appendChild(SElement('link')
        ..setAttribute('rel', 'stylesheet')
        ..setAttribute('href', 'component-1.css')
        ..setAttribute('ng-app-id', 'app-id'));
      ssh = SharedStylesHost(dom, 'app-id');
      ssh.addStyles([], ['component-1.css']);
      expect(innerHtml(doc.head), contains('<link rel="stylesheet" href="component-1.css" ng-style-reused="">'));
      expect(innerHtml(doc.head), isNot(contains('ng-app-id')));
    });

    test('should not duplicate styles when the same host is added multiple times', () {
      ssh.addStyles([], ['component-1.css']);
      ssh.addHost(doc.head);
      ssh.addHost(doc.head);
      expect(doc.head.querySelectorAll('link'), hasLength(1));
    });

    test('should not duplicate styles from prerendering', () {
      doc.head.appendChild(SElement('link')
        ..setAttribute('href', 'component-1.css')
        ..setAttribute('ng-app-id', 'app-id'));
      ssh = SharedStylesHost(dom, 'app-id');
      ssh.addHost(doc.head);
      expect(doc.head.querySelectorAll('link'), hasLength(1));
    });

    test('should not duplicate styles from prerendering during subsequent renders', () {
      const href = 'component-1.css';
      doc.head.appendChild(SElement('link')
        ..setAttribute('href', href)
        ..setAttribute('ng-app-id', 'app-id'));
      ssh = SharedStylesHost(dom, 'app-id');
      ssh.addHost(doc.head);
      expect(doc.head.querySelectorAll('link'), hasLength(1));
      ssh.addStyles([], [href]);
      expect(doc.head.querySelectorAll('link'), hasLength(1));
    });
  });

  group('removeHost', () {
    test('should remove inline style nodes from the host', () {
      ssh.addStyles(['a {}']);
      ssh.addHost(someHost);
      expect(innerHtml(someHost), '<style>a {}</style>');
      ssh.removeHost(someHost);
      expect(innerHtml(someHost), '');
    });

    test('should remove external style nodes from the host', () {
      ssh.addStyles([], ['component.css']);
      ssh.addHost(someHost);
      expect(innerHtml(someHost), '<link rel="stylesheet" href="component.css">');
      ssh.removeHost(someHost);
      expect(innerHtml(someHost), '');
    });

    test('should not add new styles to the host after removal', () {
      ssh.addHost(someHost);
      ssh.removeHost(someHost);
      ssh.addStyles(['a {}']);
      expect(innerHtml(someHost), '');
    });
  });

  group('usage counting', () {
    test('removes a style when its last usage is removed', () {
      ssh.addHost(someHost);
      ssh.addStyles(['a {}'], ['c.css']);
      ssh.addStyles(['a {}'], ['c.css']);
      ssh.removeStyles(['a {}'], ['c.css']);
      expect(innerHtml(someHost), '<style>a {}</style><link rel="stylesheet" href="c.css">');
      ssh.removeStyles(['a {}'], ['c.css']);
      expect(innerHtml(someHost), '');
      // Added again from scratch.
      ssh.addStyles(['a {}']);
      expect(innerHtml(someHost), '<style>a {}</style>');
    });

    test('removes reused server styles once they are no longer used', () {
      doc.head.appendChild(SElement('style')
        ..setAttribute('ng-app-id', 'app-id')
        ..appendChild(SText('a {}')));
      ssh = SharedStylesHost(dom, 'app-id');
      ssh.addStyles(['a {}']);
      expect(doc.head.querySelectorAll('style'), hasLength(1));
      ssh.removeStyles(['a {}']);
      expect(doc.head.querySelectorAll('style'), isEmpty);
    });
  });
}
