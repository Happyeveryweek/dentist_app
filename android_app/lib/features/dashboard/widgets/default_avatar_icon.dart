import 'package:flutter/material.dart';

/// 默认头像：用户未设置头像时显示登录页的牙宝形象。
class DefaultAvatarIcon extends StatelessWidget {
  const DefaultAvatarIcon({super.key});

  static const asset = 'assets/images/ai_clay_tooth.webp';

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(14),
      child: Image.asset(
        asset,
        fit: BoxFit.contain,
        errorBuilder:
            (context, error, stackTrace) => const Icon(
              Icons.person_rounded,
              color: Colors.blueGrey,
              size: 28,
            ),
      ),
    );
  }
}
