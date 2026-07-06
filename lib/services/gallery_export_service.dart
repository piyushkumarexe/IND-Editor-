import 'dart:io';

import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

class GallerySaveResult {
  const GallerySaveResult({
    required this.uri,
    required this.path,
    required this.bytes,
    required this.verified,
  });

  final String uri;
  final String path;
  final int bytes;
  final bool verified;

  factory GallerySaveResult.fromMap(Map<dynamic, dynamic> map) {
    return GallerySaveResult(
      uri: map['uri']?.toString() ?? '',
      path: map['path']?.toString() ?? '',
      bytes: map['bytes'] is int ? map['bytes'] as int : int.tryParse('${map['bytes']}') ?? 0,
      verified: map['verified'] == true,
    );
  }
}

class GalleryExportService {
  static const MethodChannel _channel = MethodChannel('capcut/export_gallery');

  Future<GallerySaveResult> saveVideoToGallery(String sourcePath) async {
    final sourceFile = File(sourcePath);
    if (!await sourceFile.exists()) {
      throw Exception('Export output does not exist: $sourcePath');
    }

    final bytes = await sourceFile.length();
    if (bytes <= 0) {
      throw Exception('Export output is empty: $sourcePath');
    }

    final displayName = 'capcut_${DateFormat('yyyyMMdd_HHmmss').format(DateTime.now())}.mp4';
    final response = await _channel.invokeMethod<Map<dynamic, dynamic>>(
      'saveVideoToGallery',
      {'sourcePath': sourcePath, 'displayName': displayName},
    );

    if (response == null) {
      throw Exception('Android gallery save returned no result.');
    }

    final result = GallerySaveResult.fromMap(response);
    if (!result.verified || result.bytes <= 0) {
      throw Exception('Gallery save verification failed for ${result.path}.');
    }
    return result;
  }
}
