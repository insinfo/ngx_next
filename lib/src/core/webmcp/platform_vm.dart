// WebMCP exists in browsers only (Angular returns early in server mode).
import '../resource/resource.dart' show ResourceAbortSignal;
import 'types.dart';

Object? findModelContext() => null;

Future<void> registerTool(
        Object modelContext, WebMcpToolDescriptor tool, ResourceAbortSignal unregister, WebMcpToolExecute execute) =>
    throw UnsupportedError('WebMCP is only available in browsers.');
