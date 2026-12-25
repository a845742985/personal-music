import 'package:personal_music_pc/src/rust/api/audio.dart' as rust_audio;

/// PC output selection modes (PC1). Default is dynamic follow of the Windows
/// default output; explicit pins one active endpoint by its stable id.
enum OutputMode { follow, explicit }

class OutputSelection {
  const OutputSelection.follow()
    : mode = OutputMode.follow,
      deviceId = null,
      name = null,
      container = null;

  const OutputSelection.explicit({
    required this.deviceId,
    required this.name,
    this.container = '',
  }) : mode = OutputMode.explicit;

  static const OutputSelection followSelection = OutputSelection.follow();

  final OutputMode mode;
  final String? deviceId;
  final String? name;
  final String? container;

  bool get isExplicit => mode == OutputMode.explicit;

  @override
  bool operator ==(Object other) =>
      other is OutputSelection &&
      other.mode == mode &&
      other.deviceId == deviceId &&
      other.name == name &&
      other.container == container;

  @override
  int get hashCode => Object.hash(mode, deviceId, name, container);

  @override
  String toString() =>
      'OutputSelection(mode: ${mode.name}, deviceId: $deviceId, name: $name, container: $container)';
}

/// One active Windows render endpoint as observed through COM.
class OutputEndpoint {
  const OutputEndpoint({
    required this.id,
    required this.name,
    this.adapter = '',
    this.container = '',
    this.isDefault = false,
  });

  /// Stable endpoint id, compatible with the Rust `audio_play` device selector
  /// (the cpal-style `wasapi:<endpoint id>` string).
  final String id;
  final String name;

  /// Adapter/endpoint info used as the second half of the visible option label.
  final String adapter;

  /// Windows PKEY_Device_ContainerId (GUID string, may be empty).
  final String container;
  final bool isDefault;

  OutputEndpoint copyWith({bool? isDefault}) => OutputEndpoint(
    id: id,
    name: name,
    adapter: adapter,
    container: container,
    isDefault: isDefault ?? this.isDefault,
  );

  @override
  bool operator ==(Object other) =>
      other is OutputEndpoint &&
      other.id == id &&
      other.name == name &&
      other.adapter == adapter &&
      other.container == container &&
      other.isDefault == isDefault;

  @override
  int get hashCode => Object.hash(id, name, adapter, container, isDefault);

  @override
  String toString() =>
      'OutputEndpoint(id: $id, name: $name, adapter: $adapter, container: $container, isDefault: $isDefault)';
}

/// Snapshot of active render endpoints + current Windows default.
class OutputSnapshot {
  const OutputSnapshot({
    required this.endpoints,
    required this.defaultId,
    this.revision = 0,
    this.listenerActive = false,
    this.error = '',
  });

  static const OutputSnapshot empty = OutputSnapshot(
    endpoints: <OutputEndpoint>[],
    defaultId: null,
  );

  final List<OutputEndpoint> endpoints;
  final String? defaultId;

  /// Increments on COM notifications (default/device state/add/remove).
  final int revision;

  /// Whether the COM notification listener is registered.
  final bool listenerActive;
  final String error;

  OutputEndpoint? get defaultEndpoint {
    final id = defaultId;
    if (id == null) return null;
    for (final endpoint in endpoints) {
      if (endpoint.id == id) return endpoint;
    }
    return null;
  }

  OutputEndpoint? endpointById(String? id) {
    if (id == null) return null;
    for (final endpoint in endpoints) {
      if (endpoint.id == id) return endpoint;
    }
    return null;
  }

  @override
  bool operator ==(Object other) =>
      other is OutputSnapshot &&
      _sameEndpoints(other.endpoints, endpoints) &&
      other.defaultId == defaultId &&
      other.revision == revision &&
      other.listenerActive == listenerActive &&
      other.error == error;

  @override
  int get hashCode => Object.hash(
    Object.hashAll(endpoints),
    defaultId,
    revision,
    listenerActive,
    error,
  );
}

bool _sameEndpoints(List<OutputEndpoint> a, List<OutputEndpoint> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

/// Output endpoint enumeration seam: FRB in production, deterministic fake in
/// tests. Only active render endpoints are returned by the snapshot.
abstract interface class OutputMonitor {
  Future<OutputSnapshot> snapshot();
}

class FrbOutputMonitor implements OutputMonitor {
  const FrbOutputMonitor();

  @override
  Future<OutputSnapshot> snapshot() async {
    final snapshot = await rust_audio.audioOutputSnapshot();
    return OutputSnapshot(
      endpoints: <OutputEndpoint>[
        for (final endpoint in snapshot.endpoints)
          OutputEndpoint(
            id: endpoint.id,
            name: endpoint.name,
            adapter: endpoint.adapter,
            container: endpoint.container,
            isDefault: endpoint.isDefault,
          ),
      ],
      defaultId: snapshot.defaultId,
      revision: snapshot.revision.toInt(),
      listenerActive: snapshot.listenerActive,
      error: snapshot.error,
    );
  }
}

/// Base display label for an active endpoint (`<友好名> · <适配器/端点信息>`).
String outputEndpointBaseLabel(OutputEndpoint endpoint) {
  final adapter = endpoint.adapter.trim();
  return adapter.isEmpty ? endpoint.name : '${endpoint.name} · $adapter';
}

/// Visible option labels, adding a short container/id suffix only when two
/// endpoints would otherwise look identical. The persisted identity always
/// keeps id + name + container.
Map<String, String> buildOutputOptionLabels(List<OutputEndpoint> endpoints) {
  final counts = <String, int>{};
  for (final endpoint in endpoints) {
    final base = outputEndpointBaseLabel(endpoint);
    counts.update(base, (value) => value + 1, ifAbsent: () => 1);
  }
  final labels = <String, String>{};
  final used = <String>{};
  for (final endpoint in endpoints) {
    var label = outputEndpointBaseLabel(endpoint);
    if ((counts[label] ?? 0) > 1) {
      final container = endpoint.container.trim();
      label = container.isEmpty
          ? '$label · ${endpoint.id}'
          : '$label · $container';
      if (used.contains(label)) {
        // Same name, adapter and container can still be distinct endpoints; the
        // id is the final disambiguator (selection always matches by id).
        label = '$label · ${endpoint.id}';
      }
    }
    if (used.contains(label)) {
      label = '${outputEndpointBaseLabel(endpoint)} · ${endpoint.id}';
    }
    used.add(label);
    labels[endpoint.id] = label;
  }
  return labels;
}
