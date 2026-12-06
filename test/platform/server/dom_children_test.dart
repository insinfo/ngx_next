// The server DOM's child list: an intrusive doubly linked list with O(1)
// insertion, removal and sibling navigation.
import 'package:ngx_next/src/platform/server/dom.dart';
import 'package:test/test.dart';

void main() {
  List<String> names(SParentNode p) => [for (final c in p.children) (c as SElement).tagName];

  void expectConsistent(SParentNode p) {
    final forward = <SNode>[];
    for (var c = p.firstChild; c != null; c = c.nextSibling) {
      expect(c.parent, same(p));
      forward.add(c);
    }
    final backward = <SNode>[];
    for (var c = p.lastChild; c != null; c = c.previousSibling) {
      backward.add(c);
    }
    expect(backward.reversed, forward);
    expect(p.children, forward);
    expect(p.childCount, forward.length);
  }

  test('append, insertBefore and removeChild keep the order and links', () {
    final ul = SElement('ul');
    final a = SElement('a'), b = SElement('b'), c = SElement('c'), d = SElement('d');
    ul
      ..appendChild(a)
      ..appendChild(c)
      ..insertBefore(b, c)
      ..insertBefore(d, null);
    expect(names(ul), ['a', 'b', 'c', 'd']);
    expectConsistent(ul);
    ul.insertBefore(d, a);
    expect(names(ul), ['d', 'a', 'b', 'c']);
    ul.removeChild(a);
    expect(names(ul), ['d', 'b', 'c']);
    expect(a.parent, isNull);
    expect(a.nextSibling, isNull);
    expect(a.previousSibling, isNull);
    expectConsistent(ul);
    ul.removeChild(d);
    ul.removeChild(c);
    expect(names(ul), ['b']);
    expect(ul.firstChild, same(b));
    expect(ul.lastChild, same(b));
    expectConsistent(ul);
  });

  test('moving a node between parents detaches it first', () {
    final p1 = SElement('div'), p2 = SElement('div');
    final x = SElement('x'), y = SElement('y');
    p1
      ..appendChild(x)
      ..appendChild(y);
    p2.appendChild(x);
    expect(names(p1), ['y']);
    expect(names(p2), ['x']);
    expectConsistent(p1);
    expectConsistent(p2);
  });

  test('inserting a node before itself is a no-op', () {
    final p = SElement('div');
    final x = SElement('x'), y = SElement('y');
    p
      ..appendChild(x)
      ..appendChild(y)
      ..insertBefore(y, y);
    expect(names(p), ['x', 'y']);
    expectConsistent(p);
  });

  test('insertBefore rejects a reference that is not a child', () {
    final p = SElement('div');
    expect(() => p.insertBefore(SElement('x'), SElement('y')), throwsStateError);
  });

  test('removing a node that is not a child does nothing', () {
    final p = SElement('div'), other = SElement('div');
    final x = SElement('x');
    other.appendChild(x);
    p.removeChild(x);
    expect(x.parent, same(other));
    expectConsistent(other);
  });

  test('children is a read-only snapshot refreshed after mutations', () {
    final p = SElement('div')..appendChild(SElement('a'));
    final first = p.children;
    expect(() => first.add(SElement('b')), throwsUnsupportedError);
    expect(identical(p.children, first), isTrue, reason: 'cached while unchanged');
    p.appendChild(SElement('b'));
    expect(names(p), ['a', 'b']);
    p.clear();
    expect(p.children, isEmpty);
    expect(p.firstChild, isNull);
    expect(p.lastChild, isNull);
  });

  test('clearing and removing many children is linear', () {
    final tbody = SElement('tbody');
    final rows = [for (var i = 0; i < 100000; i++) SElement('tr')];
    final sw = Stopwatch()..start();
    for (final r in rows) {
      tbody.appendChild(r);
    }
    for (final r in rows) {
      r.remove();
    }
    expect(tbody.childCount, 0);
    for (final r in rows) {
      tbody.insertBefore(r, tbody.firstChild);
    }
    expect(tbody.firstChild, same(rows.last));
    tbody.clear();
    // Quadratic list operations would take many seconds for 100k nodes.
    expect(sw.elapsed, lessThan(const Duration(seconds: 2)));
  });

  test('descendants and serialization walk the tree in document order', () {
    final root = SElement('div');
    final a = SElement('a')..appendChild(SElement('b'));
    root
      ..appendChild(a)
      ..appendChild(SText('t'))
      ..appendChild(SElement('c'));
    expect([for (final e in root.descendants) e.tagName], ['a', 'b', 'c']);
    expect(root.outerHtml, '<div><a><b></b></a>t<c></c></div>');
  });
}
