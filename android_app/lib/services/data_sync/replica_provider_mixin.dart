import 'package:flutter/foundation.dart';
import 'patient_sync_session.dart';
import 'replica_data_sources.dart';

/// Invalidate all presentation caches after a local write, ID remap or pull.
mixin ReplicaProviderMixin on ChangeNotifier {
  PatientSyncSession? _observedReplica;
  bool _replicaDisposed = false;
  void invalidateReplicaCaches();
  PatientSyncSession? get protocolSession {
    final current = boundReplicaSession;
    if (!identical(current, _observedReplica)) {
      _observedReplica?.removeStateListener(_replicaChanged);
      _observedReplica = current;
      current?.addStateListener(_replicaChanged);
      invalidateReplicaCaches();
    }
    return current;
  }

  void _replicaChanged() {
    if (_replicaDisposed) return;
    invalidateReplicaCaches();
    notifyListeners();
  }

  @override
  void dispose() {
    _replicaDisposed = true;
    _observedReplica?.removeStateListener(_replicaChanged);
    super.dispose();
  }
}
