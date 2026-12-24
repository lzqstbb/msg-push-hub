# msg_push_hub

Flutter Android / iOS 推送注册、通知回调、设备绑定与送达回执插件。需要兼容 `/v1/bind`、`/v1/unbind`、`/v1/receipt`、`/v1/inbox`、`/v1/read` 的推送后端，并非独立推送服务。

## 从 GitHub 引用

发布独立公共仓库后，在应用 `pubspec.yaml` 使用以下配置，将 `YOUR_ACCOUNT` 替换成个人账号。发布 `v0.1.0` 标签后才能使用该 ref；生产环境也可固定为完整 commit SHA。

```yaml
dependencies:
  msg_push_hub:
    git:
      url: https://github.com/YOUR_ACCOUNT/msg-push-hub.git
      ref: v0.1.0
```

运行 `flutter pub get`。插件本身不依赖兄弟项目、本地 Dart 包或本地 Android SDK 文件。Android 最低 API 24，编译 API 35，Java 17；iOS 最低 13.0。

## 应用接入

```dart
import 'package:msg_push_hub/msg_push_hub.dart';

// 用户登录并同意推送后，传入当前账号凭证及通知路由处理函数。
RemotePush.instance.start(loadCurrentAccessToken, openAuthorizedRoute);
// 退出或切换账号时：
RemotePush.instance.stop();
```

完整函数签名见 [示例](example/session.dart)。`status` 表示最近注册阶段，`enabled` 表示当前设备是否启用远程推送。MethodChannel 名称及安装标识存储保持兼容。

使用 `--dart-define=PUSH_BASE_URL=https://push.example.com` 配置后端；也可使用宿主私有的 `--dart-define-from-file` 配置文件。地址为空时插件不启用。不要提交生产配置、访问令牌、厂商服务端 secret、签名文件或 APNs 私钥。客户端公开参数与服务端凭据必须分开。

## Android 厂商 SDK

可选 SDK 通过宿主 Gradle 的 Maven 仓库解析。请在宿主 `settings.gradle` 的仓库管理中按厂商文档配置仓库，禁止使用 `mavenLocal()`、`flatDir` 或本地 AAR/JAR。插件不携带厂商二进制。

| 厂商 | Dart 构建参数 | Gradle 属性 / 远程依赖 |
|---|---|---|
| vivo / iQOO | `VIVO_APP_ID`、`VIVO_APP_KEY` | 同时配置时自动引入 `com.umeng.umsdk:vivo-push:4.1.7.0` 和 VivoReceiver |
| 华为 | `HUAWEI_APP_ID` | `hmsPushVersion` 指定 `com.huawei.hms:push` 版本 |
| 荣耀 | `HONOR_APP_ID` | `honorPushArtifact=group:artifact:version` |
| 小米 | `XIAOMI_APP_ID`、`XIAOMI_APP_KEY` | `xiaomiPushArtifact=group:artifact:version` |
| OPPO | `OPPO_APP_KEY`、`OPPO_CLIENT_SECRET` | `oppoPushArtifact=group:artifact:version`，仅客户端 AppSecret |
| 魅族 | `MEIZU_APP_ID`、`MEIZU_APP_KEY` | `meizuPushArtifact=group:artifact:version` |

在宿主 `android/gradle.properties` 设置所需属性；坐标必须使用厂商实际发布的固定版本。此处的 `group:artifact:version` 是格式示意，不能直接使用。若厂商不提供远程 Maven 制品，需先确认再分发许可并发布至可访问的 Maven 仓库。旧的 `miPushSdk` 和 `pushSdkDir` 参数会报错。

除 vivo 外，当前 SDK 适配采用反射，宿主仍需按厂商文档配置清单、回调组件、签名、Manifest 占位符及通知点击 Activity 的 PUSH intent filter。未提供 SDK 的厂商无法取得推送 token。宿主需要 INTERNET、POST_NOTIFICATIONS 等权限及 Android 13+ 通知授权。该包发布不等于所有厂商渠道已经完成真机验证。

## iOS

通过 Flutter CocoaPods 集成，宿主负责签名、Push Notifications entitlement、APNs 环境及通知代理。AppDelegate 获得 APNs token 后调用 `FlashinfoPushPlugin.registered(deviceToken)`，收到通知时调用 `received(id)`，点击通知时调用 `opened(id)`。传入后端通知 ID。

podspec 中 `s.source = { :path => '.' }` 是 Flutter 插件在下载后由 CocoaPods 集成本包源码的标准写法，不引用开发机上的其他项目或 SDK。

## 验证与发布

```powershell
flutter pub get
flutter analyze
flutter test --dart-define=PUSH_BASE_URL=https://push.example.com
dart pub publish --dry-run
```

参见 [发布检查记录](RELEASE_AUDIT.md)。真机验收需检查通知授权、设备绑定、进程退出后通知、冷启动点击、账号切换和撤销授权。

此目录作为仓库根目录，提交源码前执行 `git status --short` 并复查待提交清单。不要上传 `.dart_tool`、`build`、配置密钥或本地 SDK。创建公共 GitHub 仓库后推送源码与 `v0.1.0` 标签，再把两个宿主应用中 `msg_push_hub` 的 `path` 依赖替换成上述 Git 依赖。仓库地址确定前请保留现有应用配置，避免依赖解析失败。

在 GitHub 创建名为 `msg-push-hub` 的空公共仓库后，从本目录运行（替换账号名）：

```powershell
git init -b main
git add .
git diff --cached --stat
git diff --cached
# 复查确认后：
git commit -m "Release msg_push_hub 0.1.0"
git remote add origin https://github.com/YOUR_ACCOUNT/msg-push-hub.git
git push -u origin main
git tag v0.1.0
git push origin v0.1.0
```

当前保留 `publish_to: none`，可通过 Git 引用。若未来发布 pub.dev，请先填写真实 `repository` / `homepage`、移除 `publish_to: none`，重新执行发布预检并处理全部错误与警告，然后执行 `dart pub publish`。

## License

[MIT](LICENSE)
