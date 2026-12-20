import 'package:fixture/app.dart';
import 'package:fixture/app.ngx.dart';
import 'package:ngx_next/animations.dart';
import 'package:ngx_next/animations_browser.dart';
import 'package:ngx_next/animations_testing.dart';
import 'package:ngx_next/core.dart';
import 'package:ngx_next/src/core/application_ref.dart' show createApplicationRef;
import 'package:ngx_next/src/platform/server/dom.dart';
import 'package:ngx_next/src/platform/server/render.dart' show bootstrapServerApplication;
import 'package:ngx_next/src/platform/server/server_renderer.dart';

String body(SDocument doc) => doc.body.outerHtml
    .replaceAll('<!---->', '')
    .replaceAll(RegExp(r' _ng(host|content)-[\w-]+=""'), '')
    .replaceAll(RegExp(r'\s+'), ' ');

SElement? byId(SDocument doc, String id) => doc.querySelector('#$id');

String describe(SElement? e) => e == null ? 'gone' : '${e.tagName.toLowerCase()}.${e.classList.join('.')}';

Future<void> settle(ApplicationRef app) async {
  for (var i = 0; i < 3; i++) {
    await Future<void>.delayed(Duration.zero);
    await app.whenStable();
  }
}

Future<void> main() async {
  final platform = MockNativeAnimationPlatform()
    ..classAnimations['fade-in'] = const ElementAnimationTiming(duration: 100, animationName: 'fadeIn')
    ..classAnimations['fade-out'] = const ElementAnimationTiming(duration: 200, animationName: 'fadeOut')
    ..classAnimations['item-out'] = const ElementAnimationTiming(duration: 300, transitionProperty: 'opacity');
  final doc = SDocument();
  doc.body.appendChild(SElement('app-root'));
  final app = await createApplicationRef(
    renderer: ServerRenderer(doc),
    platformId: 'browser',
    document: doc,
    providers: [
      ValueProvider(NativeAnimationPlatform, platform),
      ...provideNoopAnimations(),
      ValueProvider(AnimationDriver, MockAnimationDriver()),
    ],
  );
  final ref = app.bootstrap(AppNgDef);
  await settle(app);
  final nativeRef = ref.componentView.debugComponents[0];
  final native = nativeRef.instance as NativeCmp;
  final legacy = ref.componentView.debugComponents[1].instance as LegacyCmp;

  // ----- animate.enter -----
  print('renderer ${app.renderer.runtimeType}');
  print('enter ${describe(byId(doc, 'cls'))} ${describe(byId(doc, 'bound'))}');
  print('entered ${native.log.join(',')}');
  platform.flushAnimationFrames();
  // `bound` has no animation: its classes are removed at the next frame.
  print('frame ${describe(byId(doc, 'cls'))} ${describe(byId(doc, 'bound'))}');
  platform
    ..startAnimations(byId(doc, 'cls')!)
    ..finishAnimations(byId(doc, 'cls')!);
  print('enter done ${describe(byId(doc, 'cls'))}');
  print('---');

  // ----- animate.leave with classes -----
  native.show.set(false);
  await settle(app);
  print('leaving ${describe(byId(doc, 'cls'))}');
  platform.flushAnimationFrames();
  final leaving = byId(doc, 'cls')!;
  platform.finishAnimations(leaving);
  await settle(app);
  print('left ${describe(byId(doc, 'cls'))}');
  // Classes without animation: removed at the next frame.
  native.showBound.set(false);
  await settle(app);
  print('bound leaving ${describe(byId(doc, 'bound'))}');
  platform.flushAnimationFrames();
  await settle(app);
  print('bound left ${describe(byId(doc, 'bound'))}');
  print('---');

  // ----- (animate.leave) functions -----
  native.showFn.set(false);
  await settle(app);
  print('fn ${native.log.join(',')} ${describe(byId(doc, 'fn'))}');
  native.pendingLeaves.single.animationComplete();
  await settle(app);
  print('fn done ${describe(byId(doc, 'fn'))}');
  // Host bindings.
  native.showHost.set(false);
  await settle(app);
  print('host ${HostAnim.log.join(',')} ${doc.querySelector('host-anim') != null}');
  HostAnim.pending.single.animationComplete();
  await settle(app);
  print('host done ${doc.querySelector('host-anim') != null}');
  print('---');

  // ----- @for leave, fallback timer -----
  native.items.set(['a', 'c']);
  await settle(app);
  print('for ${body(doc).contains('item-out')} ${doc.querySelectorAll('li').length}');
  platform.flushAnimationFrames();
  platform.elapse(400);
  await settle(app);
  print('for done ${doc.querySelectorAll('li').length} ${body(doc).contains('item-out')}');
  print('---');

  // ----- legacy triggers -----
  String players() => MockAnimationDriver.log
      .whereType<MockAnimationPlayer>()
      .map((p) => '${(p.element as SElement).tagName.toLowerCase()}:${p.duration}')
      .join(',');
  print('panel ${byId(doc, 'panel')!.getAttribute('style')} players=${players()}');
  MockAnimationDriver.log.clear();
  legacy.isOpen.set(false);
  legacy.hostState.set('b');
  await settle(app);
  print('players ${players()} log ${legacy.log.join(',')}');
  for (final p in List<AnimationPlayer>.of(MockAnimationDriver.log)) {
    p.finish();
  }
  await settle(app);
  print('panel ${byId(doc, 'panel')!.getAttribute('style')} log ${legacy.log.join(',')}');
  MockAnimationDriver.log.clear();
  legacy.log.clear();
  legacy.show.set(false);
  await settle(app);
  print('fade ${describe(byId(doc, 'fade'))} players ${players()}');
  for (final p in List<AnimationPlayer>.of(MockAnimationDriver.log)) {
    p.finish();
  }
  await settle(app);
  print('fade done ${describe(byId(doc, 'fade'))} log ${legacy.log.join(',')}');
  print('---');

  app.destroy();
  print('destroyed');
  print('---');

  // ----- server: animations never run -----
  final serverDoc = SDocument();
  serverDoc.body.appendChild(SElement('app-root'));
  final server = await bootstrapServerApplication(serverDoc, providers: [provideAnimations()]);
  server.bootstrap(AppNgDef);
  await settle(server);
  print('server ${server.injector.get<AnimationDriver>(AnimationDriver).runtimeType} '
      '${server.injector.get<String>(ANIMATION_MODULE_TYPE)}');
  print(body(serverDoc));
  server.destroy();
  print('---');

  // ----- ANIMATIONS_DISABLED -----
  final disabledDoc = SDocument();
  disabledDoc.body.appendChild(SElement('app-root'));
  final disabledPlatform = MockNativeAnimationPlatform()
    ..classAnimations['fade-out'] = const ElementAnimationTiming(duration: 200, animationName: 'fadeOut');
  final disabled = await createApplicationRef(
    renderer: ServerRenderer(disabledDoc),
    platformId: 'browser',
    document: disabledDoc,
    providers: [
      ValueProvider(NativeAnimationPlatform, disabledPlatform),
      const ValueProvider(ANIMATIONS_DISABLED, true),
      ...provideNoopAnimations(),
    ],
  );
  final disabledRef = disabled.bootstrap(AppNgDef);
  await settle(disabled);
  final disabledNative = disabledRef.componentView.debugComponents[0].instance as NativeCmp;
  print('disabled enter ${describe(byId(disabledDoc, 'cls'))} ${disabledPlatform.hasPendingFrames}');
  disabledNative.show.set(false);
  disabledNative.showFn.set(false);
  await settle(disabled);
  print('disabled leave ${describe(byId(disabledDoc, 'cls'))} ${describe(byId(disabledDoc, 'fn'))} '
      '${disabledNative.log.join(',')}');
  disabled.destroy();
  print('---');

  // ----- provideAnimationsAsync -----
  final asyncDoc = SDocument();
  asyncDoc.body.appendChild(SElement('app-root'));
  final asyncApp = await createApplicationRef(
    renderer: ServerRenderer(asyncDoc),
    platformId: 'browser',
    document: asyncDoc,
    providers: [provideAnimationsAsync()],
  );
  final asyncRef = asyncApp.bootstrap(AppNgDef);
  final asyncLegacy = asyncRef.componentView.debugComponents[1].instance as LegacyCmp;
  print('async ${asyncApp.renderer.runtimeType} ${byId(asyncDoc, 'panel')!.getAttribute('style')}');
  await settle(asyncApp);
  print('async loaded ${byId(asyncDoc, 'panel')!.getAttribute('style')}');
  asyncLegacy.isOpen.set(false);
  await settle(asyncApp);
  await Future<void>.delayed(const Duration(milliseconds: 150));
  await settle(asyncApp);
  print('async closed ${byId(asyncDoc, 'panel')!.getAttribute('style')} ${asyncLegacy.log.join(',')}');
  asyncApp.destroy();
  print('---');

  // ----- rapid toggling and @for moves -----
  final toggleDoc = SDocument();
  toggleDoc.body.appendChild(SElement('app-root'));
  final togglePlatform = MockNativeAnimationPlatform()
    ..classAnimations['fade-out'] = const ElementAnimationTiming(duration: 200, animationName: 'fadeOut')
    ..classAnimations['item-out'] = const ElementAnimationTiming(duration: 300, transitionProperty: 'opacity');
  final toggleApp = await createApplicationRef(
    renderer: ServerRenderer(toggleDoc),
    platformId: 'browser',
    document: toggleDoc,
    providers: [ValueProvider(NativeAnimationPlatform, togglePlatform), ...provideNoopAnimations()],
  );
  final toggleRef = toggleApp.bootstrap(AppNgDef);
  await settle(toggleApp);
  final toggle = toggleRef.componentView.debugComponents[0].instance as NativeCmp;
  togglePlatform.flushAnimationFrames();
  toggle.show.set(false);
  await settle(toggleApp);
  togglePlatform.flushAnimationFrames();
  print('toggle leaving ${toggleDoc.querySelectorAll('#cls').length}');
  // Shown again while the old node animates away: the old node is removed
  // right away (Angular's `cancelLeavingNodes`).
  toggle.show.set(true);
  await settle(toggleApp);
  print('toggle again ${toggleDoc.querySelectorAll('#cls').map(describe).join(' ')}');
  // Reordering moves the items: no leave animation, nothing removed.
  toggle.items.set(['c', 'b', 'a']);
  await settle(toggleApp);
  togglePlatform
    ..flushAnimationFrames()
    ..elapse(1000);
  await settle(toggleApp);
  print('moved ${toggleDoc.querySelectorAll('li').map((e) => '${e.textContent.trim()}${e.classList.contains('item-out') ? '!' : ''}').join(',')}');
  toggleApp.destroy();
}
