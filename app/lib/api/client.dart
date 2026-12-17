import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../brand.dart';
import '../config.dart';
import '../l10n/lang.dart';

/// Error shown to the customer. [message] is already Arabic.
class ApiError implements Exception {
  ApiError(this.message, {this.code, this.status});
  final String message;
  final String? code;
  final int? status;
  @override
  String toString() => message;
}

/// Holds the customer token, Store API cart token and nonce, and the shared Dio instance.
class ApiClient {
  ApiClient._(this.dio, this._secure, this._prefs);

  final Dio dio;
  final FlutterSecureStorage _secure;
  final SharedPreferences _prefs;

  String? authToken;
  String? cartToken;
  String? nonce;

  static const _kAuth = 'auth_token';
  static const _kCart = 'cart_token';
  static const _kNonce = 'store_nonce';

  static Future<ApiClient> create() async {
    const secure = FlutterSecureStorage(
      aOptions: AndroidOptions(encryptedSharedPreferences: true),
    );
    final prefs = await SharedPreferences.getInstance();
    final dio = Dio(BaseOptions(
      connectTimeout: const Duration(seconds: 15),
      receiveTimeout: const Duration(seconds: 30),
      headers: {'Accept': 'application/json'},
      validateStatus: (s) => s != null && s < 500,
    ));
    final client = ApiClient._(dio, secure, prefs);
    // Never let a slow or stuck Keychain hold the app on a blank screen.
    try {
      client.authToken = await secure.read(key: _kAuth).timeout(const Duration(seconds: 3));
    } catch (_) {
      client.authToken = null;
    }
    client.cartToken = prefs.getString(_kCart);
    client.nonce = prefs.getString(_kNonce);
    dio.interceptors.add(InterceptorsWrapper(
      onRequest: (options, handler) {
        options.headers['X-Dokan-App'] = '1';
        options.headers['X-Dokan-App-Platform'] = Platform.isIOS ? 'ios' : 'android';
        options.headers['Accept-Language'] = AppLang.code;
        // Store content (Polylang) and the app plugin both follow `lang`.
        options.queryParameters = {...options.queryParameters, 'lang': AppLang.code};
        if (AppConfig.stagingCookie.isNotEmpty) {
          options.headers['Cookie'] = 'dk_stg=${AppConfig.stagingCookie}';
        }
        // Product / category lists and the store config are the same for everyone: they go out
        // with no login or cart token, so the store's server can answer them from its cache.
        final catalogue = options.method == 'GET' &&
            (options.path.contains('/wc/store/v1/products') || options.path.endsWith('/${Brand.apiNamespace}/config'));
        if (catalogue) {
          handler.next(options);
          return;
        }
        final t = client.authToken;
        if (t != null) {
          options.headers['Authorization'] = 'Bearer $t';
          options.headers['X-Dokan-App-Token'] = t;
        }
        if (options.path.startsWith(AppConfig.storeApi) ||
            options.path.contains('/${Brand.apiNamespace}/orders/')) {
          if (client.cartToken != null) options.headers['Cart-Token'] = client.cartToken;
          if (client.nonce != null) options.headers['Nonce'] = client.nonce;
        }
        handler.next(options);
      },
      onResponse: (response, handler) {
        final ct = response.headers.value('cart-token');
        if (ct != null && ct.isNotEmpty && ct != client.cartToken) {
          client.cartToken = ct;
          prefs.setString(_kCart, ct);
        }
        final n = response.headers.value('nonce');
        if (n != null && n.isNotEmpty && n != client.nonce) {
          client.nonce = n;
          prefs.setString(_kNonce, n);
        }
        handler.next(response);
      },
    ));
    return client;
  }

  Future<void> setAuthToken(String? token) async {
    authToken = token;
    if (token == null) {
      await _secure.delete(key: _kAuth);
    } else {
      await _secure.write(key: _kAuth, value: token);
    }
  }

  /// A new cart session (used after logout so the next customer starts clean).
  Future<void> resetCart() async {
    cartToken = null;
    nonce = null;
    await _prefs.remove(_kCart);
    await _prefs.remove(_kNonce);
  }

