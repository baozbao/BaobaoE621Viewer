# flutter_e621_viewer

A new Flutter project.

## Getting Started

This project is a starting point for a Flutter application.

A few resources to get you started if this is your first Flutter project:

- [Learn Flutter](https://docs.flutter.dev/get-started/learn-flutter)
- [Write your first Flutter app](https://docs.flutter.dev/get-started/codelab)
- [Flutter learning resources](https://docs.flutter.dev/reference/learning-resources)

For help getting started with Flutter development, view the
[online documentation](https://docs.flutter.dev/), which offers tutorials,
samples, guidance on mobile development, and a full API reference.

## 安卓测试包

```powershell
flutter build apk --release --android-project-arg=testBuild=true
```

测试包名为 `com.example.flutter_e621_viewer.test`，桌面名称为
`E621浏览器_测试_<版本号>`，版本号来自 `pubspec.yaml` 或 `--build-name`。
普通构建不带此参数，继续使用原包名和名称。
普通包与测试包可共存，设置、收藏和历史各自独立；后续测试包会升级同一个测试应用。

## Android 模拟器使用本机代理

App 启动时读取 Android 系统的 HTTP 代理，API、图片缓存和下载统一使用该配置。
下面以主机代理端口 8080、模拟器设备号 `<设备号>` 为例（按实际环境替换）：

```sh
adb -s <设备号> reverse tcp:8080 tcp:8080
adb -s <设备号> shell settings put global http_proxy 127.0.0.1:8080
```

设置后重开 App。模拟器重启后需要重新执行转发命令；此方式不需要开启 TUN 或允许局域网连接。
停用时执行 `adb -s <设备号> shell settings put global http_proxy :0`，
再执行 `adb -s <设备号> reverse --remove tcp:8080`。
