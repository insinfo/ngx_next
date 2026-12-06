// Port of ngrouter 4.0.0-dev.3 `test/lifecycle_test.dart`.
// Copyright (c) 2014-2020 Dart Project Authors. MIT license, see
// lib/src/compat/router/LICENSE.
import 'package:ngx_next/compat/ngrouter/ngrouter.dart';
import 'package:ngx_next/compat/ngrouter/testing.dart';
import 'package:ngx_next/core.dart';
import 'package:ngx_next/testing.dart';
import 'package:test/test.dart';

import 'lifecycle_components.ngx.dart';

void main() {
  registerTestBedHooks(setUp, tearDown);
  // /first-child -> /second-child
  test('navigate to and from a sibling', () async {
    final ComponentFixture<TestNavigateToSibling> fixture =
        await setup(TestNavigateToSiblingNgDef);
    final log = fixture.componentInstance.lifecycleLog;
    final router = fixture.componentInstance.router;
    expect(log, [
      '$FirstChildComponent[0].ngOnInit',
      '$FirstChildComponent[0].canActivate',
      '$FirstChildComponent[0].onActivate',
    ]);
    log.clear();
    expect(await router.navigate('/second-child'), NavigationResult.success);
    expect(log, [
      '$FirstChildComponent[0].canNavigate',
      '$SecondChildComponent[0].ngOnInit',
      '$FirstChildComponent[0].canDeactivate',
      '$SecondChildComponent[0].canActivate',
      '$FirstChildComponent[0].onDeactivate',
      '$FirstChildComponent[0].canReuse',
      '$FirstChildComponent[0].ngOnDestroy',
      '$SecondChildComponent[0].onActivate',
    ]);
    log.clear();
    expect(await router.navigate('/first-child'), NavigationResult.success);
    expect(log, [
      '$SecondChildComponent[0].canNavigate',
      '$FirstChildComponent[1].ngOnInit',
      '$SecondChildComponent[0].canDeactivate',
      '$FirstChildComponent[1].canActivate',
      '$SecondChildComponent[0].onDeactivate',
      '$SecondChildComponent[0].canReuse',
      '$SecondChildComponent[0].ngOnDestroy',
      '$FirstChildComponent[1].onActivate',
    ]);
  });

  // /first-reusable-child -> /second-child -> /first-reusable-child
  test('navigate from a reusable component to a sibling and back', () async {
    final ComponentFixture<TestNavigateToSiblingFromReusableChild> fixture =
        await setup(
      TestNavigateToSiblingFromReusableChildNgDef,
    );
    final log = fixture.componentInstance.lifecycleLog;
    final router = fixture.componentInstance.router;
    expect(log, [
      '$FirstReusableChildComponent[0].ngOnInit',
      '$FirstReusableChildComponent[0].canActivate',
      '$FirstReusableChildComponent[0].onActivate',
    ]);
    log.clear();
    expect(await router.navigate('/second-child'), NavigationResult.success);
    expect(log, [
      '$FirstReusableChildComponent[0].canNavigate',
      '$SecondChildComponent[0].ngOnInit',
      '$FirstReusableChildComponent[0].canDeactivate',
      '$SecondChildComponent[0].canActivate',
      '$FirstReusableChildComponent[0].onDeactivate',
      '$FirstReusableChildComponent[0].canReuse',
      '$SecondChildComponent[0].onActivate',
    ]);
    log.clear();
    expect(await router.navigate('/first-reusable-child'),
        NavigationResult.success);
    expect(log, [
      '$SecondChildComponent[0].canNavigate',
      '$SecondChildComponent[0].canDeactivate',
      '$FirstReusableChildComponent[0].canActivate',
      '$SecondChildComponent[0].onDeactivate',
      '$SecondChildComponent[0].canReuse',
      '$SecondChildComponent[0].ngOnDestroy',
      '$FirstReusableChildComponent[0].onActivate',
    ]);
  });

  // /parent/first-child -> /parent/second-child -> /parent/first-child
  test('navigate to a nested sibling and back', () async {
    final ComponentFixture<TestNavigateToNestedSibling> fixture =
        await setup(TestNavigateToNestedSiblingNgDef);
    final log = fixture.componentInstance.lifecycleLog;
    final router = fixture.componentInstance.router;
    expect(log, [
      '$ParentComponent[0].ngOnInit',
      '$FirstChildComponent[0].ngOnInit',
      '$ParentComponent[0].canActivate',
      '$FirstChildComponent[0].canActivate',
      '$ParentComponent[0].onActivate',
      '$FirstChildComponent[0].onActivate',
    ]);
    log.clear();
    expect(await router.navigate('/parent/second-child'),
        NavigationResult.success);
    expect(log, [
      '$ParentComponent[0].canNavigate',
      '$FirstChildComponent[0].canNavigate',
      '$SecondChildComponent[0].ngOnInit',
      '$ParentComponent[0].canDeactivate',
      '$FirstChildComponent[0].canDeactivate',
      '$ParentComponent[0].canActivate',
      '$SecondChildComponent[0].canActivate',
      '$ParentComponent[0].onDeactivate',
      '$FirstChildComponent[0].onDeactivate',
      '$ParentComponent[0].canReuse',
      '$FirstChildComponent[0].ngOnDestroy',
      '$SecondChildComponent[0].ngOnDestroy',
      '$ParentComponent[0].ngOnDestroy',
      '$ParentComponent[1].ngOnInit',
      '$ParentComponent[1].onActivate',
      '$SecondChildComponent[1].ngOnInit',
      '$SecondChildComponent[1].onActivate',
    ]);
    log.clear();
    expect(
        await router.navigate('/parent/first-child'), NavigationResult.success);
    expect(log, [
      '$ParentComponent[1].canNavigate',
      '$SecondChildComponent[1].canNavigate',
      '$FirstChildComponent[1].ngOnInit',
      '$ParentComponent[1].canDeactivate',
      '$SecondChildComponent[1].canDeactivate',
      '$ParentComponent[1].canActivate',
      '$FirstChildComponent[1].canActivate',
      '$ParentComponent[1].onDeactivate',
      '$SecondChildComponent[1].onDeactivate',
      '$ParentComponent[1].canReuse',
      '$SecondChildComponent[1].ngOnDestroy',
      '$FirstChildComponent[1].ngOnDestroy',
      '$ParentComponent[1].ngOnDestroy',
      '$ParentComponent[2].ngOnInit',
      '$ParentComponent[2].onActivate',
      '$FirstChildComponent[2].ngOnInit',
      '$FirstChildComponent[2].onActivate',
    ]);
  });

  // /reusable-parent/first-child -> /reusable-parent/second-child
  test('navigate to a nested sibling with a reusable parent', () async {
    final ComponentFixture<TestNavigateToNestedSiblingWithSharedParent> fixture =
        await setup(
      TestNavigateToNestedSiblingWithSharedParentNgDef,
    );
    final log = fixture.componentInstance.lifecycleLog;
    final router = fixture.componentInstance.router;
    expect(log, [
      '$ReusableParentComponent[0].ngOnInit',
      '$FirstChildComponent[0].ngOnInit',
      '$ReusableParentComponent[0].canActivate',
      '$FirstChildComponent[0].canActivate',
      '$ReusableParentComponent[0].onActivate',
      '$FirstChildComponent[0].onActivate',
    ]);
    log.clear();
    expect(await router.navigate('/reusable-parent/second-child'),
        NavigationResult.success);
    expect(log, [
      '$ReusableParentComponent[0].canNavigate',
      '$FirstChildComponent[0].canNavigate',
      '$SecondChildComponent[0].ngOnInit',
      '$ReusableParentComponent[0].canDeactivate',
      '$FirstChildComponent[0].canDeactivate',
      '$ReusableParentComponent[0].canActivate',
      '$SecondChildComponent[0].canActivate',
      '$ReusableParentComponent[0].onDeactivate',
      '$FirstChildComponent[0].onDeactivate',
      '$ReusableParentComponent[0].canReuse',
      '$ReusableParentComponent[0].onActivate',
      '$FirstChildComponent[0].canReuse',
      '$FirstChildComponent[0].ngOnDestroy',
      '$SecondChildComponent[0].onActivate',
    ]);
  });

  // /first-parent/first-child -> /second-parent/second-child
  test('navigate between nested routes', () async {
    final ComponentFixture<TestNavigateBetweenNestedRoutes> fixture = await setup(
      TestNavigateBetweenNestedRoutesNgDef,
    );
    final log = fixture.componentInstance.lifecycleLog;
    final router = fixture.componentInstance.router;
    expect(log, [
      '$FirstParentComponent[0].ngOnInit',
      '$FirstChildComponent[0].ngOnInit',
      '$FirstParentComponent[0].canActivate',
      '$FirstChildComponent[0].canActivate',
      '$FirstParentComponent[0].onActivate',
      '$FirstChildComponent[0].onActivate',
    ]);
    log.clear();
    expect(await router.navigate('/second-parent/second-child'),
        NavigationResult.success);
    expect(log, [
      '$FirstParentComponent[0].canNavigate',
      '$FirstChildComponent[0].canNavigate',
      '$SecondParentComponent[0].ngOnInit',
      '$SecondChildComponent[0].ngOnInit',
      '$FirstParentComponent[0].canDeactivate',
      '$FirstChildComponent[0].canDeactivate',
      '$SecondParentComponent[0].canActivate',
      '$SecondChildComponent[0].canActivate',
      '$FirstParentComponent[0].onDeactivate',
      '$FirstChildComponent[0].onDeactivate',
      '$FirstParentComponent[0].canReuse',
      '$FirstChildComponent[0].ngOnDestroy',
      '$FirstParentComponent[0].ngOnDestroy',
      '$SecondParentComponent[0].onActivate',
      '$SecondChildComponent[0].onActivate',
    ]);
  });

  // /first-reusable-parent/first-child -> /second-parent/second-child
  test('navigate between nested routes with a reusable parent', () async {
    final ComponentFixture<TestNavigateBetweenNestedRoutesWithReusableParent>
        fixture = await setup(
      TestNavigateBetweenNestedRoutesWithReusableParentNgDef,
    );
    final log = fixture.componentInstance.lifecycleLog;
    final router = fixture.componentInstance.router;
    expect(log, [
      '$FirstReusableParentComponent[0].ngOnInit',
      '$FirstChildComponent[0].ngOnInit',
      '$FirstReusableParentComponent[0].canActivate',
      '$FirstChildComponent[0].canActivate',
      '$FirstReusableParentComponent[0].onActivate',
      '$FirstChildComponent[0].onActivate',
    ]);
    log.clear();
    expect(await router.navigate('/second-parent/second-child'),
        NavigationResult.success);
    expect(log, [
      '$FirstReusableParentComponent[0].canNavigate',
      '$FirstChildComponent[0].canNavigate',
      '$SecondParentComponent[0].ngOnInit',
      '$SecondChildComponent[0].ngOnInit',
      '$FirstReusableParentComponent[0].canDeactivate',
      '$FirstChildComponent[0].canDeactivate',
      '$SecondParentComponent[0].canActivate',
      '$SecondChildComponent[0].canActivate',
      '$FirstReusableParentComponent[0].onDeactivate',
      '$FirstChildComponent[0].onDeactivate',
      '$FirstReusableParentComponent[0].canReuse',
      '$SecondParentComponent[0].onActivate',
      '$SecondChildComponent[0].onActivate',
    ]);
  });

  // /first-reusable-parent/first-child -> /second-reusable-parent/second-child
  //
  // The 'first-reusable-parent' and 'second-reusable-parent' routes actually
  // map to the same component factory, which should be reused.
  test('navigate between nested routes with the same reusable parent',
      () async {
    final ComponentFixture<TestNavigateBetweenNestedRoutesWithSameReusableParent>
        fixture = await setup(
      TestNavigateBetweenNestedRoutesWithSameReusableParentNgDef,
    );
    final log = fixture.componentInstance.lifecycleLog;
    final router = fixture.componentInstance.router;
    expect(log, [
      '$ReusableParentComponent[0].ngOnInit',
      '$FirstChildComponent[0].ngOnInit',
      '$ReusableParentComponent[0].canActivate',
      '$FirstChildComponent[0].canActivate',
      '$ReusableParentComponent[0].onActivate',
      '$FirstChildComponent[0].onActivate',
    ]);
    log.clear();
    expect(await router.navigate('/second-reusable-parent/second-child'),
        NavigationResult.success);
    expect(log, [
      '$ReusableParentComponent[0].canNavigate',
      '$FirstChildComponent[0].canNavigate',
      '$SecondChildComponent[0].ngOnInit',
      '$ReusableParentComponent[0].canDeactivate',
      '$FirstChildComponent[0].canDeactivate',
      '$ReusableParentComponent[0].canActivate',
      '$SecondChildComponent[0].canActivate',
      '$ReusableParentComponent[0].onDeactivate',
      '$FirstChildComponent[0].onDeactivate',
      '$ReusableParentComponent[0].canReuse',
      '$ReusableParentComponent[0].onActivate',
      '$FirstChildComponent[0].canReuse',
      '$FirstChildComponent[0].ngOnDestroy',
      '$SecondChildComponent[0].onActivate',
    ]);
  });

  test('navigate to the same route should do nothing', () async {
    final ComponentFixture<TestNavigateToSibling> fixture =
        await setup(TestNavigateToSiblingNgDef);
    final log = fixture.componentInstance.lifecycleLog;
    final router = fixture.componentInstance.router;
    expect(log, [
      '$FirstChildComponent[0].ngOnInit',
      '$FirstChildComponent[0].canActivate',
      '$FirstChildComponent[0].onActivate',
    ]);
    log.clear();
    expect(await router.navigate('/'), NavigationResult.success);
    expect(log, [
      '$FirstChildComponent[0].canNavigate',
    ]);
  });

  test('reload the same route', () async {
    final ComponentFixture<TestNavigateToSibling> fixture =
        await setup(TestNavigateToSiblingNgDef);
    final log = fixture.componentInstance.lifecycleLog;
    final router = fixture.componentInstance.router;
    expect(log, [
      '$FirstChildComponent[0].ngOnInit',
      '$FirstChildComponent[0].canActivate',
      '$FirstChildComponent[0].onActivate',
    ]);
    log.clear();
    expect(await router.navigate('/', NavigationParams(reload: true)),
        NavigationResult.success);
    expect(log, [
      '$FirstChildComponent[0].canNavigate',
      '$FirstChildComponent[0].canDeactivate',
      '$FirstChildComponent[0].canActivate',
      '$FirstChildComponent[0].onDeactivate',
      '$FirstChildComponent[0].canReuse',
      '$FirstChildComponent[0].ngOnDestroy',
      '$FirstChildComponent[1].ngOnInit',
      '$FirstChildComponent[1].onActivate'
    ]);
  });

  test('prevent navigation before other lifecycle callbacks', () async {
    final ComponentFixture<TestPreventNavigation> fixture =
        await setup(TestPreventNavigationNgDef);
    final log = fixture.componentInstance.lifecycleLog;
    final router = fixture.componentInstance.router;
    expect(log, [
      '$CantNavigateChildComponent[0].ngOnInit',
      '$CantNavigateChildComponent[0].canActivate',
      '$CantNavigateChildComponent[0].onActivate',
    ]);
    log.clear();
    expect(await router.navigate('/second-child'),
        NavigationResult.blockedByGuard);
    expect(log, [
      '$CantNavigateChildComponent[0].canNavigate',
    ]);
  });

  test('redirect to a sibling', () async {
    final ComponentFixture<TestRedirectToSibling> fixture =
        await setup(TestRedirectToSiblingNgDef);
    final log = fixture.componentInstance.lifecycleLog;
    final router = fixture.componentInstance.router;
    expect(log, [
      '$FirstChildComponent[0].ngOnInit',
      '$FirstChildComponent[0].canActivate',
      '$FirstChildComponent[0].onActivate',
    ]);
    log.clear();
    expect(await router.navigate('/foo'), NavigationResult.success);
    expect(log, [
      '$FirstChildComponent[0].canNavigate',
      '$SecondChildComponent[0].ngOnInit',
      '$FirstChildComponent[0].canDeactivate',
      '$SecondChildComponent[0].canActivate',
      '$FirstChildComponent[0].onDeactivate',
      '$FirstChildComponent[0].canReuse',
      '$FirstChildComponent[0].ngOnDestroy',
      '$SecondChildComponent[0].onActivate',
    ]);
  });
}


List<String> createStringList() => [];
Map<String, int> createStringIntMap() => {};

Future<ComponentFixture<T>> setup<T>(ComponentDef<T> def) async {
  TestBed.configureTestingModule(providers: [
    const FactoryProvider(lifecycleLogToken, createStringList),
    const FactoryProvider(instanceIdsToken, createStringIntMap),
    ...routerProvidersTest,
  ]);
  final fixture = TestBed.createComponent(def);
  fixture.detectChanges();
  await fixture.whenStable();
  return fixture;
}
