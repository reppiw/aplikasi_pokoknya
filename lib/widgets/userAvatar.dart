import 'dart:convert';
import 'package:flutter/material.dart';
import '../core/theme/app_theme.dart';

class UserAvatar extends StatelessWidget {
  const UserAvatar({
    super.key,
    required this.avatarUrl,
    required this.fallbackText,
    this.size = 72,
    this.backgroundColor = NeoColors.accent,
  });

  final String avatarUrl;
  final String fallbackText;
  final double size;
  final Color backgroundColor;

  @override
  Widget build(BuildContext context) {
    final initial = fallbackText.trim().isEmpty
        ? '?'
        : fallbackText.trim()[0].toUpperCase();

    Widget? imageWidget;
    if (avatarUrl.startsWith('data:image')) {
      final commaIndex = avatarUrl.indexOf(',');
      if (commaIndex != -1) {
        try {
          final bytes = base64Decode(avatarUrl.substring(commaIndex + 1));
          imageWidget = Image.memory(
            bytes,
            fit: BoxFit.cover,
            width: size,
            height: size,
          );
        } catch (_) {
          imageWidget = null;
        }
      }
    } else if (avatarUrl.isNotEmpty) {
      imageWidget = Image.network(
        avatarUrl,
        fit: BoxFit.cover,
        width: size,
        height: size,
        errorBuilder: (_, __, ___) => _buildInitial(initial),
      );
    }

    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: backgroundColor,
        border: NeoBorder.thick,
        boxShadow: NeoShadows.s,
      ),
      alignment: Alignment.center,
      child: imageWidget != null
          ? ClipRect(child: imageWidget)
          : _buildInitial(initial),
    );
  }

  Widget _buildInitial(String initial) {
    return Text(
      initial,
      style: NeoTextStyles.h2.copyWith(
        fontSize: size * 0.42,
        color: NeoColors.white,
      ),
    );
  }
}