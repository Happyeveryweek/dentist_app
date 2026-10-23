enum StructureTarget {
  mysqlPrimary('MySQL 主库'),
  mysqlReplica('MySQL 本地副本'),
  sqliteStandalone('独立 SQLite');

  const StructureTarget(this.label);
  final String label;
}

enum StructureSeverity {
  unavailable('不可用'),
  risk('存在风险'),
  difference('一般差异'),
  unknown('无法判断');

  const StructureSeverity(this.label);
  final String label;
}

enum StructureIssueKind {
  missingTable,
  missingColumn,
  column,
  extraColumn,
  indexDefinition,
  foreignKey,
  identity,
  incomplete,
}

class StructureIssue {
  const StructureIssue({
    required this.severity,
    required this.kind,
    required this.table,
    this.field,
    required this.expected,
    required this.actual,
    required this.impact,
    required this.suggestion,
  });

  final StructureSeverity severity;
  final StructureIssueKind kind;
  final String table;
  final String? field;
  final String expected;
  final String actual;
  final String impact;
  final String suggestion;

  String get object => field == null ? table : '$table.$field';
  String get description =>
      '【${severity.label}】$object：期望 $expected；实际 $actual。$impact；$suggestion';

  Map<String, Object?> toMap() => {
        'severity': severity.name,
        'kind': kind.name,
        'table': table,
        'field': field,
        'expected': expected,
        'actual': actual,
        'impact': impact,
        'suggestion': suggestion,
      };

  factory StructureIssue.fromMap(Map<String, dynamic> map) => StructureIssue(
        severity: StructureSeverity.values.byName(map['severity'] as String),
        kind: StructureIssueKind.values.byName(map['kind'] as String),
        table: map['table'] as String,
        field: map['field'] as String?,
        expected: map['expected'] as String,
        actual: map['actual'] as String,
        impact: map['impact'] as String,
        suggestion: map['suggestion'] as String,
      );
}

class StructureReport {
  StructureReport({
    required this.target,
    required Iterable<String> tables,
    required this.issues,
    this.completed = true,
  }) : tables = Set.unmodifiable(tables);

  final StructureTarget target;
  final Set<String> tables;
  final List<StructureIssue> issues;
  final bool completed;

  static StructureReport? readResult(
      Map<String, dynamic> result, StructureTarget target) {
    final raw = result['structureReport'];
    if (raw == null) {
      return null; // Historical reports had no structured payload.
    }
    try {
      return StructureReport.fromMap(Map<String, dynamic>.from(raw as Map));
    } catch (_) {
      return StructureReport(
        target: target,
        tables: const [],
        completed: false,
        issues: const [
          StructureIssue(
            severity: StructureSeverity.unknown,
            kind: StructureIssueKind.incomplete,
            table: '检测结果',
            expected: '受支持的完整结构报告',
            actual: '报告格式不完整或版本不支持',
            impact: '无法判断数据库是否正常',
            suggestion: '重新运行只读检测，保留原报告和数据库',
          )
        ],
      );
    }
  }

  int count(StructureSeverity severity) =>
      issues.where((item) => item.severity == severity).length;
  int get missingTables => issues
      .where((item) => item.kind == StructureIssueKind.missingTable)
      .map((item) => item.table)
      .toSet()
      .length;
  int get matchingTables => completed
      ? tables.where((name) => !issues.any((item) => item.table == name)).length
      : 0;
  bool get hasUnavailable => count(StructureSeverity.unavailable) != 0;
  String get summary => !completed
      ? '检查未完成，不能判断结构是否正常'
      : issues.isEmpty
          ? '只读检测通过，结构匹配'
          : '不可用 ${count(StructureSeverity.unavailable)} 项，'
              '存在风险 ${count(StructureSeverity.risk)} 项，'
              '一般差异 ${count(StructureSeverity.difference)} 项';

  Map<String, Object?> toMap() => {
        'target': target.name,
        'completed': completed,
        'tables': tables.toList(),
        'issues': issues.map((item) => item.toMap()).toList(),
      };

  factory StructureReport.fromMap(Map<String, dynamic> map) => StructureReport(
        target: StructureTarget.values.byName(map['target'] as String),
        tables: (map['tables'] as List).cast<String>(),
        issues: [
          for (final item in map['issues'] as List)
            StructureIssue.fromMap(Map<String, dynamic>.from(item as Map)),
        ],
        completed: map['completed'] as bool,
      );

  Map<String, dynamic> resultMap() => {
        'status': summary,
        'requiredTables': tables.length,
        'normalTables': matchingTables,
        'missingTables': missingTables,
        'structureChanges': 0,
        'errors': issues.map((item) => item.description).toList(),
        'structureReport': toMap(),
        'details': {'readOnly': true, 'structureReport': toMap()},
      };
}

// SQL NULL and an empty-string default have different insert behavior.
String? normalizedStructureDefault(Object? value, {bool sqlExpression = true}) {
  if (value == null) return null;
  var text = value.toString().trim();
  if (sqlExpression) {
    while (text.startsWith('(') && text.endsWith(')')) {
      text = text.substring(1, text.length - 1).trim();
    }
    if (text.toUpperCase() == 'NULL') return null;
  }
  if (text.toUpperCase() == 'CURRENT_TIMESTAMP' ||
      text.toUpperCase() == 'CURRENT_TIMESTAMP()') {
    return 'CURRENT_TIMESTAMP';
  }
  if (sqlExpression &&
      text.length >= 2 &&
      ((text.startsWith("'") && text.endsWith("'")) ||
          (text.startsWith('"') && text.endsWith('"')))) {
    text = text.substring(1, text.length - 1);
  }
  return text;
}

// Historical defaults can contain a doctor's name. Do not publish such values.
String displayedStructureDefault(Object? value) {
  final text = normalizedStructureDefault(value);
  if (text == null) return '无默认值／NULL';
  if (text.isEmpty) return '空字符串默认值';
  if (text == 'CURRENT_TIMESTAMP' || num.tryParse(text) != null) return text;
  return '文本／表达式默认值（内容已隐藏）';
}
