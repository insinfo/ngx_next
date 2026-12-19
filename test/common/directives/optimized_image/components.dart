// Components of the NgOptimizedImage specs.
import 'package:ngx_next/common.dart';
import 'package:ngx_next/core.dart';

@Component(
  template: '<img ngSrc="path/img.png" style="border-radius: 5px" fill>'
      '<img ngSrc="path/img.png" width="150" height="50" priority crossorigin="anonymous">'
      '<img ngSrc="path/img.png" width="150" height="50" priority>'
      '<img ngSrc="path/img.png" width="150" height="50" priority>',
  imports: [NgOptimizedImage],
)
class StaticImages {}
