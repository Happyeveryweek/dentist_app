import 'package:dentist_app/utils/refresh_with_sync.dart';
import 'package:dentist_app/services/data_sync/write_entry_guard.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../models/material.dart';
import '../../../providers/material_provider.dart';
import '../../../theme/app_theme.dart';
import '../../../widgets/equal_height_search_row.dart';
import '../../../widgets/toast_manager.dart';
import '../services/material_catalog.dart';
import '../widgets/material_detail_sheet.dart';
import '../widgets/material_form_sheet.dart';
import '../widgets/material_type_filter_menu.dart';
import '../widgets/material_list_card.dart';
import '../widgets/material_statistics_dialog.dart';

class MaterialsScreen extends StatefulWidget {
  const MaterialsScreen({super.key});

  @override
  State<MaterialsScreen> createState() => _MaterialsScreenState();
}

class _MaterialsScreenState extends State<MaterialsScreen> {
  final TextEditingController _searchController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  List<DentalMaterial> _materials = [];
  MaterialListQuery _query = filterMaterials(
    materials: [],
    selectedType: '全部',
    searchQuery: '',
  );
  String _selectedType = '全部';
  String _searchQuery = '';
  bool _isLoading = false;
  bool _hasError = false;
  String _errorMessage = '';

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
    _loadData();
  }

  @override
  void dispose() {
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scrollController.hasClients || !_query.hasMore || _isLoading) {
      return;
    }
    final position = _scrollController.position;
    if (position.pixels >= position.maxScrollExtent - 24) {
      _loadMore();
    }
  }

  void _loadMore() {
    if (!_query.hasMore) return;
    setState(() {
      _query = loadMoreMaterials(_query);
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _onScroll());
  }

  Future<void> _loadData({
    bool showLoading = true,
    bool forceRefresh = false,
  }) async {
    if (!mounted) return;
    setState(() {
      if (showLoading) _isLoading = true;
      _hasError = false;
      _errorMessage = '';
    });

    try {
      final provider = context.read<MaterialProvider>();
      final ready = await provider.ensureReady();
      if (!ready) {
        throw Exception('数据库未初始化');
      }
      final materials = await provider.getAllMaterials(
        forceRefresh: forceRefresh,
      );
      if (!mounted) return;
      setState(() {
        _materials = materials;
        _isLoading = false;
      });
      _applyFilter(resetPage: false);
      WidgetsBinding.instance.addPostFrameCallback((_) => _onScroll());
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _hasError = true;
        _errorMessage = '加载材料数据失败: $error';
        _isLoading = false;
      });
    }
  }

  void _applyFilter({required bool resetPage}) {
    setState(() {
      _query = filterMaterials(
        materials: _materials,
        selectedType: _selectedType,
        searchQuery: _searchQuery,
        currentPage: _query.currentPage,
        resetPage: resetPage,
      );
    });
    if (!resetPage) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollController.hasClients) return;
      if (_scrollController.offset != 0) {
        _scrollController.jumpTo(0);
      }
    });
  }

  Future<void> _refresh() async {
    await _loadData(showLoading: false, forceRefresh: true);
    if (!mounted) return;
    SuccessToastManager.show(context, message: '刷新成功');
  }

  Future<void> _showTypeFilter() async {
    final selected = await showMaterialTypeFilter(
      context: context,
      value: _selectedType,
      items: materialTypeOptions,
    );
    if (selected == null || !mounted) return;
    setState(() => _selectedType = selected);
    _applyFilter(resetPage: true);
  }

  Future<bool> _openForm(DentalMaterial? material) {
    return Navigator.of(context)
        .push<bool>(
          MaterialPageRoute<bool>(
            builder: (context) => MaterialFormPage(material: material),
          ),
        )
        .then((saved) => saved == true);
  }

  Future<void> _showForm({DentalMaterial? material}) async {
    final saved = await _openForm(material);
    if (!saved || !mounted) return;
    await _loadData(showLoading: false, forceRefresh: true);
    if (!mounted || _hasError) return;
    SuccessToastManager.show(
      context,
      message: material == null ? '材料添加成功' : '材料更新成功',
    );
  }

  Future<void> _showDetail(DentalMaterial material) async {
    final outcome = await Navigator.of(context).push<MaterialDetailOutcome>(
      MaterialPageRoute<MaterialDetailOutcome>(
        builder:
            (context) => MaterialDetailPage(
              material: material,
              onEdit: () => _openForm(material),
              onDelete: () => _deleteMaterial(material),
            ),
      ),
    );
    if (!mounted || outcome == null) return;
    await _loadData(showLoading: false, forceRefresh: true);
    if (!mounted || _hasError) return;
    if (outcome == MaterialDetailOutcome.deleted) {
      DeleteSuccessToastManager.show(context, message: '材料删除成功');
      return;
    }
    SuccessToastManager.show(context, message: '材料更新成功');
  }

  Future<void> _deleteFromList(DentalMaterial material) async {
    final confirmed = await confirmDeleteMaterial(context, material);
    if (!confirmed || !mounted) return;
    final deleted = await _deleteMaterial(material);
    if (!deleted || !mounted) return;
    await _loadData(showLoading: false, forceRefresh: true);
    if (!mounted || _hasError) return;
    DeleteSuccessToastManager.show(context, message: '材料删除成功');
  }

  Future<bool> _deleteMaterial(DentalMaterial material) async {
    if (!allowWriteEntry(context)) return false;
    final materialId = material.id;
    if (materialId == null) {
      SuccessToastManager.showError(context, message: '无法删除无 ID 的材料');
      return false;
    }

    try {
      final count = await context.read<MaterialProvider>().deleteMaterial(
        materialId,
      );
      if (!mounted) return false;
      if (count <= 0) {
        SuccessToastManager.showError(context, message: '删除失败');
        return false;
      }
      return true;
    } catch (error) {
      if (!mounted) return false;
      SuccessToastManager.showError(context, message: '删除失败: $error');
      return false;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.backgroundColor,
      floatingActionButton: FloatingActionButton(
        onPressed: () => _showForm(),
        backgroundColor: const Color(0xFFD97706),
        heroTag: 'materials_add_button',
        child: const Icon(Icons.add, color: Colors.white),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: EqualHeightSearchRow(
              children: [
                Expanded(
                  child: TextField(
                    controller: _searchController,
                    textInputAction: TextInputAction.search,
                    decoration: InputDecoration(
                      hintText: '输入材料名称、编码、供应商或描述',
                      prefixIcon: Icon(
                        Icons.search_rounded,
                        color: Colors.grey.shade400,
                      ),
                      suffixIcon:
                          _searchQuery.isEmpty
                              ? null
                              : IconButton(
                                tooltip: '清除',
                                onPressed: () {
                                  _searchController.clear();
                                  setState(() => _searchQuery = '');
                                  _applyFilter(resetPage: true);
                                },
                                icon: const Icon(Icons.clear),
                              ),
                      filled: true,
                      fillColor: Colors.white,
                      isDense: true,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    onChanged: (value) {
                      setState(() => _searchQuery = value);
                      _applyFilter(resetPage: true);
                    },
                  ),
                ),
                const SizedBox(width: 8),
                Tooltip(
                  message: '材料统计',
                  child: Material(
                    color: const Color(0xFFD97706).withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(
                      AppTheme.smallBorderRadius,
                    ),
                    child: InkWell(
                      onTap: () => _showMaterialsStatistics(),
                      borderRadius: BorderRadius.circular(
                        AppTheme.smallBorderRadius,
                      ),
                      child: Container(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(
                            AppTheme.smallBorderRadius,
                          ),
                          border: Border.all(
                            color: const Color(
                              0xFFD97706,
                            ).withValues(alpha: 0.25),
                          ),
                        ),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.bar_chart_rounded,
                              size: 18,
                              color: AppTheme.primaryColor,
                            ),
                            SizedBox(width: 4),
                            Text(
                              '统计',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: AppTheme.primaryColor,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Material(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: _showTypeFilter,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 12,
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.category_rounded,
                        color: AppTheme.primaryColor,
                        size: 20,
                      ),
                      const SizedBox(width: 8),
                      const Text(
                        '类型',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          _selectedType,
                          textAlign: TextAlign.right,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 14),
                        ),
                      ),
                      const Icon(Icons.arrow_drop_down),
                    ],
                  ),
                ),
              ),
            ),
          ),
          Expanded(
            child:
                _isLoading
                    ? const Center(child: CircularProgressIndicator())
                    : RefreshIndicator(
                      onRefresh: () => refreshWithSync(context, _refresh),
                      child: _buildBody(),
                    ),
          ),
        ],
      ),
    );
  }

  Future<void> _showMaterialsStatistics() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder:
            (_) => MaterialStatisticsDialog(
              materials: List<DentalMaterial>.from(_query.filtered),
              filterLabel: _selectedType,
            ),
      ),
    );
  }

  Widget _buildListSummary() {
    final searching = _searchQuery.isNotEmpty;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      color: Colors.grey[50],
      child: Row(
        children: [
          Text(
            searching ? '搜索结果: ${_query.total} 条' : '共 ${_query.total} 条记录',
            style: TextStyle(color: Colors.grey[600], fontSize: 13),
          ),
          const Spacer(),
          Text(
            '第${_query.currentPage}页 | 已显示 ${_query.displayed.length} 条',
            style: TextStyle(color: Colors.grey[600], fontSize: 13),
          ),
        ],
      ),
    );
  }

  Widget _buildBody() {
    if (_hasError && _errorMessage.isNotEmpty) {
      return _scrollableMessage(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(
              Icons.error_outline,
              size: 64,
              color: AppTheme.errorColor,
            ),
            const SizedBox(height: 16),
            const Text(
              '加载失败',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w600,
                color: AppTheme.errorColor,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              _errorMessage,
              textAlign: TextAlign.center,
              style: const TextStyle(color: AppTheme.secondaryText),
            ),
            const SizedBox(height: 16),
            ElevatedButton(onPressed: _loadData, child: const Text('重试')),
          ],
        ),
      );
    }
    if (_query.filtered.isEmpty) {
      final searching = _searchQuery.isNotEmpty;
      return _scrollableMessage(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              searching ? Icons.search_off : Icons.inventory_outlined,
              size: 64,
              color: AppTheme.lightText,
            ),
            const SizedBox(height: 16),
            Text(
              searching ? '未找到匹配的材料' : '暂无材料数据',
              style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w600,
                color: AppTheme.secondaryText,
              ),
            ),
            if (!searching) ...[
              const SizedBox(height: 8),
              const Text(
                '点击右下角添加材料',
                style: TextStyle(color: AppTheme.secondaryText),
              ),
            ],
          ],
        ),
      );
    }

    return Column(
      children: [
        _buildListSummary(),
        Expanded(
          child: ListView.builder(
            controller: _scrollController,
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            itemCount: _query.displayed.length + (_query.hasMore ? 1 : 0),
            itemBuilder: (context, index) {
              if (index == _query.displayed.length) {
                return Padding(
                  padding: const EdgeInsets.all(16),
                  child: Center(
                    child: Text(
                      '已显示 ${_query.displayed.length} / ${_query.total} 条，向下滚动加载更多',
                      style: TextStyle(fontSize: 12, color: Colors.grey[600]),
                    ),
                  ),
                );
              }
              final material = _query.displayed[index];
              return MaterialListCard(
                material: material,
                onOpen: () => _showDetail(material),
                onEdit: () => _showForm(material: material),
                onDelete: () => _deleteFromList(material),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _scrollableMessage({required Widget child}) {
    return LayoutBuilder(
      builder: (context, constraints) {
        return ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          children: [
            SizedBox(
              height: constraints.maxHeight,
              child: Padding(padding: const EdgeInsets.all(24), child: child),
            ),
          ],
        );
      },
    );
  }
}
