import 'package:msg_push_hub/msg_push_hub.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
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
