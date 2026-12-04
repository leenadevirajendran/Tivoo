import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../config/api_config.dart';
import 'custom_avatar.dart';

/// Full-screen zoomable viewer for any user's profile picture.
class AvatarPhotoViewer extends StatelessWidget {
  final String imageUrl;
  final String displayName;
  final String? username;

  const AvatarPhotoViewer({
    super.key,
    required this.imageUrl,
    required this.displayName,
    this.username,
  });

  static Future<void> show(
    BuildContext context, {
    required String imageUrl,
    required String displayName,
    String? username,
  }) {
    return Navigator.of(context, rootNavigator: true).push(
      PageRouteBuilder<void>(
        opaque: true,
        pageBuilder: (context, animation, secondaryAnimation) =>
            AvatarPhotoViewer(
          imageUrl: imageUrl,
          displayName: displayName,
          username: username,
        ),
        transitionsBuilder: (context, animation, secondaryAnimation, child) =>
            FadeTransition(opacity: animation, child: child),
        transitionDuration: const Duration(milliseconds: 200),
      ),
    );
  }

  Widget _buildFallback() {
    return CustomAvatar(
      radius: 120,
      fallbackText: displayName.isNotEmpty ? displayName : username,
    );
  }

  Widget _buildZoomableImage() {
    final raw = imageUrl.trim();
    if (raw.isEmpty) return _buildFallback();

    final resolved = (raw.startsWith('/media/') ||
            raw.startsWith('/uploads/') ||
            raw.startsWith('/static/'))
        ? ApiConfig.resolveMediaUrl(raw)
        : raw;

    if (resolved.startsWith('http://') || resolved.startsWith('https://')) {
      if (kIsWeb) {
        return Image.network(
          resolved,
          fit: BoxFit.contain,
          errorBuilder: (_, _, _) => _buildFallback(),
        );
      }
      return CachedNetworkImage(
        imageUrl: resolved,
        fit: BoxFit.contain,
        placeholder: (_, _) => const Center(
          child: CircularProgressIndicator(color: Color(0xFFFFC928)),
        ),
        errorWidget: (_, _, _) => _buildFallback(),
      );
    }

    if (resolved.startsWith('assets/')) {
      return Image.asset(
        resolved,
        fit: BoxFit.contain,
        errorBuilder: (_, _, _) => _buildFallback(),
      );
    }

    if (!kIsWeb) {
      return Image.file(
        File(resolved.replaceFirst('file://', '')),
        fit: BoxFit.contain,
        errorBuilder: (_, _, _) => _buildFallback(),
      );
    }

    return _buildFallback();
  }

  @override
  Widget build(BuildContext context) {
    final handle = (username ?? '').trim();
    return Scaffold(
      backgroundColor: const Color(0xFF05040F),
      body: SafeArea(
        child: Stack(
          children: [
            Center(
              child: InteractiveViewer(
                minScale: 0.8,
                maxScale: 4.0,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: _buildZoomableImage(),
                ),
              ),
            ),
            Positioned(
              top: 8,
              left: 12,
              right: 12,
              child: Row(
                children: [
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    style: IconButton.styleFrom(
                      backgroundColor: Colors.black.withValues(alpha: 0.55),
                    ),
                    icon: const Icon(Icons.close_rounded, color: Colors.white),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (displayName.trim().isNotEmpty)
                          Text(
                            displayName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        if (handle.isNotEmpty)
                          Text(
                            handle.startsWith('@') ? handle : '@$handle',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white60,
                              fontSize: 12,
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
