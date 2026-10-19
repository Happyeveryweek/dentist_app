enum BackupKind {
  mysqlPrimary,
  mysqlReplica,
  legacyBusiness,
  standaloneSqlite,
  unknown,
}

class BackupDescriptor {
  BackupDescriptor({
    required this.kind,
    required this.manifestId,
    required this.databaseUuid,
    required this.deviceId,
    required this.hashMatches,
    required this.hasProtocolTables,
  });

  final BackupKind kind;
  final String? manifestId;
  final String? databaseUuid;
  final String? deviceId;
  final bool hashMatches;
  final bool hasProtocolTables;
}

class RestorePlan {
  RestorePlan({
    required this.confirmed,
    required this.targetKind,
    required this.targetUuid,
    required this.targetDeviceId,
    required this.activeTasks,
    required this.unfinishedRepair,
  });

  final bool confirmed;
  final BackupKind targetKind;
  final String? targetUuid;
  final String? targetDeviceId;
  final int activeTasks;
  final bool unfinishedRepair;
}

class RestoreDecision {
  RestoreDecision({required this.allowWrite, required this.reason});

  final bool allowWrite;
  final String reason;
}

class RestoreGuard {
  RestoreDecision evaluate({
    required BackupDescriptor backup,
    required RestorePlan plan,
  }) {
    if (!backup.hashMatches || backup.kind == BackupKind.unknown) {
      return RestoreDecision(allowWrite: false, reason: 'manifest 或哈希不符');
    }
    if (!plan.confirmed) {
      return RestoreDecision(allowWrite: false, reason: '没有确认过的恢复计划');
    }
    if (plan.activeTasks > 0 || plan.unfinishedRepair) {
      return RestoreDecision(allowWrite: false, reason: '仍有待处理任务或恢复会话');
    }
    if (backup.kind == BackupKind.legacyBusiness) {
      return RestoreDecision(allowWrite: false, reason: '旧业务备份只能走隔离差异导入');
    }
    if (backup.kind == BackupKind.mysqlReplica) {
      final sameIdentity =
          backup.databaseUuid != null &&
          backup.databaseUuid == plan.targetUuid &&
          backup.deviceId != null &&
          backup.deviceId == plan.targetDeviceId &&
          backup.hasProtocolTables;
      if (!sameIdentity) {
        return RestoreDecision(allowWrite: false, reason: '缓存身份或设备不符');
      }
    }
    if (backup.kind == BackupKind.mysqlPrimary && !backup.hasProtocolTables) {
      return RestoreDecision(allowWrite: false, reason: '主库备份缺少协议表');
    }
    if (backup.kind == BackupKind.standaloneSqlite &&
        plan.targetKind != BackupKind.standaloneSqlite) {
      return RestoreDecision(allowWrite: false, reason: '独立库快照不能写入缓存');
    }
    return RestoreDecision(allowWrite: true, reason: '恢复计划通过检查');
  }
}

BackupKind classifyBackupManifest(String? manifestId) {
  switch (manifestId) {
    case 'mysql_primary_sync_v1':
      return BackupKind.mysqlPrimary;
    case 'mysql_replica_v1':
      return BackupKind.mysqlReplica;
    case 'legacy_business':
      return BackupKind.legacyBusiness;
    case 'standalone_sqlite':
      return BackupKind.standaloneSqlite;
    default:
      return BackupKind.unknown;
  }
}
