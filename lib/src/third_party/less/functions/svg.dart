// Port of less.js `lib/less/functions/svg.js`. Apache License 2.0, see LICENSE.

import '../contexts.dart';
import '../js.dart';
import '../less_error.dart';
import '../tree/color.dart';
import '../tree/dimension.dart';
import '../tree/expression.dart';
import '../tree/node.dart';
import '../tree/quoted.dart';
import '../tree/url.dart';
import 'function_caller.dart';
import 'function_registry.dart';

Never _throwArgumentDescriptor() => throw LessError(
    type: 'Argument',
    message: 'svg-gradient expects direction, start_color [start_position], [color position,]...,'
        ' end_color [end_position] or direction, color list');

Object? svgGradient(FunctionCaller call, Args args) {
  final renderEnv = Context();
  final direction = args.require(0, 'toCSS').toCSS(renderEnv);

  final List<Node> stops;
  if (args.length == 2) {
    final value = args[1]!.value;
    switch (value) {
      case null:
        jsUndefined('length');
      case List<Node>(length: < 2) || String(length: < 2):
        _throwArgumentDescriptor();
      case List<Node>():
        stops = value;
      default:
        // It is an error too, but after that of the direction.
        stops = [HoleNode()];
    }
  } else if (args.length < 3) {
    _throwArgumentDescriptor();
  } else {
    stops = args.list.sublist(1);
  }

  var gradientType = 'linear';
  var rectangleDimension = 'x="0" y="0" width="1" height="1"';
  final String gradientDirectionSvg;
  switch (direction) {
    case 'to bottom':
      gradientDirectionSvg = 'x1="0%" y1="0%" x2="0%" y2="100%"';
    case 'to right':
      gradientDirectionSvg = 'x1="0%" y1="0%" x2="100%" y2="0%"';
    case 'to bottom right':
      gradientDirectionSvg = 'x1="0%" y1="0%" x2="100%" y2="100%"';
    case 'to top right':
      gradientDirectionSvg = 'x1="0%" y1="100%" x2="100%" y2="0%"';
    case 'ellipse':
    case 'ellipse at center':
      gradientType = 'radial';
      gradientDirectionSvg = 'cx="50%" cy="50%" r="75%"';
      rectangleDimension = 'x="-50" y="-50" width="101" height="101"';
    default:
      throw LessError(
          type: 'Argument',
          message: "svg-gradient direction must be 'to bottom', 'to right',"
              " 'to bottom right', 'to top right' or 'ellipse at center'");
  }

  final svg = StringBuffer('<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1 1">'
      '<${gradientType}Gradient id="g" $gradientDirectionSvg>');
  for (var i = 0; i < stops.length; i++) {
    final stop = stops[i];
    Node? color = stop;
    Node? position;
    if (stop is Expression) {
      color = stop.nodes.isEmpty ? null : stop.nodes[0];
      position = stop.nodes.length < 2 ? null : stop.nodes[1];
    }
    final isEnd = i == 0 || i + 1 == stops.length;
    if (color is! Color || (!(isEnd && position == null) && position is! Dimension)) _throwArgumentDescriptor();
    final offset = position?.toCSS(renderEnv) ?? (i == 0 ? '0%' : '100%');
    final opacity = color.alpha < 1 ? ' stop-opacity="${jsNumber(color.alpha)}"' : '';
    svg.write('<stop offset="$offset" stop-color="${color.toRGB()}"$opacity/>');
  }
  svg.write('</${gradientType}Gradient><rect $rectangleDimension fill="url(#g)" /></svg>');

  final uri = 'data:image/svg+xml,${Uri.encodeComponent(svg.toString())}';
  return Url(Quoted("'", uri, escaped: false, index: call.index, fileInfo: call.fileInfo),
      index: call.index, fileInfo: call.fileInfo);
}
