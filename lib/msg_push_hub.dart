import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

typedef PushData = Map<String, dynamic>;

enum PushStatus { disabled, permissionDenied, awaitingToken, sdkError, binding, bound, excluded, failed }

class RemotePush with WidgetsBindingObserver {
  static final instance = RemotePush._();
  static const url = String.fromEnvironment('PUSH_BASE_URL');
  static const _native = MethodChannel('flashinfo/remote_push');
  final _http = Dio(BaseOptions(connectTimeout: const Duration(seconds: 6), receiveTimeout: const Duration(seconds: 8), followRedirects: false));
  RemotePush._();
  final status = ValueNotifier(PushStatus.disabled);
  final enabled = ValueNotifier(false);
  final _opened = <String>{};
  int _revision = 0;
  Timer? _timer;
  Future<void> _pending = Future.value();
  Future<String> Function()? _token;
  Future<void> Function(PushData)? _open;
  PushData? _proof;
  bool get configured {
    const localDebug = kDebugMode && url == 'http://127.0.0.1:10900';
    return !kIsWeb &&
        (url.startsWith('https://') || (localDebug && defaultTargetPlatform == TargetPlatform.android)) &&
        [TargetPlatform.android, TargetPlatform.iOS].contains(defaultTargetPlatform);
  }

  void start(Future<String> Function() token, Future<void> Function(PushData) open) {
    if (!configured) {
      if (kDebugMode) debugPrint('Push disabled: check PUSH_BASE_URL and platform');
      return;
    }
    stop();
    _token = token;
    _open = open;
    WidgetsBinding.instance.addObserver(this);
    _native.setMethodCallHandler((call) async {
      final proof = _proof;
      if (call.method == 'received' && proof != null) {
        _queue(() async {
          await _request('receipt', {...proof, 'action': 'received', 'id': call.arguments});
        });
      } else {
        refresh();
      }
    });
    refresh();
    _timer = Timer.periodic(const Duration(minutes: 5), (_) => refresh());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) refresh();
  }

  void stop() {
    if (!configured) return;
    _revision++;
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    _native.setMethodCallHandler(null);
    _token = null;
    _open = null;
    status.value = PushStatus.disabled;
    enabled.value = false;
    final proof = _proof;
    _proof = null;
    if (proof != null) _queue(() => _unbind(proof));
  }

  Future<void> _unbind(PushData proof, [int attempt = 0]) async {
    final rev = _revision;
    try {
      await _http.post('$url/v1/unbind', data: proof);
    } catch (_) {
      const delays = [2, 10, 60, 300];
      if (_token != null || attempt >= delays.length) return;
      Timer(Duration(seconds: delays[attempt]), () {
        if (rev == _revision && _token == null) _queue(() => _unbind(proof, attempt + 1));
      });
    }
  }

  void _queue(Future<void> Function() action) {
    _pending = _pending.then((_) => action()).catchError((Object error) {
      if (status.value == PushStatus.binding) status.value = PushStatus.failed;
      if (kDebugMode) {
        final reason = error is DioException ? '${error.type} HTTP ${error.response?.statusCode}' : error.runtimeType;
        debugPrint('Push synchronization failed: $reason');
      }
    });
  }

  Future<PushData> _request(String path, [PushData? data]) async {
    final rev = _revision;
    final token = await _token!();
    if (rev != _revision) throw StateError('session changed');
    final r = await _http.request(
      '$url/v1/$path',
      data: data,
      options: Options(method: data == null ? 'GET' : 'POST', headers: {'Authorization': 'Bearer $token'}),
    );
    if (rev != _revision) {
      if (path == 'bind' && data != null && r.data is Map) {
        final version = r.data['generation'];
        await _native.invokeMethod<void>('save', {'generation': version});
        await _unbind({...data, 'generation': version});
      }
      throw StateError('session changed');
    }
    return r.data is Map ? Map<String, dynamic>.from(r.data as Map) : {};
  }

  Future<void> settings() async {
    if (!configured) return;
    await _native.invokeMethod<void>('settings');
  }

  void refresh() {
    final rev = _revision;
    if (_token == null) return;
    _queue(() async {
      if (rev != _revision) return;
      final state = await _native.invokeMapMethod<String, dynamic>('state', const {
        'huawei': String.fromEnvironment('HUAWEI_APP_ID'),
        'xiaomi': String.fromEnvironment('XIAOMI_APP_ID'),
        'xiaomiKey': String.fromEnvironment('XIAOMI_APP_KEY'),
        'honor': String.fromEnvironment('HONOR_APP_ID'),
        'oppo': String.fromEnvironment('OPPO_APP_KEY'),
        'oppoSecret': String.fromEnvironment('OPPO_CLIENT_SECRET'),
        'vivo': String.fromEnvironment('VIVO_APP_ID'),
        'meizu': String.fromEnvironment('MEIZU_APP_ID'),
        'meizuKey': String.fromEnvironment('MEIZU_APP_KEY'),
      });
      if (rev != _revision || state == null) return;
      final proof = {
        for (final k in ['installation', 'secret', 'generation']) k: state[k],
      };
      final token = state['token'] as String? ?? '';
      if (token.isEmpty) {
        status.value = state['allowed'] != true
            ? PushStatus.permissionDenied
            : state['reason'] != null
            ? PushStatus.sdkError
            : PushStatus.awaitingToken;
        if (kDebugMode) debugPrint('Push registration: ${state['reason'] ?? 'no token'}, allowed=${state['allowed']}');
        // A transient SDK timeout must not revoke a previously authorized registration.
        if (state['allowed'] == true && state['vendor'] == 'vivo') return;
        enabled.value = false;
        if (proof['generation'] != '0') await _http.post('$url/v1/unbind', data: proof);
        return;
      }
      status.value = PushStatus.binding;
      final result = await _request('bind', {...proof, 'token': token, 'vendor': state['vendor'], 'enabled': state['allowed'] == true});
      proof['generation'] = result['generation'];
      _proof = proof;
      enabled.value = result['enabled'] == true;
      status.value = enabled.value ? PushStatus.bound : PushStatus.excluded;
      if (kDebugMode) debugPrint('Push bind: vendor=${state['vendor']}, enabled=${enabled.value}');
      await _native.invokeMethod<void>('save', {'generation': proof['generation']});
      if (rev != _revision) return;
      final id = state['notice'] as String? ?? '';
      if (id.isEmpty) return;
      if (!_opened.contains(id)) {
        try {
          final route = await _request('receipt', {...proof, 'action': 'clicked', 'id': id});
          await WidgetsBinding.instance.endOfFrame;
          if (rev != _revision) return;
          await _open!(route);
          if (_opened.length >= 128) _opened.remove(_opened.first);
          _opened.add(id);
          if (!(route['kind'] as String).startsWith('chat.')) await read(id);
        } on DioException catch (error) {
          if (error.response?.statusCode != 404) rethrow;
        }
      }
      await _native.invokeMethod<void>('save', {'notice': id});
    });
  }

  Future<PushData> inbox([String? cursor]) => _request('inbox${cursor == null ? '' : '?before=$cursor'}');
  Future<void> read(String id) async {
    await _request('read', {'id': id});
  }

  void shown(String conversation, String message, {bool assignment = false}) {
    final proof = _proof;
    final rev = _revision;
    if (!enabled.value || proof == null) return;
    _queue(() async {
      if (rev != _revision) return;
      await _request('receipt', {...proof, 'action': 'shown', 'business': 'chat.${assignment ? 'assignment' : 'message'}:$conversation:$message'});
    });
  }
}
