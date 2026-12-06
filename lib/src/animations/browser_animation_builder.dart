// Port of the `BrowserAnimationBuilder` part of
// angular/packages/animations/src/animation_builder.ts: the default
// `AnimationBuilder`, which issues timeline commands (`@@id:command`) to the
// animation renderer.
import '../common/errors.dart' show RuntimeError;
import '../core/animation/interfaces.dart' show ANIMATION_MODULE_TYPE;
import '../core/application_ref.dart' show DOCUMENT;
import '../core/di/injector.dart';
import '../core/metadata.dart' show ViewEncapsulation;
import '../core/render/renderer.dart';
import 'animation_builder.dart';
import 'animation_metadata.dart';
import 'browser/render/animation_dom.dart';
import 'browser/render/animation_renderer_type.dart';
import 'players/animation_player.dart';

/// Angular's `RuntimeErrorCode.BROWSER_ANIMATION_BUILDER_INJECTED_WITHOUT_ANIMATIONS`.
const int browserAnimationBuilderInjectedWithoutAnimationsErrorCode = 3600;

bool _registered = false;

/// Makes [AnimationBuilder] injectable from any application (Angular's
/// `@Injectable({providedIn: 'root', useFactory: () =>
/// inject(BrowserAnimationBuilder)})`). Injecting it without animation
/// providers throws NG03600.
void ensureAnimationBuilderInjectable() {
  if (_registered) return;
  _registered = true;
  registerInjectable(InjectableDef<BrowserAnimationBuilder>(
      token: BrowserAnimationBuilder,
      factory: () => BrowserAnimationBuilder(inject<Renderer>(Renderer), inject<Object>(DOCUMENT))));
  registerInjectable(InjectableDef<AnimationBuilder>(
      token: AnimationBuilder, factory: () => inject<BrowserAnimationBuilder>(BrowserAnimationBuilder)));
}

/// The renderer type of the builder's renderer: no styles, an empty list
/// of triggers (so the factory returns an animation renderer).
class _BuilderRendererType implements RendererType {
  const _BuilderRendererType();
  @override
  String get id => '0';
  @override
  ViewEncapsulation get encapsulation => ViewEncapsulation.none;
  @override
  List<String> get styles => const [];
  @override
  List<String>? getExternalStyles([String? encapsulationId]) => null;
  @override
  List<Object> get animations => const [];
}

/// The [AnimationBuilder] of applications with animations.
class BrowserAnimationBuilder extends AnimationBuilder {
  BrowserAnimationBuilder(Renderer rootRenderer, Object doc)
      : _renderer = rootRenderer.createRenderer(AnimationDom.platform.bodyOf(doc) ?? doc, const _BuilderRendererType()) {
    final animationModuleType = inject<String?>(ANIMATION_MODULE_TYPE, optional: true);
    // Only the animation renderers support the builder.
    final Object renderer = _renderer;
    if (animationModuleType == null && renderer is! TypedAnimationRenderer) {
      throw RuntimeError(
          browserAnimationBuilderInjectedWithoutAnimationsErrorCode,
          'Angular detected that the `AnimationBuilder` was injected, but animation support was not enabled. '
          'Please make sure that you enable animations in your application by calling `provideAnimations()` or '
          '`provideAnimationsAsync()` function.');
    }
  }

  int _nextAnimationId = 0;
  final Renderer _renderer;

  @override
  AnimationFactory build(Object animation) {
    final id = _nextAnimationId;
    _nextAnimationId++;
    final Object entry;
    if (animation is List) {
      entry = sequence([for (final step in animation) step as AnimationMetadata]);
    } else {
      entry = animation;
    }
    _issueAnimationCommand(_renderer, null, id, 'register', [entry]);
    return _BrowserAnimationFactory(id, _renderer);
  }
}

class _BrowserAnimationFactory extends AnimationFactory {
  const _BrowserAnimationFactory(this._id, this._renderer);
  final int _id;
  final Renderer _renderer;

  @override
  AnimationPlayer create(Object element, [AnimationOptions? options]) =>
      RendererAnimationPlayer(_id, element, options ?? const AnimationOptions(), _renderer);
}

/// A player driven through the renderer's timeline commands (Angular's
/// `RendererAnimationPlayer`).
class RendererAnimationPlayer extends AnimationPlayer {
  RendererAnimationPlayer(this.id, this.element, AnimationOptions options, this._renderer) {
    _command('create', [options]);
  }

  final int id;

  @override
  final Object element;

  final Renderer _renderer;

  @override
  AnimationPlayer? parentPlayer;

  bool _started = false;

  void Function() _listen(String eventName, void Function() callback) =>
      _renderer.listenAnimation(element, '@@$id:$eventName', (_) => callback());

  void _command(String command, [List<Object?> args = const []]) =>
      _issueAnimationCommand(_renderer, element, id, command, args);

  @override
  void onDone(void Function() fn) => _listen('done', fn);

  @override
  void onStart(void Function() fn) => _listen('start', fn);

  @override
  void onDestroy(void Function() fn) => _listen('destroy', fn);

  @override
  void init() => _command('init');

  @override
  bool hasStarted() => _started;

  @override
  void play() {
    _command('play');
    _started = true;
  }

  @override
  void pause() => _command('pause');

  @override
  void restart() => _command('restart');

  @override
  void finish() => _command('finish');

  @override
  void destroy() => _command('destroy');

  @override
  void reset() {
    _command('reset');
    _started = false;
  }

  @override
  void setPosition(num position) => _command('setPosition', [position]);

  @override
  num getPosition() {
    // Angular reads `engine.players[this.id]`.
    final Object renderer = _renderer;
    final players = renderer is TypedAnimationRenderer ? renderer.enginePlayers : null;
    if (players == null || id >= players.length) return 0;
    return players[id].getPosition();
  }

  @override
  num totalTime = 0;
}

void _issueAnimationCommand(Renderer renderer, Object? element, int id, String command, List<Object?> args) {
  // `register` has no element: Angular passes `null` to `setProperty`.
  renderer.setProperty(element ?? _noElement, '@@$id:$command', args);
}

/// Stands for the missing element of `register` commands, which the engine
/// ignores (ngx renderers take non-null elements).
const Object _noElement = _NoElement();

class _NoElement {
  const _NoElement();
}
