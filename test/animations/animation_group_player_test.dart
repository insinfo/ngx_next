// Port of angular/packages/animations/test/animation_group_player_spec.ts.
import 'package:ngx_next/src/animations/players/animation_group_player.dart';
import 'package:ngx_next/src/animations/players/animation_player.dart';
import 'package:test/test.dart';

void main() {
  group('AnimationGroupPlayer', () {
    test('should getPosition of an empty group', () {
      final players = <NoopAnimationPlayer>[];
      final groupPlayer = AnimationGroupPlayer(players);
      expect(groupPlayer.getPosition(), 0);
    });

    test('should getPosition of a single player in a group', () {
      final player = NoopAnimationPlayer(5, 5);
      player.setPosition(0.2);
      final players = [player];
      final groupPlayer = AnimationGroupPlayer(players);
      expect(groupPlayer.getPosition(), 0.2);
    });

    test('should getPosition based on the longest player in the group', () {
      final longestPlayer = NoopAnimationPlayer(5, 5);
      longestPlayer.setPosition(0.2);
      final players = [
        NoopAnimationPlayer(1, 4),
        NoopAnimationPlayer(4, 1),
        NoopAnimationPlayer(7, 0),
        longestPlayer,
        NoopAnimationPlayer(1, 1),
      ];
      final groupPlayer = AnimationGroupPlayer(players);
      expect(groupPlayer.getPosition(), 0.2);
    });
  });
}
