import 'dart:ui' show AppLifecycleState;

import 'package:dio/dio.dart';
import 'package:msg_push_hub/msg_push_hub.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('foreground lease renews and releases on background', (tester) async {
    const channel = MethodChannel('flashinfo/remote_push');
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final http = Dio();
    final states = <bool>[];
    http.interceptors.add(InterceptorsWrapper(onRequest: (options, handler) {
      if (options.path.endsWith('/presence')) states.add(options.data['foreground'] as bool);
      handler.resolve(Response(requestOptions: options, statusCode: 200, data: {'enabled': true, 'generation': '7'}));
    }));
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'save') return null;
      return {'vendor': 'oppo', 'allowed': true, 'installation': 'install', 'secret': 'proof', 'generation': '7', 'token': 'test-token'};
    });
    final push = RemotePush.forTesting(http);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    push.start(() async => 'test', (_) async {}, suppressInForeground: true);
    await tester.pump();
    await tester.pump(const Duration(seconds: 20));
    push.didChangeAppLifecycleState(AppLifecycleState.hidden);
    await tester.pump();
    await tester.pump(const Duration(seconds: 50));
    push.stop();
    await tester.pump();
    await tester.pump(Duration.zero);
    messenger.setMockMethodCallHandler(channel, null);
    http.close();
    expect(states, [true, true, false]);
  }, skip: RemotePush.url.isEmpty);
  testWidgets('cold click during SDK timeout requires an authorized receipt and opens only once', (tester) async {
    const channel = MethodChannel('flashinfo/remote_push');
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final http = Dio();
    final requests = <String>[];
    var opens = 0;
    var notice = 'notice1';
    http.interceptors.add(InterceptorsWrapper(onRequest: (options, handler) {
      final action = options.uri.pathSegments.last;
      requests.add(action);
      if (action == 'receipt' && notice == 'notice2') {
        handler.reject(DioException(requestOptions: options, response: Response(requestOptions: options, statusCode: 404)));
        return;
      }
      handler.resolve(Response(requestOptions: options, statusCode: 200, data: {'kind': 'order_shipped'}));
    }));
    final push = RemotePush.forTesting(http);
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'save') return null;
      return {'vendor': 'oppo', 'allowed': true, 'reason': 'timeout', 'installation': 'install', 'secret': 'proof', 'generation': '7', 'notice': notice};
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(channel, null);
      http.close();
    });
    push.start(() async => 'test', (_) async {
      opens++;
    });
    for (final id in ['notice1', 'notice1', 'notice2']) {
      notice = id;
      push.refresh();
      await tester.pump();
      for (var i = 0; i < 4; i++) {
        await tester.pump(Duration.zero);
      }
    }
    expect(requests, ['receipt', 'read', 'receipt']);
    expect(opens, 1);
    push.stop();
    await tester.pump();
    await tester.pump(Duration.zero);
    expect(requests.last, 'unbind');
  }, skip: RemotePush.url.isEmpty);
  for (final vendor in ['xiaomi', 'oppo', 'honor']) {
    testWidgets('$vendor keeps the binding during SDK timeout, retries and stops on logout', (tester) async {
      const channel = MethodChannel('flashinfo/remote_push');
      final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final calls = <String>[];
      var checks = 0;
      var allowed = true;
      var ready = true;
      final http = Dio();
      http.interceptors.add(InterceptorsWrapper(onRequest: (options, handler) {
        calls.add(options.uri.pathSegments.last);
        handler.resolve(
            Response(requestOptions: options, statusCode: 200, data: {'generation': '2', 'enabled': true, if (vendor == 'xiaomi') 'chatEnabled': false}));
      }));
      final push = RemotePush.forTesting(http);
      // Dio runs interceptors in separate event-loop turns.
      Future<void> settleNetwork() async {
        await tester.pump();
        await tester.pump(Duration.zero);
      }

      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'save') return null;
        checks++;
        return {
          'vendor': vendor,
          'allowed': allowed,
          'installation': 'installation',
          'secret': 'proof',
          'generation': '2',
          if (ready && allowed) 'token': 'sdk-registration',
          if (allowed && !ready && vendor != 'xiaomi') 'reason': 'timeout',
        };
      });
      addTearDown(() {
        messenger.setMockMethodCallHandler(channel, null);
        http.close();
      });
      push.start(() async => 'test', (_) async {});
      await settleNetwork();
      expect(push.enabled.value, true);
      expect(push.chatEnabled, vendor != 'xiaomi');
      ready = false;
      push.refresh();
      await tester.pump();
      expect(push.enabled.value, true);
      expect(calls, ['bind']);
      ready = true;
      await tester.pump(const Duration(seconds: 5));
      await settleNetwork();
      expect(calls, ['bind', 'bind']);
      allowed = false;
      push.refresh();
      await settleNetwork();
      expect(push.enabled.value, false);
      expect(calls.last, 'unbind');
      allowed = true;
      ready = false;
      push.refresh();
      await tester.pump();
      final beforeStop = checks;
      push.stop();
      await tester.pump(const Duration(seconds: 90));
      await settleNetwork();
      expect(checks, beforeStop);
    }, skip: RemotePush.url.isEmpty);
  }
  testWidgets('distinguishes denied permission, pending token and SDK failure without requesting login', (tester) async {
    final push = RemotePush.instance;
    const channel = MethodChannel('flashinfo/remote_push');
    var allowed = false;
    var failed = false;
    var requests = 0;
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      expectSync(call.method, 'state');
      return {'allowed': allowed, 'generation': '0', 'vendor': 'vivo', if (failed) 'reason': 'ClassNotFoundException'};
    });
    push.start(() async {
      requests++;
      return '';
    }, (_) async {});
    await tester.pump();
    expect(push.status.value, PushStatus.permissionDenied);
    allowed = true;
    push.refresh();
    await tester.pump();
    expect(push.status.value, PushStatus.awaitingToken);
    failed = true;
    push.refresh();
    await tester.pump();
    expect(push.status.value, PushStatus.sdkError);
    push.stop();
    expect(push.status.value, PushStatus.disabled);
    expect(requests, 0);
    messenger.setMockMethodCallHandler(channel, null);
  }, skip: RemotePush.url.isEmpty);
}
