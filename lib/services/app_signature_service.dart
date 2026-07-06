import 'package:flutter/services.dart';

class AppSignatureInfo {
  const AppSignatureInfo({
    required this.packageName,
    required this.sha1,
    required this.sha256,
    required this.subject,
    required this.versionName,
    required this.versionCode,
  });

  final String packageName;
  final String sha1;
  final String sha256;
  final String subject;
  final String versionName;
  final int versionCode;

  factory AppSignatureInfo.fromMap(Map<dynamic, dynamic> map) {
    return AppSignatureInfo(
      packageName: map['packageName']?.toString() ?? 'unknown',
      sha1: map['sha1']?.toString() ?? 'unknown',
      sha256: map['sha256']?.toString() ?? 'unknown',
      subject: map['subject']?.toString() ?? 'unknown',
      versionName: map['versionName']?.toString() ?? 'unknown',
      versionCode: map['versionCode'] is int
          ? map['versionCode'] as int
          : int.tryParse('${map['versionCode']}') ?? 0,
    );
  }

  String toDiagnosticText() {
    return 'Package: $packageName\n'
        'Version: $versionName+$versionCode\n'
        'SHA-1: $sha1\n'
        'SHA-256: $sha256\n'
        'Subject: $subject';
  }
}

class AppSignatureService {
  static const MethodChannel _channel = MethodChannel('capcut/app_info');

  Future<AppSignatureInfo?> getSignatureInfo() async {
    try {
      final result = await _channel.invokeMethod<Map<dynamic, dynamic>>(
        'getSignatureInfo',
      );
      if (result == null) return null;
      return AppSignatureInfo.fromMap(result);
    } catch (_) {
      return null;
    }
  }
}
