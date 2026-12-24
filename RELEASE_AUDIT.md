# 发布检查记录

检查日期：2026-12-24。范围：本目录源码、构建脚本、平台清单、测试、示例和文档；不包含宿主项目或其 Git 历史。本目录检查时不是 Git 仓库。

## 敏感信息

- 源码逐文件检查与常见凭据模式扫描未发现硬编码真实访问令牌、私钥、厂商服务端密钥、账号密码或生产推送 API 地址。模式扫描不能证明不存在所有形式的秘密，发布前仍应复查暂存差异。
- `String.fromEnvironment` 只读取宿主构建参数，字段名称不是实际凭据。安装 secret 在设备上运行时生成；示例未携带真实凭证。
- 源码中的 loopback 地址仅用于 Android debug；`flashinfo.top` 为原有公开主页，`push.example.com` 为示例地址。
- `.gitignore` / `.pubignore` 排除构建缓存、私有配置、签名文件、私钥和本地 SDK 二进制；不要强制添加被忽略的文件。

## 独立依赖

- Dart 仅依赖 Flutter SDK 与公开 hosted 包 dio，无 `path` 或 dependency override。
- Android 已移除 `files` / `fileTree` 本地 SDK 加载，旧参数会明确报错；可选 SDK 使用 Maven 坐标，由宿主配置远程仓库。
- iOS 仅依赖 Flutter；podspec 本包源码路径和 LICENSE 相对路径均位于仓库内部。
- README 已移除兄弟目录文档依赖，补充 Git 引用、平台要求、MIT 许可及发布步骤。
- 两个宿主应用仍保留原本的 `path: ../msg-push-hub`，待真实仓库和标签可访问后再替换；本次未声称宿主项目已完全去除其他本地依赖。

## 验证

- `flutter analyze`：通过，无问题。
- `flutter test --dart-define=PUSH_BASE_URL=https://push.example.com`：通过，1 个测试，未跳过。
- `dart pub publish --dry-run` / `flutter pub publish --dry-run`：等待期间未返回输出，已中断，未获得包文件清单或 pub.dev 校验结果；发布预检未完成。
- 未执行 Android/iOS 原生构建或厂商真机测试。可选 SDK 的 Maven 坐标需使用者按实际发行渠道提供；没有 SDK 时对应渠道不能注册。
- `publish_to: none` 有意保留，当前准备通过 GitHub 分发。pub.dev 发布需另行填写真实仓库元数据并解除该设置。

用户已授权 MIT 许可证，并决定自行发布到个人 GitHub 账号。本次未创建或推送远程仓库。
