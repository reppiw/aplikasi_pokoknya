import 'dart:convert';
import 'package:flutter/material.dart';

class CleanAvatar extends StatelessWidget {
  const CleanAvatar({
    super.key,
    required this.avatarUrl,
    required this.fallbackText,
    this.radius = 44,
  });

  final String avatarUrl;
  final String fallbackText;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final initial = fallbackText.trim().isEmpty
        ? '?'
        : fallbackText.trim()[0].toUpperCase();

    ImageProvider? imageProvider;

    if (avatarUrl.startsWith('data:image')) {
      final commaIndex = avatarUrl.indexOf(',');
      if (commaIndex != -1) {
        try {
          final bytes = base64Decode(avatarUrl.substring(commaIndex + 1));
          imageProvider = MemoryImage(bytes);
        } catch (_) {
          imageProvider = null;
        }
      }
    } else if (avatarUrl.isNotEmpty) {
      imageProvider = NetworkImage(avatarUrl);
    }

    return CircleAvatar(
      radius: radius,
      backgroundColor: Colors.grey[300],
      backgroundImage: imageProvider,
      child: imageProvider == null
          ? Text(
        initial,
        style: TextStyle(
          fontSize: radius * 0.65,
          fontWeight: FontWeight.w600,
          color: Colors.grey[800],
        ),
      )
          : null,
    );
  }
}