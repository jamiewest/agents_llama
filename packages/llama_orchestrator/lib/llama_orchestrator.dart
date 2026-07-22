/// Memory-aware orchestration of per-agent llama.cpp contexts over a
/// single loaded model: KV-cache swapping between agents, GGUF-based
/// memory estimation, and dynamic context sizing.
library;

export 'src/agent_profile.dart';
export 'src/memory/budget_planner.dart';
export 'src/memory/memory_estimator.dart';
export 'src/memory/memory_monitor.dart';
export 'src/memory/memory_monitor_factory.dart';
export 'src/orchestrator.dart';
export 'src/orchestrator_events.dart';
export 'src/state/snapshot_store.dart';
export 'src/state/snapshot_types.dart';