  Future<dynamic> get(String url, {Map<String, dynamic>? query}) async {
    final (data, _) = await _cachedGet(url, query, paged: false);
    return data;
  }

  /// Catalogue reads: memory (3 min) → at app start, what the phone saved last time (shown at
  /// once, refreshed quietly) → network → on a failed network, whatever was saved.
  Future<(dynamic, int)> _cachedGet(String url, Map<String, dynamic>? query, {required bool paged}) async {
    final key = _cacheKey(url, query);
    final hit = key == null ? null : _cache[key];
    if (hit != null && hit.fresh) return (hit.data, hit.pages);
    if (key != null && hit == null && _startup) {
      final disk = await _disk.read(key);
      if (disk != null) {
        _cache[key] = _Cached(disk.$1, disk.$2, DateTime.now().add(const Duration(seconds: 20)));
        unawaited(_fetch(url, query, key).catchError((_) => (null, 1)));
        return disk;
      }
    }
    try {
      return await _fetch(url, query, key);
    } on ApiError {
      // No connection or a hiccup: show what we had rather than an error.
      if (hit != null) return (hit.data, hit.pages);
      if (key != null) {
        final disk = await _disk.read(key);
        if (disk != null) return disk;
      }
      rethrow;
    }
  }

  Future<(dynamic, int)> _fetch(String url, Map<String, dynamic>? query, String? key) async {
    late Response res;
    final data = await _send(() async {
      res = await dio.get(url, queryParameters: query);
      return res;
    });
    final pages = int.tryParse(res.headers.value('x-wp-totalpages') ?? '') ?? 1;
    if (key != null) {
      _remember(key, data, pages);
      unawaited(_disk.write(key, data, pages));
    }
    return (data, pages);
  }

  /// The first moments after launch, when saved catalogue data is shown straight away.
  final _born = DateTime.now();
  bool get _startup => DateTime.now().difference(_born) < const Duration(seconds: 45);
  final _disk = _DiskCache();

  // ---- Short in-memory cache of public catalogue reads (product lists, categories, config) ----
  // Going back to a page, or opening one seen a moment ago, is instant; prices and stock are
  // re-read after [_ttl]. The cart, checkout, orders and account are never cached.
  static const _ttl = Duration(minutes: 3);
  final _cache = <String, _Cached>{};

  String? _cacheKey(String url, Map<String, dynamic>? query) {
    final public = url.contains('/wc/store/v1/products') || url.endsWith('/${Brand.apiNamespace}/config');
    if (!public) return null;
    final q = (query ?? const {}).entries.map((e) => '${e.key}=${e.value}').toList()..sort();
    return '${AppLang.code}|$url?${q.join('&')}';
  }

  void _remember(String key, dynamic data, int pages) {
    if (_cache.length > 200) _cache.remove(_cache.keys.first);
    _cache[key] = _Cached(data, pages, DateTime.now().add(_ttl));
  }

  /// Forget cached catalogue reads (e.g. after an order changes stock).
  void clearCatalogCache() {
    _cache.clear();
    unawaited(_disk.clear());
  }

  Future<dynamic> post(String url, {Object? body, Map<String, String>? headers, Duration? timeout}) => _send(() => dio.post(
        url,
        data: body ?? const {},
        options: (headers == null && timeout == null) ? null : Options(headers: headers, receiveTimeout: timeout),
      ));

  Future<dynamic> patch(String url, {Object? body}) =>
      _send(() => dio.patch(url, data: body ?? const {}));

  Future<dynamic> delete(String url, {Object? body}) =>
      _send(() => dio.delete(url, data: body));

  /// GET that also returns the X-WP-TotalPages header (for paging product lists).
  Future<(dynamic, int)> getPaged(String url, {Map<String, dynamic>? query}) =>
      _cachedGet(url, query, paged: true);

