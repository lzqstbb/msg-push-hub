import 'package:msg_push_hub/msg_push_hub.dart';

void onLogin(Future<String> Function() credential, Future<void> Function(PushData) openRoute) {
  RemotePush.instance.start(credential, openRoute);
}

void onLogout() => RemotePush.instance.stop();
