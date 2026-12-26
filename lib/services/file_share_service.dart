// Gene - Dec, 26, 2026: testable platform gateway for native OS file share and JSON document picker
import 'package:flutter/services.dart';

abstract interface class FileShareGateway {
  Future<bool> shareFile({
    required String fileName,
    required String content,
    String mimeType = 'application/json',
    String? subject,
  });

  Future<String?> pickJsonFile();
}

class PlatformFileShareGateway implements FileShareGateway {
  static const MethodChannel _channel = MethodChannel(
    'dev.genexis.activitytimer/platform',
  );

  @override
  Future<bool> shareFile({
    required String fileName,
    required String content,
    String mimeType = 'application/json',
    String? subject,
  }) async {
    try {
      final result = await _channel.invokeMethod<bool>('shareFile', {
        'fileName': fileName,
        'content': content,
        'mimeType': mimeType,
        if (subject != null) 'subject': subject,
      });
      return result ?? false;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<String?> pickJsonFile() async {
    try {
      return await _channel.invokeMethod<String>('pickJsonFile');
    } catch (_) {
      return null;
    }
  }
}

class FileShareService {
  factory FileShareService() => _instance;

  FileShareService._internal();

  static final FileShareService _instance = FileShareService._internal();

  FileShareGateway _gateway = PlatformFileShareGateway();

  void setGatewayForTest(FileShareGateway gateway) {
    _gateway = gateway;
  }

  void resetGateway() {
    _gateway = PlatformFileShareGateway();
  }

  Future<bool> shareFile({
    required String fileName,
    required String content,
    String mimeType = 'application/json',
    String? subject,
  }) => _gateway.shareFile(
    fileName: fileName,
    content: content,
    mimeType: mimeType,
    subject: subject,
  );

  Future<String?> pickJsonFile() => _gateway.pickJsonFile();
}
