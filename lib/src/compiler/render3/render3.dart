// Barrel for the Render3 template front-end of the ngx_next compiler.
//
// Exposes the R3 template AST, the HTML -> R3 transform, `parseTemplate`, the t2 binder and the
// supporting binding parser / directive matching utilities.
//
// Note: the R3 AST classes `Element`, `Text`, `Comment` and `Node` share names with the ml_parser
// (HTML) AST. Import this library with a prefix (e.g. `as t`) when both are needed.

export '../directive_matching.dart';
export '../template_parser/binding_parser.dart';
export '../template_parser/template_preparser.dart';
export 'combined_visitor.dart';
export 'property_mapping.dart';
export 'r3_ast.dart';
export 'r3_boundaries.dart';
export 'r3_content_blocks.dart';
export 'r3_control_flow.dart';
export 'r3_deferred_blocks.dart';
export 'r3_deferred_triggers.dart';
export 'r3_template_transform.dart';
export 'style_parser.dart';
export 't2_api.dart';
export 't2_binder.dart';
export 'template.dart';
export 'util.dart';
