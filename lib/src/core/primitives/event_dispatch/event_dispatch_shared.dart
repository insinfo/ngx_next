// VM-safe barrel of the event-dispatch (JSAction) primitives: constants and
// the inline early event contract script. It does not import package:web or
// dart:js_interop, so it can be used by the server renderer and VM code.
//
// The browser runtime is exported by event_dispatch.dart (which re-exports
// this barrel).

export 'attribute.dart';
export 'char.dart';
export 'contract_binary.dart';
export 'event_contract_defines.dart';
export 'event_info_properties.dart';
export 'event_type.dart';
export 'key_code.dart';
export 'property.dart';
export 'restriction.dart';
