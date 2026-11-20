import 'package:fd_core/fd_core.dart';
import 'package:flutter/services.dart';

/// §9.3 `fd/saf` channel wrapper.
class SafChannel {
  static const MethodChannel _channel = MethodChannel('fd/saf');

  static Future<Map<String, String>?> pickTree() async {
    final result = await _invoke<Map<dynamic, dynamic>>('pickTree');
    if (result == null) return null;
    return {
      'uri': '${result['uri']}',
      'label': '${result['label']}',
    };
  }

  static Future<bool> hasPermission(String treeUri) async =>
      await _invoke<bool>('hasPermission', treeUri) ?? false;

  static Future<List<Map<String, dynamic>>> childDocs(
    String parentDocUri,
  ) async {
    final result = await _invoke<List<dynamic>>('childDocs', parentDocUri);
    return (result ?? const [])
        .whereType<Map<dynamic, dynamic>>()
        .map((entry) => Map<String, dynamic>.from(entry))
        .toList();
  }

  static Future<String> createDir(String parentDocUri, String name) async =>
      await _invoke<String>('createDir', {'parent': parentDocUri, 'name': name}) ??
      (throw const FdError(FdErrorCode.FILE_WRITE_FAILED));

  static Future<Map<String, dynamic>> createFile(
    String parentDocUri,
    String name,
  ) async {
    final result =
        await _invoke<Map<dynamic, dynamic>>('createFile', {
      'parent': parentDocUri,
      'name': name,
    });
    if (result == null) throw const FdError(FdErrorCode.FILE_WRITE_FAILED);
    return Map<String, dynamic>.from(result);
  }

  static Future<int> openWrite(String docUri) async =>
      await _invoke<int>('openWrite', docUri) ??
      (throw const FdError(FdErrorCode.FILE_WRITE_FAILED));

  static Future<void> write(int handle, Uint8List bytes) async {
    await _invoke<void>('write', {'handle': handle, 'bytes': bytes});
  }

  static Future<void> closeWrite(int handle) async {
    await _invoke<void>('closeWrite', handle);
  }

  static Future<String> sha256(String docUri) async =>
      await _invoke<String>('sha256', docUri) ??
      (throw const FdError(FdErrorCode.FILE_WRITE_FAILED));

  static Future<Map<String, dynamic>> rename(
    String docUri,
    String newName,
  ) async {
    final result =
        await _invoke<Map<dynamic, dynamic>>('rename', {
      'uri': docUri,
      'name': newName,
    });
    if (result == null) throw const FdError(FdErrorCode.FILE_WRITE_FAILED);
    return Map<String, dynamic>.from(result);
  }

  static Future<void> delete(String docUri) async {
    await _invoke<void>('delete', docUri);
  }

  static Future<int?> freeBytes(String treeUri) async =>
      await _invoke<int>('freeBytes', treeUri);

  /// §17.5: pick a source folder without a persistable grant.
  static Future<Map<String, String>?> pickSourceTree() async {
    final result = await _invoke<Map<dynamic, dynamic>>('pickSourceTree');
    if (result == null) return null;
    return {
      'uri': '${result['uri']}',
      'label': '${result['label']}',
    };
  }

  /// §17.5: pick one or more documents to send.
  static Future<List<Map<String, dynamic>>?> pickFiles() async {
    final result = await _invoke<List<dynamic>>('pickFiles');
    if (result == null) return null;
    return result
        .whereType<Map<dynamic, dynamic>>()
        .map((entry) => Map<String, dynamic>.from(entry))
        .toList();
  }

  static Future<Map<String, dynamic>?> queryDoc(String docUri) async {
    final result = await _invoke<Map<dynamic, dynamic>>('queryDoc', docUri);
    return result == null ? null : Map<String, dynamic>.from(result);
  }

  static Future<int> openRead(String docUri) async =>
      await _invoke<int>('openRead', docUri) ??
      (throw const FdError(FdErrorCode.FILE_READ_FAILED));

  static Future<Uint8List> read(int handle, int max) async =>
      await _invoke<Uint8List>('read', {'handle': handle, 'max': max}) ??
      Uint8List(0);

  static Future<void> closeRead(int handle) async {
    await _invoke<void>('closeRead', handle);
  }

  static Future<void> openAppSettings() async {
    await _invoke<void>('openAppSettings');
  }

  static Future<T?> _invoke<T>(String method, [dynamic arguments]) async {
    try {
      return await _channel.invokeMethod<T>(method, arguments);
    } on PlatformException catch (error) {
      throw FdError(
        fdErrorCodeFromName(error.code) ?? FdErrorCode.FILE_WRITE_FAILED,
        error.message,
      );
    }
  }
}
