// Port of angular/packages/core/src/di/{host_attribute_token,
// host_tag_name_token}.ts: tokens resolved on the host element of the
// directive being created, never on its ancestors.
import 'injector.dart';

/// A token resolved on the element where the lookup starts.
abstract interface class HostElementToken {}

/// Injects a static attribute of the host element:
///
/// ```dart
/// final type = inject<String>(const HostAttributeToken('type'));
/// final name = inject<String?>(const HostAttributeToken('name'), optional: true);
/// ```
class HostAttributeToken extends InjectionToken<String> implements HostElementToken {
  const HostAttributeToken(this.attributeName) : super(attributeName);
  final String attributeName;

  @override
  bool operator ==(Object other) => other is HostAttributeToken && other.attributeName == attributeName;

  @override
  int get hashCode => attributeName.hashCode;

  @override
  String toString() => 'HostAttributeToken $attributeName';
}

/// The tag name of the host element. Not available on `<ng-container>` and
/// `<ng-template>` (inject it with `optional: true` there).
// ignore: constant_identifier_names
const InjectionToken<String> HOST_TAG_NAME = HostTagNameToken._();

final class HostTagNameToken extends InjectionToken<String> implements HostElementToken {
  const HostTagNameToken._() : super('HOST_TAG_NAME');
}
