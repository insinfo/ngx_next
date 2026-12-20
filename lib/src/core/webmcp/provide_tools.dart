// Port of angular/packages/core/src/webmcp/provide_tools.ts.
import '../di/injector.dart';
import 'declare_tool.dart';
import 'types.dart';

/// Provides WebMCP [tools] tied to the lifecycle of their injector
/// (experimental): they are registered when the environment is initialized
/// and unregistered when its injector is destroyed, whose injection context
/// they run in. For the providers of the application or of a route.
EnvironmentProviders provideExperimentalWebMcpTools(List<WebMcpToolDescriptor> tools) => makeEnvironmentProviders([
      provideEnvironmentInitializer(() {
        for (final tool in tools) {
          declareExperimentalWebMcpTool(tool);
        }
      }),
    ]);
