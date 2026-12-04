import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:shorebird_code_push/shorebird_code_push.dart';

import '../app_version.dart';
import '../config.dart';

/// Sends unexpected app errors to the store (wp-admin › تطبيق دكان › أخطاء التطبيق), so problems
/// customers hit show up even when nobody reports them. Lightweight on purpose: each distinct
/// error is sent once per app run, at most 10 per run, and network drop-outs are not reported.
class ErrorReporter {
  ErrorReporter._();

  static final _sent = <String>{};
  static int _count = 0;
  static String? _patch;
  static final _dio = Dio(BaseOptions(
    connectTimeout: const Duration(seconds: 8),
    receiveTimeout: const Duration(seconds: 8),
    headers: {
      'X-Dokan-App': '1',
      'X-Dokan-App-Platform': Platform.isIOS ? 'ios' : 'android',
      if (AppConfig.stagingCookie.isNotEmpty) 'Cookie': AppConfig.stagingCookie,
    },
  ));

  /// Hook Flutter and platform error handlers. Call once, right after ensureInitialized().
  static void install() {
    final previous = FlutterError.onError;
    FlutterError.onError = (details) {
      previous?.call(details);
      report(details.exception, details.stack, fatal: false, where: details.library ?? '');
    };
    PlatformDispatcher.instance.onError = (error, stack) {
      report(error, stack, fatal: true);
      return true;
    };
    unawaited(_readPatch());
  }

  static Future<void> _readPatch() async {
    try {
      final p = await ShorebirdUpdater().readCurrentPatch();
      _patch = p?.number.toString();
    } catch (_) {}
  }

  static bool _ignored(Object error) {
    if (error is DioException) {
      // Weak signal or no internet: not an app bug.
      return error.type != DioExceptionType.badResponse && error.type != DioExceptionType.unknown;
    }
    if (error is SocketException || error is TimeoutException || error is HttpException) return true;
    return false;
  }

  static void report(Object error, StackTrace? stack, {bool fatal = false, String where = ''}) {
    try {
      if (kDebugMode || _ignored(error) || _count >= 10) return;
      final text = error.toString();
      final key = '$text|${stack.toString().split('\n').take(3).join()}';
      if (!_sent.add(key)) return;
      _count++;
      unawaited(_dio
          .post('${AppConfig.appApi}/errors', data: {
            'error': text.length > 400 ? text.substring(0, 400) : text,
            'type': error.runtimeType.toString(),
            'stack': stack.toString().split('\n').take(25).join('\n'),
            'screen': where,
            'fatal': fatal,
            'app': '$kAppCode',
            'patch': _patch ?? '',
            'platform': Platform.isIOS ? 'ios' : 'android',
            'os': Platform.operatingSystemVersion.length > 60
                ? Platform.operatingSystemVersion.substring(0, 60)
                : Platform.operatingSystemVersion,
          })
          .then((_) {}, onError: (_) {}));
    } catch (_) {}
  }
}
