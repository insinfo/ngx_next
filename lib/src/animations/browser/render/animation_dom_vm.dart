// The default [AnimationDom] outside the browser: the server DOM.
import 'animation_dom.dart';
import 'server_animation_dom.dart';

const AnimationDom platformAnimationDom = ServerAnimationDom();
