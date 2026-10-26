import 'package:flutter/material.dart';
import 'package:dentist_app_windows/theme/theme_context_extensions.dart';

import '../../../widgets/loading_indicator.dart';

class PatientDetailScaffold extends StatelessWidget {
  final String patientName;
  final bool isLoading;
  final TabController tabController;
  final VoidCallback onBack;
  final VoidCallback? onEditPatient;
  final List<Widget> tabViews;
  final Widget? profileHeader;

  const PatientDetailScaffold({
    Key? key,
    required this.patientName,
    required this.isLoading,
    required this.tabController,
    required this.onBack,
    required this.onEditPatient,
    required this.tabViews,
    this.profileHeader,
  }) : super(key: key);

  static const _tabLabels = [
    '基本信息',
    '患者病历',
    '患者材料',
    '预约记录',
    '收费记录',
  ];

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Scaffold(
      backgroundColor: tokens.pageBackground,
      appBar: AppBar(
        leading: Padding(
          padding: const EdgeInsets.only(left: 8),
          child: IconButton(
            icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 18),
            onPressed: onBack,
            style: IconButton.styleFrom(
              backgroundColor: tokens.inputBackground,
              side: BorderSide(color: tokens.border),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(11),
              ),
            ),
          ),
        ),
        title: Text(
          patientName,
          style: const TextStyle(
            fontWeight: FontWeight.w700,
            fontSize: 18,
          ),
        ),
        backgroundColor: tokens.cardBackground,
        foregroundColor: context.colors.onSurface,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        actions: [
          Container(
            margin: const EdgeInsets.only(right: 12),
            decoration: BoxDecoration(
              color: tokens.primaryAccent.withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: tokens.primaryAccent.withValues(alpha: 0.30),
              ),
            ),
            child: IconButton(
              icon: Icon(
                Icons.edit_rounded,
                color: tokens.primaryAccent,
                size: 20,
              ),
              tooltip: '编辑患者',
              onPressed: onEditPatient,
            ),
          ),
        ],
      ),
      body: isLoading
          ? const LoadingIndicator()
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (profileHeader != null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                    child: profileHeader!,
                  ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
                  child: _SegmentedTabs(
                    controller: tabController,
                    labels: _tabLabels,
                  ),
                ),
                Expanded(
                  child: TabBarView(
                    controller: tabController,
                    children: tabViews,
                  ),
                ),
              ],
            ),
    );
  }
}

class _SegmentedTabs extends StatelessWidget {
  final TabController controller;
  final List<String> labels;

  const _SegmentedTabs({
    required this.controller,
    required this.labels,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        return Container(
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            color: tokens.mutedBackground,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            children: [
              for (var i = 0; i < labels.length; i++) ...[
                if (i > 0) const SizedBox(width: 4),
                Expanded(
                  child: Material(
                    color: Colors.transparent,
                    child: InkWell(
                      onTap: () => controller.animateTo(i),
                      borderRadius: BorderRadius.circular(9),
                      mouseCursor: SystemMouseCursors.click,
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 160),
                        padding: const EdgeInsets.symmetric(vertical: 9),
                        decoration: BoxDecoration(
                          color: controller.index == i
                              ? tokens.cardBackground
                              : Colors.transparent,
                          borderRadius: BorderRadius.circular(9),
                          boxShadow: controller.index == i
                              ? [
                                  BoxShadow(
                                    color:
                                        tokens.shadow.withValues(alpha: 0.08),
                                    blurRadius: 8,
                                    offset: const Offset(0, 2),
                                  ),
                                ]
                              : null,
                        ),
                        alignment: Alignment.center,
                        child: Text(
                          labels[i],
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: controller.index == i
                                ? tokens.primaryAccent
                                : tokens.textMuted,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}
