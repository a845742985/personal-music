import 'package:personal_music_pc/playback/output_device.dart';

/// Deterministic output endpoint used by S1-04 UI/controller tests.
OutputEndpoint testEndpoint(
  String id,
  String name, {
  String adapter = 'Test Audio Adapter',
  String container = '{test-container}',
  bool isDefault = false,
}) {
  return OutputEndpoint(
    id: id,
    name: name,
    adapter: adapter,
    container: container,
    isDefault: isDefault,
  );
}

/// In-memory [OutputMonitor] whose active endpoints/default can be changed by
/// the test between polls (default switch, unplug, re-plug, same-name peers).
class FakeOutputMonitor implements OutputMonitor {
  FakeOutputMonitor({
    required List<OutputEndpoint> endpoints,
    String? defaultId,
  }) {
    setOutputs(endpoints, defaultId: defaultId, bumpRevision: false);
  }

  late OutputSnapshot _snapshot;
  int _revision = 0;
  int calls = 0;

  OutputSnapshot get current => _snapshot;

  @override
  Future<OutputSnapshot> snapshot() async {
    calls++;
    return _snapshot;
  }

  void setOutputs(
    List<OutputEndpoint> endpoints, {
    String? defaultId,
    bool bumpRevision = true,
  }) {
    if (bumpRevision) _revision++;
    _snapshot = OutputSnapshot(
      endpoints: <OutputEndpoint>[
        for (final endpoint in endpoints)
          endpoint.copyWith(isDefault: endpoint.id == defaultId),
      ],
      defaultId: defaultId,
      revision: _revision,
      listenerActive: true,
    );
  }

  void setDefault(String? defaultId) {
    setOutputs(_snapshot.endpoints, defaultId: defaultId);
  }

  void removeEndpoint(String id, {String? newDefaultId}) {
    final remaining = _snapshot.endpoints
        .where((endpoint) => endpoint.id != id)
        .toList();
    final defaultId = newDefaultId ?? _snapshot.defaultId;
    setOutputs(remaining, defaultId: defaultId == id ? null : defaultId);
  }

  void restoreEndpoint(OutputEndpoint endpoint, {String? defaultId}) {
    final endpoints = <OutputEndpoint>[
      for (final existing in _snapshot.endpoints)
        if (existing.id != endpoint.id) existing,
      endpoint,
    ];
    setOutputs(endpoints, defaultId: defaultId ?? _snapshot.defaultId);
  }
}
