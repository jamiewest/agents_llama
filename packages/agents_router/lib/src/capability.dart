/// What a backend can do, and what an agent needs it to do.
library;

/// A discrete capability a backend either has or lacks.
enum AgentCapability {
  /// Plain text generation.
  textGeneration,

  /// Token-by-token streaming responses.
  streaming,

  /// Tool / function calling.
  toolCalling,

  /// Image inputs.
  vision,

  /// Interleaved thinking / reasoning traces.
  thinking,

  /// Schema-constrained (JSON) output.
  structuredOutput,
}

/// The capabilities a backend declares.
final class CapabilitySet {
  const CapabilitySet(this.capabilities, {this.maxContextTokens});

  /// Discrete capabilities the backend supports.
  final Set<AgentCapability> capabilities;

  /// Largest usable context window, when known.
  final int? maxContextTokens;

  bool contains(AgentCapability capability) =>
      capabilities.contains(capability);

  /// Whether this set can serve [requirements].
  ///
  /// An unknown [maxContextTokens] is treated as sufficient: a backend that
  /// does not declare a window is not rejected on context size.
  bool satisfies(CapabilityRequirements requirements) {
    if (!capabilities.containsAll(requirements.required)) return false;
    final needed = requirements.minContextTokens;
    final available = maxContextTokens;
    if (needed != null && available != null && available < needed) {
      return false;
    }
    return true;
  }

  /// The required capabilities missing from this set, for diagnostics.
  Set<AgentCapability> missingFor(CapabilityRequirements requirements) =>
      requirements.required.difference(capabilities);
}

/// The capabilities an agent's requests need from a backend.
final class CapabilityRequirements {
  const CapabilityRequirements({
    this.required = const {},
    this.minContextTokens,
  });

  /// Capabilities without which the agent cannot run.
  final Set<AgentCapability> required;

  /// Smallest acceptable context window, when the agent knows its shape.
  final int? minContextTokens;

  static const CapabilityRequirements none = CapabilityRequirements();
}
