import 'package:flutter/material.dart';

import '../../../widgets/brand/brand_color_icon.dart';
import '../../../widgets/brand/brand_module_icon.dart';

class PatientAppBarTitle extends StatelessWidget {
  const PatientAppBarTitle({Key? key}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return const Row(
      children: [
        BrandModuleIcon.header(kind: BrandColorIconKind.patient),
        SizedBox(width: 12),
        Text(
          '患者管理',
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 20),
        ),
      ],
    );
  }
}
