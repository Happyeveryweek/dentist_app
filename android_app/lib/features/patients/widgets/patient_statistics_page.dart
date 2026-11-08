import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../models/database_models.dart';
import '../../../screens/patient_detail_screen.dart';
import '../../../theme/app_theme.dart';
import '../../../widgets/modern_date_range_picker.dart';
import '../services/patient_statistics.dart';
import 'patient_statistics_distribution_card.dart';
import 'patient_statistics_style.dart';
import 'patient_statistics_trend_card.dart';

class PatientStatisticsPage extends StatefulWidget {
  final Future<List<Patient>> Function() loadPatients;
  const PatientStatisticsPage({super.key, required this.loadPatients});

  @override
  State<PatientStatisticsPage> createState() => _PatientStatisticsPageState();
}

class _PatientStatisticsPageState extends State<PatientStatisticsPage>
    with SingleTickerProviderStateMixin {
  static const _presets = [
    ('all', '全部'),
    ('month', '本月'),
    ('lastMonth', '上个月'),
    ('thisYear', '今年'),
    ('lastYear', '上一年'),
    ('30', '30天'),
    ('90', '90天'),
    ('halfYear', '半年'),
    ('year', '一年'),
  ];
  late final TabController _tabs;
  final _addressKey = GlobalKey();
  final _ageKey = GlobalKey();
  final _genderKey = GlobalKey();
  PatientDistributionKind? _pendingGroup;
  List<Patient> _patients = [];
  bool _loading = true;
  bool _failed = false;
  String? _preset = 'all';
  late DateTime _start;
  late DateTime _end;
  late PatientStatistics _stats;
  late Map<String, List<Patient>> _firstMonths;
  late Map<String, List<Patient>> _visitMonths;

  @override
  void initState() {
    super.initState();
    _tabs = TabController(length: 3, vsync: this)..addListener(_onTabChanged);
    _load();
  }

  @override
  void dispose() {
    _tabs.removeListener(_onTabChanged);
    _tabs.dispose();
    super.dispose();
  }

  void _onTabChanged() {
    if (_tabs.index != 2 || _tabs.indexIsChanging || _pendingGroup == null) {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final group = _pendingGroup;
      _pendingGroup = null;
      final key = switch (group) {
        PatientDistributionKind.address => _addressKey,
        PatientDistributionKind.age => _ageKey,
        PatientDistributionKind.gender => _genderKey,
        null => null,
      };
      final target = key?.currentContext;
      if (target != null) {
        Scrollable.ensureVisible(
          target,
          duration: const Duration(milliseconds: 200),
        );
      }
    });
  }

  void _goDistribution(PatientDistributionKind group) {
    _pendingGroup = group;
    if (_tabs.index == 2) {
      _onTabChanged();
    } else {
      _tabs.animateTo(2);
    }
  }

  Future<void> _load() async {
    if (!_loading && mounted) {
      setState(() {
        _loading = true;
        _failed = false;
      });
    }
    try {
      final patients = await widget.loadPatients();
      if (!mounted) return;
      setState(() {
        _patients = patients;
        _loading = false;
        _failed = false;
        final preset = _preset;
        if (preset != null) {
          _setPreset(preset);
        } else {
          _recalculate();
        }
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          _loading = false;
          _failed = true;
        });
      }
    }
  }

  void _recalculate() {
    _stats = PatientStatistics(_patients, _start, _end);
    _firstMonths = _stats.monthlyFirstVisits;
    _visitMonths = _stats.monthlyVisits;
  }

  void _setPreset(String key) {
    final now = DateTime.now();
    _end = DateTime(now.year, now.month, now.day);
    _start = switch (key) {
      'month' => DateTime(now.year, now.month),
      'lastMonth' => DateTime(now.year, now.month - 1),
      '30' => _end.subtract(const Duration(days: 29)),
      '90' => _end.subtract(const Duration(days: 89)),
      'halfYear' => DateTime(now.year, now.month - 5),
      'year' => DateTime(now.year, now.month - 11),
      'thisYear' => DateTime(now.year),
      'lastYear' => DateTime(now.year - 1),
      _ => PatientStatistics.earliestDate(_patients, now),
    };
    if (key == 'lastMonth') _end = DateTime(now.year, now.month, 0);
    if (key == 'lastYear') _end = DateTime(now.year - 1, 12, 31);
    _preset = key;
    _recalculate();
  }

  Future<void> _customDates() => showPickerSheet<void>(
    context: context,
    builder:
        (_) => ModernDateRangePicker(
          accentColor: PatientStatsStyle.accent,
          initialStartDate: _start,
          initialEndDate: _end,
          firstDate: DateTime(1900),
          lastDate: DateTime(DateTime.now().year + 1, 12, 31),
          onDateRangeSelected: (start, end) {
            if (mounted) {
              setState(() {
                _start = start;
                _end = end;
                _preset = null;
                _recalculate();
              });
            }
          },
        ),
  );

  @override
  Widget build(BuildContext context) => Theme(
    data: AppTheme.patientTheme(Theme.of(context)),
    child: Scaffold(
      backgroundColor: PatientStatsStyle.background,
      appBar: AppBar(
        centerTitle: false,
        backgroundColor: PatientStatsStyle.surface,
        foregroundColor: PatientStatsStyle.ink,
        elevation: 0,
        scrolledUnderElevation: 0,
        leading: Padding(
          padding: const EdgeInsets.fromLTRB(8, 6, 0, 6),
          child: _headerButton(
            Icons.arrow_back_rounded,
            '返回患者管理',
            () => Navigator.maybePop(context),
          ),
        ),
        titleSpacing: 10,
        title: const Text(
          '患者统计',
          style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.fromLTRB(0, 6, 12, 6),
            child: _headerButton(
              Icons.refresh_rounded,
              '刷新统计',
              _loading ? null : _load,
            ),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child:
            _loading
                ? const Center(
                  child: CircularProgressIndicator(
                    color: PatientStatsStyle.accent,
                  ),
                )
                : _failed
                ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text('患者统计加载失败，请重试'),
                      TextButton(onPressed: _load, child: const Text('重新加载')),
                    ],
                  ),
                )
                : Column(
                  children: [
                    _dateControls(),
                    Material(
                      color: PatientStatsStyle.surface,
                      child: TabBar(
                        controller: _tabs,
                        labelColor: PatientStatsStyle.accent,
                        unselectedLabelColor: PatientStatsStyle.muted,
                        labelStyle: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                        unselectedLabelStyle: const TextStyle(fontSize: 12),
                        dividerColor: PatientStatsStyle.border,
                        indicatorColor: PatientStatsStyle.accent,
                        indicatorSize: TabBarIndicatorSize.label,
                        tabs: const [
                          Tab(text: '概览'),
                          Tab(text: '就诊趋势'),
                          Tab(text: '人群分布'),
                        ],
                      ),
                    ),
                    Expanded(
                      child: TabBarView(
                        controller: _tabs,
                        children: [
                          _scrollPage('overview', [
                            _scopeCaption('所选范围内初诊患者'),
                            _metrics(),
                            _trend(false, compact: true),
                            _trend(true, compact: true),
                            const Padding(
                              padding: EdgeInsets.only(bottom: 8),
                              child: Text(
                                '患者画像',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: PatientStatsStyle.muted,
                                ),
                              ),
                            ),
                            PatientStatsCard(
                              child: Column(
                                children: [
                                  _distributionLink(
                                    '地址分布',
                                    Icons.location_on_outlined,
                                    PatientDistributionKind.address,
                                  ),
                                  _distributionLink(
                                    '年龄分布',
                                    Icons.cake_outlined,
                                    PatientDistributionKind.age,
                                  ),
                                  _distributionLink(
                                    '性别分布',
                                    Icons.people_outline_rounded,
                                    PatientDistributionKind.gender,
                                  ),
                                ],
                              ),
                            ),
                          ]),
                          _scrollPage('trends', [
                            _scopeCaption('初诊与复诊分别查看'),
                            _trend(false),
                            _trend(true),
                            const PatientStatsCard(
                              child: Text(
                                '同一患者同月多次就诊只计 1 人。就诊趋势包含以前初诊、当前范围内复诊的患者。',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: PatientStatsStyle.muted,
                                ),
                              ),
                            ),
                          ]),
                          _scrollPage('distribution', [
                            _scopeCaption('所选范围内初诊患者分布'),
                            PatientStatisticsDistributionCard(
                              key: _addressKey,
                              title: '地址分布',
                              kind: PatientDistributionKind.address,
                              groups: _stats.addresses,
                              onGroupTap: _showAddresses,
                            ),
                            PatientStatisticsDistributionCard(
                              key: _ageKey,
                              title: '年龄分布',
                              kind: PatientDistributionKind.age,
                              groups: _stats.ages,
                              onGroupTap:
                                  (label, patients) =>
                                      _showPatients('年龄分布 · $label', patients),
                            ),
                            PatientStatisticsDistributionCard(
                              key: _genderKey,
                              title: '性别分布',
                              kind: PatientDistributionKind.gender,
                              groups: _stats.genders,
                              onGroupTap:
                                  (label, patients) =>
                                      _showPatients('性别分布 · $label', patients),
                            ),
                          ]),
                        ],
                      ),
                    ),
                  ],
                ),
      ),
    ),
  );

  Widget _headerButton(
    IconData icon,
    String tooltip,
    VoidCallback? onPressed,
  ) => IconButton(
    onPressed: onPressed,
    tooltip: tooltip,
    style: IconButton.styleFrom(
      backgroundColor: PatientStatsStyle.background,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(11),
        side: const BorderSide(color: PatientStatsStyle.border),
      ),
    ),
    icon: Icon(icon, size: 20, color: PatientStatsStyle.muted),
  );

  Widget _dateControls() => Material(
    color: PatientStatsStyle.surface,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
      child: Column(
        children: [
          SizedBox(
            width: double.infinity,
            child: OutlinedButton(
              key: const ValueKey('patient-stats-date-range'),
              onPressed: _customDates,
              style: OutlinedButton.styleFrom(
                backgroundColor: PatientStatsStyle.soft.withValues(alpha: .35),
                foregroundColor: PatientStatsStyle.muted,
                side: const BorderSide(color: PatientStatsStyle.border),
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 9),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.calendar_today_outlined,
                    size: 16,
                    color: PatientStatsStyle.accent,
                  ),
                  const SizedBox(width: 7),
                  Expanded(
                    child: Text(
                      '${DateFormat('yyyy.MM.dd').format(_start)} — ${DateFormat('yyyy.MM.dd').format(_end)}',
                      style: const TextStyle(fontSize: 11),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    _preset == 'all'
                        ? '全部时间'
                        : _preset == null
                        ? '自定义'
                        : '日期范围',
                    style: const TextStyle(
                      fontSize: 10,
                      color: PatientStatsStyle.accent,
                    ),
                  ),
                  const Icon(Icons.expand_more, size: 16),
                ],
              ),
            ),
          ),
          SizedBox(
            height: 48,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: _presets.length,
              separatorBuilder: (_, __) => const SizedBox(width: 6),
              itemBuilder: (_, index) {
                final (key, label) = _presets[index];
                return ChoiceChip(
                  label: Text(label),
                  selected: _preset == key,
                  showCheckmark: false,
                  selectedColor: PatientStatsStyle.accent,
                  backgroundColor: PatientStatsStyle.background,
                  side: BorderSide.none,
                  shape: const StadiumBorder(),
                  labelStyle: TextStyle(
                    fontSize: 11,
                    color:
                        _preset == key
                            ? PatientStatsStyle.surface
                            : PatientStatsStyle.muted,
                  ),
                  onSelected: (_) => setState(() => _setPreset(key)),
                );
              },
            ),
          ),
        ],
      ),
    ),
  );

  Widget _scrollPage(String name, List<Widget> children) =>
      SingleChildScrollView(
        key: PageStorageKey('patient-stats-$name'),
        primary: false,
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: children,
        ),
      );

  Widget _scopeCaption(String text) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                text,
                style: const TextStyle(
                  fontSize: 11,
                  color: PatientStatsStyle.muted,
                ),
              ),
            ),
            TextButton(
              onPressed: _showRules,
              style: TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 3),
                minimumSize: const Size(0, 28),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '统计说明',
                    style: TextStyle(
                      fontSize: 11,
                      color: PatientStatsStyle.muted,
                    ),
                  ),
                  SizedBox(width: 3),
                  Icon(
                    Icons.info_outline_rounded,
                    size: 14,
                    color: PatientStatsStyle.muted,
                  ),
                ],
              ),
            ),
          ],
        ),
        if (_stats.invalidVisitDates > 0)
          TextButton(
            onPressed: _showRules,
            child: Text(
              '${_stats.invalidVisitDates} 项历史日期未计入趋势 · 查看说明',
              style: const TextStyle(
                fontSize: 11,
                color: PatientStatsStyle.age,
              ),
            ),
          ),
      ],
    ),
  );

  String _number(num value) => NumberFormat.decimalPattern().format(value);
  String _share(int count) =>
      _stats.firstVisits.isEmpty
          ? '0.0'
          : (count / _stats.firstVisits.length * 100).toStringAsFixed(1);

  Widget _metrics() {
    final males = _stats.genders['男'] ?? <Patient>[];
    final females = _stats.genders['女'] ?? <Patient>[];
    final metrics = [
      PatientStatsMetric(
        key: const ValueKey('patient-stats-total'),
        label: '患者总数',
        value: _number(_stats.firstVisits.length),
        unit: '人',
        note: '当前可见患者',
        color: PatientStatsStyle.accent,
        icon: Icons.people_alt_outlined,
        onTap: () => _showPatients('初诊患者', _stats.firstVisits),
      ),
      PatientStatsMetric(
        label: '平均年龄',
        value: _stats.averageAge?.toStringAsFixed(1) ?? '—',
        unit: '岁',
        note: '按当前范围计算',
        color: PatientStatsStyle.age,
        icon: Icons.cake_outlined,
        onTap: () => _goDistribution(PatientDistributionKind.age),
      ),
      PatientStatsMetric(
        label: '男性患者',
        value: _number(males.length),
        unit: '人',
        note: '占比 ${_share(males.length)}%',
        color: PatientStatsStyle.male,
        icon: Icons.male,
        onTap: () => _showPatients('男性患者', males),
      ),
      PatientStatsMetric(
        label: '女性患者',
        value: _number(females.length),
        unit: '人',
        note: '占比 ${_share(females.length)}%',
        color: PatientStatsStyle.female,
        icon: Icons.female,
        onTap: () => _showPatients('女性患者', females),
      ),
    ];
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final oneColumn = MediaQuery.textScalerOf(context).scale(12) > 16;
          final width =
              oneColumn
                  ? constraints.maxWidth
                  : (constraints.maxWidth - 10) / 2;
          return Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              for (final metric in metrics)
                SizedBox(width: width, child: metric),
            ],
          );
        },
      ),
    );
  }

  Widget _trend(bool returns, {bool compact = false}) =>
      PatientStatisticsTrendCard(
        title: returns ? '月度就诊患者趋势（含复诊）' : '月度初诊患者趋势',
        months: returns ? _visitMonths : _firstMonths,
        includesReturns: returns,
        compact: compact,
        onShowAll: compact ? () => _tabs.animateTo(1) : null,
        onMonthTap:
            (month, patients) => _showPatients(
              '$month · ${returns ? '就诊患者' : '初诊患者'}',
              patients,
            ),
      );

  Widget _distributionLink(
    String label,
    IconData icon,
    PatientDistributionKind kind,
  ) => ListTile(
    dense: true,
    contentPadding: EdgeInsets.zero,
    leading: Icon(icon, size: 18, color: PatientStatsStyle.accent),
    title: Text(label, style: const TextStyle(fontSize: 12)),
    trailing: const Icon(Icons.chevron_right, size: 16),
    onTap: () => _goDistribution(kind),
  );

  Future<void> _showRules() => PatientStatsSheet.show<void>(
    context,
    title: '统计说明',
    subtitle: '沿用患者管理当前统计口径',
    child: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const Text(
          '人数、性别、平均年龄、年龄与地址分布，统计所选日期范围内初诊的患者。',
          style: TextStyle(fontSize: 13),
        ),
        const SizedBox(height: 14),
        const Text(
          '就诊趋势包含初诊与历史复诊。同一患者在同一个月就诊多次，也只计 1 人。',
          style: TextStyle(fontSize: 13),
        ),
        const SizedBox(height: 14),
        const Text(
          '统计当前账号有权查看的全部患者，不受患者列表的搜索与分页影响。',
          style: TextStyle(fontSize: 13),
        ),
        if (_stats.invalidVisitDates > 0)
          Padding(
            padding: const EdgeInsets.only(top: 14),
            child: Text(
              '有 ${_stats.invalidVisitDates} 项历史牙位日期无法解析，未计入就诊趋势；其他有效日期正常统计，原记录未修改。',
              style: const TextStyle(fontSize: 13),
            ),
          ),
      ],
    ),
  );

  Future<void> _showAddresses(String title, List<Patient> patients) async {
    final groups = <String, List<Patient>>{};
    for (final patient in patients) {
      final address = patient.address?.trim();
      groups
          .putIfAbsent(
            address == null || address.isEmpty ? '未填写' : address,
            () => [],
          )
          .add(patient);
    }
    final entries = groups.entries.toList();
    final selected =
        await PatientStatsSheet.show<MapEntry<String, List<Patient>>>(
          context,
          title: '$title · 详细地址',
          subtitle: '${patients.length} 位患者 · 选择地址查看',
          child: Builder(
            builder:
                (sheet) => ListView.builder(
                  itemCount: entries.length,
                  itemBuilder: (_, index) {
                    final entry = entries[index];
                    return ListTile(
                      title: Text(entry.key),
                      subtitle: Text('${entry.value.length} 人'),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => Navigator.pop(sheet, entry),
                    );
                  },
                ),
          ),
        );
    if (mounted && selected != null) {
      await _showPatients(selected.key, selected.value);
    }
  }

  Future<void> _showPatients(String title, List<Patient> patients) async {
    final patient = await PatientStatsSheet.show<Patient>(
      context,
      title: title,
      subtitle: '共 ${patients.length} 人',
      child: Builder(
        builder:
            (sheet) =>
                patients.isEmpty
                    ? const Center(child: Text('暂无患者'))
                    : ListView.builder(
                      itemCount: patients.length,
                      itemBuilder:
                          (_, i) => ListTile(
                            title: Text(patients[i].name),
                            subtitle: Text(
                              '病历号 ${patients[i].medicalRecordNumber ?? '未填写'} · ${patients[i].gender} · ${patients[i].age} 岁',
                            ),
                            trailing: const Icon(Icons.chevron_right),
                            onTap: () => Navigator.pop(sheet, patients[i]),
                          ),
                    ),
      ),
    );
    if (!mounted || patient == null) return;
    final changed = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => PatientDetailScreen(patient: patient)),
    );
    if (changed == true && mounted) await _load();
  }
}
