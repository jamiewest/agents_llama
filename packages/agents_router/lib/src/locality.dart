/// Where a backend's inference runs, and how far an agent's data may travel.
library;

/// Ordered from least to most exposed; the enum index is the "distance"
/// used when checking a [RoutedAgentSpec]'s constraint.
enum DataLocality {
  /// Inference in this process / on this device (llama.cpp).
  onDevice,

  /// Inference on infrastructure the developer controls (LAN llama-server,
  /// self-hosted A2A peer).
  privateNetwork,

  /// Third-party hosted API.
  cloud;

  /// Whether data allowed to travel as far as `this` may reach [target].
  bool permits(DataLocality target) => target.index <= index;
}
