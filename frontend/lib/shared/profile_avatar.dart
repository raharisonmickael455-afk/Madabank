import 'dart:typed_data';

import 'package:flutter/material.dart';

class ProfileAvatar extends StatelessWidget {
  const ProfileAvatar({
    super.key,
    this.avatarUrl,
    this.previewBytes,
    this.name,
    this.radius = 42,
  });

  final String? avatarUrl;
  final Uint8List? previewBytes;
  final String? name;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final fallbackName = (name ?? '').trim();
    final fallback = fallbackName.isEmpty
        ? const Icon(Icons.person)
        : Text(
            fallbackName.characters.first.toUpperCase(),
            style: TextStyle(
              fontWeight: FontWeight.w800,
              fontSize: radius * 0.72,
            ),
          );

    ImageProvider<Object>? image;
    if (previewBytes != null) {
      image = MemoryImage(previewBytes!);
    } else if (avatarUrl != null && avatarUrl!.isNotEmpty) {
      final uri = Uri.tryParse(avatarUrl!);
      if (uri != null) {
        image = ResizeImage.resizeIfNeeded(
          (radius * 3).round(),
          (radius * 3).round(),
          NetworkImage(uri.toString()),
        );
      }
    }

    return CircleAvatar(
      radius: radius,
      backgroundColor: Theme.of(context).colorScheme.primaryContainer,
      foregroundColor: Theme.of(context).colorScheme.onPrimaryContainer,
      backgroundImage: image,
      child: image == null ? fallback : null,
    );
  }
}