  /// Called when the store rejects the saved login (expired, or signed out on another phone),
  /// so the app shows the customer as signed out instead of quietly continuing as a guest.
  void Function()? onSignedOut;

  Future<dynamic> _send(Future<Response> Function() call, {bool retried = false}) async {
    Response res;
    try {
      res = await call();
    } on DioException catch (e) {
      if (e.response != null) {
        res = e.response!;
      } else {
        throw ApiError(AppLang.t('تأكد من اتصالك بالإنترنت وحاول مرة ثانية', 'Check your internet connection and try again'));
      }
    }
    final status = res.statusCode ?? 0;
    if (status >= 200 && status < 300) return res.data;
    final data = res.data;
    String msg = AppLang.t('صار خطأ، حاول مرة ثانية', 'Something went wrong, please try again');
    String? code;
    if (data is Map) {
      code = data['code']?.toString();
      final m = data['message']?.toString();
      if (m != null && m.isNotEmpty) msg = _stripTags(m);
    }
    // An old cart nonce (app left in the background for a day): the error carries a fresh
    // one, which the interceptor has already saved, so try once more.
    if (!retried && (code == 'woocommerce_rest_invalid_nonce' || code == 'woocommerce_rest_missing_nonce')) {
      return _send(call, retried: true);
    }
    if ((status == 401 || code == 'dokan_app_invalid_token') && authToken != null) {
      await setAuthToken(null);
      onSignedOut?.call();
    }
    throw ApiError(msg, code: code, status: status);
  }

  static String _stripTags(String s) => s.replaceAll(RegExp(r'<[^>]*>'), '').trim();
}

class _Cached {
  _Cached(this.data, this.pages, this.until);
  final dynamic data;
  final int pages;
  final DateTime until;
  bool get fresh => DateTime.now().isBefore(until);
}

/// Catalogue responses saved on the phone (the app's cache folder; no extra plugins), so the
/// app opens on the last products it showed. Kept for a day, at most ~60 files.
class _DiskCache {
  static const _maxAge = Duration(hours: 24);
  static const _maxFiles = 60;
  Directory? _dir;

  Future<Directory?> _folder() async {
    if (_dir != null) return _dir;
    try {
      final d = Directory('${Directory.systemTemp.path}/catalog_cache_v1');
      if (!await d.exists()) await d.create(recursive: true);
      return _dir = d;
    } catch (_) {
      return null;
    }
  }

  /// Stable name for a key (FNV-1a, 64-bit).
  String _name(String key) {
    var h = 0xcbf29ce484222325;
    for (final c in utf8.encode(key)) {
      h ^= c;
      h = (h * 0x100000001b3) & 0xFFFFFFFFFFFFFFFF;
    }
    return '${h.toUnsigned(64).toRadixString(16)}.json';
  }

  Future<(dynamic, int)?> read(String key) async {
    try {
      final d = await _folder();
      if (d == null) return null;
      final f = File('${d.path}/${_name(key)}');
      if (!await f.exists()) return null;
      if (DateTime.now().difference(await f.lastModified()) > _maxAge) return null;
      final m = jsonDecode(await f.readAsString()) as Map<String, dynamic>;
      if (m['k'] != key) return null;
      return (m['d'], (m['p'] as num?)?.toInt() ?? 1);
    } catch (_) {
      return null;
    }
  }

  Future<void> write(String key, dynamic data, int pages) async {
    try {
      final d = await _folder();
      if (d == null) return;
      await File('${d.path}/${_name(key)}').writeAsString(jsonEncode({'k': key, 'p': pages, 'd': data}));
      final files = d.listSync().whereType<File>().toList();
      if (files.length > _maxFiles) {
        files.sort((a, b) => a.lastModifiedSync().compareTo(b.lastModifiedSync()));
        for (final f in files.take(files.length - _maxFiles)) {
          f.deleteSync();
        }
      }
    } catch (_) {}
  }

  Future<void> clear() async {
    try {
      final d = await _folder();
      if (d != null && await d.exists()) await d.delete(recursive: true);
      _dir = null;
    } catch (_) {}
  }
}
