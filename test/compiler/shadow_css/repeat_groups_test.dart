// Ported from angular/packages/compiler/test/shadow_css/repeat_groups_spec.ts

import 'package:ngx_next/src/compiler/shadow_css.dart';
import 'package:test/test.dart';

void main() {
  group('ShadowCss, repeatGroups()', () {
    test('should do nothing if `multiples` is 0', () {
      final groups = [
        ['a1', 'b1', 'c1'],
        ['a2', 'b2', 'c2'],
      ];
      repeatGroups(groups, 0);
      expect(groups, [
        ['a1', 'b1', 'c1'],
        ['a2', 'b2', 'c2'],
      ]);
    });

    test('should do nothing if `multiples` is 1', () {
      final groups = [
        ['a1', 'b1', 'c1'],
        ['a2', 'b2', 'c2'],
      ];
      repeatGroups(groups, 1);
      expect(groups, [
        ['a1', 'b1', 'c1'],
        ['a2', 'b2', 'c2'],
      ]);
    });

    test(
        'should add clones of the original groups if `multiples` is greater than 1',
        () {
      final group1 = ['a1', 'b1', 'c1'];
      final group2 = ['a2', 'b2', 'c2'];
      final groups = [group1, group2];
      repeatGroups(groups, 3);
      expect(groups, [group1, group2, group1, group2, group1, group2]);
      expect(groups[0], same(group1));
      expect(groups[1], same(group2));
      expect(groups[2], isNot(same(group1)));
      expect(groups[3], isNot(same(group2)));
      expect(groups[4], isNot(same(group1)));
      expect(groups[5], isNot(same(group2)));
    });
  });
}
