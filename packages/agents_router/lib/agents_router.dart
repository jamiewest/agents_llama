/// Higher-level agent orchestration: routes backend-independent agent specs
/// onto local llama.cpp, remote API, or A2A backends by capability set,
/// token cost/budget, data locality, and availability.
library;

export 'src/agent_spec.dart';
export 'src/backend.dart';
export 'src/backends/a2a_backend.dart';
export 'src/backends/api_backend.dart';
export 'src/backends/llama_backend.dart';
export 'src/capability.dart';
export 'src/cost.dart';
export 'src/events.dart';
export 'src/locality.dart';
export 'src/metering_chat_client.dart';
export 'src/policy.dart';
export 'src/router.dart';
