// Components of the router resource specs.
import 'package:ngx_next/core.dart';
import 'package:ngx_next/router.dart';

@Component(template: '')
class TargetCmp {}

@Component(template: 'lazy loaded')
class LazyCmp {}

@Component(template: '')
class InputBindingCmp {
  @Input()
  String? user;
  @Input()
  Resource<String?>? extra;
}

@Component(template: '{{ resources?.["user"]?.value() }}|{{ user?.value() }}|{{ name() }}')
class ProfileCmp {
  ProfileCmp(this.route) : resources = route.resources;

  final ActivatedRoute route;

  /// Captured when the component is created.
  final RouterResources? resources;
  late final RouterResource<Object?>? user = resources?['user'];
  late final Signal<Object?> name = computed(() => route.resources?['user']?.value());

  bool? refresh() => user?.reload();
}

@Component(template: '')
class CrashingCmp implements OnInit {
  @override
  void ngOnInit() => throw Exception('Not found');
}

@Component(template: 'Error #{{ id }} ({{ category }}): {{ error }}')
class ProductErrorCmp {
  @Input()
  String? id;
  @Input()
  String? category;
  @Input()
  Object? error;
}
