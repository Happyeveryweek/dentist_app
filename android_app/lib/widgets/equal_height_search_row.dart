import 'package:flutter/material.dart';

/// 搜索框和同排操作按最高内容等高，随字体缩放保持上下边缘对齐。
class EqualHeightSearchRow extends StatelessWidget {
  const EqualHeightSearchRow({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => IntrinsicHeight(
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    ),
  );
}
