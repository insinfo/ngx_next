// Components of the platform, environment and DI token specs.
import 'package:ngx_next/core.dart';

@Directive(selector: '[host-info]')
class HostInfo {
  final String? type = inject<String?>(const HostAttributeToken('type'), optional: true);
  final String? tag = inject<String?>(HOST_TAG_NAME, optional: true);
}

@Component(
  selector: 'host-info-app',
  imports: [HostInfo],
  template: '<button host-info type="submit"></button><svg><linearGradient host-info></linearGradient></svg>'
      '<div type="parent"><i host-info></i></div><ng-container host-info></ng-container>',
)
class HostInfoApp {
  final infos = viewChildren<HostInfo>(HostInfo);
}

@Directive(selector: '[requires-type]')
class RequiresType {
  final String type = inject<String>(const HostAttributeToken('type'));
}

@Component(selector: 'requires-type-app', imports: [RequiresType], template: '<i requires-type></i>')
class RequiresTypeApp {}

@Directive(selector: '[requires-tag]')
class RequiresTag {
  final String tag = inject<String>(HOST_TAG_NAME);
}

@Component(selector: 'requires-tag-app', imports: [RequiresTag], template: '<ng-container requires-tag></ng-container>')
class RequiresTagApp {}

@Component(
  selector: 'reflected-comp',
  template: '<ng-content></ng-content><ng-content select="content-selector-a"></ng-content>',
)
class ReflectedComp {
  @Input('inputName')
  String inputPropName = '';
  final outputPropName = output<void>(alias: 'outputName');
}

/// An OnPush component whose binding changes without notifying Angular.
@Component(selector: 'silent-comp', template: '{{ value }}', changeDetection: ChangeDetectionStrategy.onPush)
class SilentComp {
  static int value_ = 0;
  int get value => value_;
}

@Component(selector: 'silent-app', imports: [SilentComp], template: '<silent-comp></silent-comp>')
class SilentApp {}

@Injectable(providedIn: 'platform')
class PlatformCounter {
  int value = 0;
}

@Injectable(providedIn: null)
class LazyService {
  final String name = 'lazy';
}

@Component(selector: 'uses-platform-service', template: '')
class UsesPlatformService {
  final PlatformCounter counter = inject<PlatformCounter>(PlatformCounter);
}
