# E621安卓浏览器 · E621 Viewer for Android

<div align="center">
  <p><strong>在 Android 上浏览 e621 和 e926，无需登录即可搜索、收藏和批量下载。</strong></p>
  <p>An unofficial e621 and e926 browser for Android, built with Flutter.<br />
  Search by tag, browse images and videos, save favorites locally, and download files in batches.</p>
  <p>
    <img src="https://img.shields.io/badge/Flutter-3.44-02569B?logo=flutter&amp;logoColor=white" alt="Flutter" />
    <img src="https://img.shields.io/badge/Android-7.0%2B-3DDC84?logo=android&amp;logoColor=white" alt="Android 7.0+" />
    <img src="https://img.shields.io/badge/status-beta-orange" alt="Beta" />
    <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT-yellow.svg" alt="MIT License" /></a>
  </p>
  <p>
    <a href="#界面预览">界面预览</a> ·
    <a href="#功能">主要功能</a> ·
    <a href="#快速开始">快速开始</a> ·
    <a href="#构建-apk">构建 APK</a> ·
    <a href="https://github.com/baozbao/BaobaoE621Viewer/issues">反馈问题</a>
  </p>
</div>

> **关于这个项目**
>
> 这是我出于个人兴趣做的非官方版本，主要给自己和朋友们使用。随缘更新，没有固定的发布计划。

**18+ 内容提示**　e621 包含成人内容。请确认已达到所在地区的法定年龄，并遵守当地法律与站点服务条款。

## 界面预览

<table>
  <tr>
    <td align="center"><img src="screenshots/browse.png" width="260" alt="浏览主页：搜索栏、筛选和作品网格" /><br /><sub>浏览 · 搜索 / 筛选 / 分页</sub></td>
    <td align="center"><img src="screenshots/detail.png" width="260" alt="作品详情：大图、统计与标签" /><br /><sub>详情 · 大图 / 统计 / 标签</sub></td>
  </tr>
  <tr>
    <td align="center"><img src="screenshots/source-switch.png" width="260" alt="在设置中切换 e621 与 e926 内容源" /><br /><sub>内容源 · e621 / e926 Safe</sub></td>
    <td align="center"><img src="screenshots/appearance.png" width="260" alt="外观、布局模式与浏览模式设置" /><br /><sub>外观 · 主题 / 布局 / 浏览模式</sub></td>
  </tr>
</table>

<p align="center"><sub>截图中的作品缩略图与详情大图均已打码，仅用于展示界面。</sub></p>

## 功能

- **e621 / e926 双内容源** — 在设置中切换到 e926 可仅浏览 Safe 内容。切换后，浏览和下载列表会自动刷新。
- **搜索与筛选** — 支持关键词搜索、排序（高分 / 收藏 / 最新 / 热度 / 随机）、评级与媒体类型筛选；搜索历史可点击恢复完整条件。
- **浏览体验** — 可选瀑布流或等高网格，支持无限滚动和分页。每页数量、缩略图高度与列数均可调整。
- **详情与画廊** — 查看评分、收藏数、标签与来源。可双指缩放、双击放大，左右滑动切换作品，切页时视频自动暂停。
- **本地收藏与浏览历史** — 无需登录即可收藏作品、回看最近浏览的内容。数据仅保存在本机。
- **热门榜单** — 日榜 / 周榜 / 月榜。
- **批量下载** — 可选原图、采样图和视频清晰度，支持批量选择、取消下载和单独重试失败项。
- **黑名单** — 按标签、评分和数值范围过滤作品，支持组合规则。
- **三套主题** — E621、深色、浅色。可调整预览与网格布局，选择是否显示类型、点赞数和评分。
- **系统 HTTP 代理** — API 请求、图片加载和文件下载均可使用 Android 系统 HTTP 代理。

开发分支 [`develop`](https://github.com/baozbao/BaobaoE621Viewer/tree/develop) 还提供启动时的 18+ 年龄确认，可勾选“记住我的选择”。

## 技术栈

| 模块 | 使用 |
| --- | --- |
| UI / 状态 | Flutter 3.44.1 · Material 3 · Riverpod 3 |
| 路由 / 模型 | go_router · Freezed · json_serializable |
| 网络 / 缓存 | Dio · cached_network_image |
| 媒体 | video_player · chewie |
| 存储 | shared_preferences · path_provider · gal |
| 测试 | flutter_test · 核心流程与界面回归测试 |

## 快速开始

**环境要求**　Flutter 3.44+（Dart 3.12.1+），Android 7.0（API 24）或更高。

克隆仓库，连接 Android 设备或启动模拟器后运行以下命令。

```bash
git clone https://github.com/baozbao/BaobaoE621Viewer.git
cd BaobaoE621Viewer
flutter pub get
flutter run
```

可用以下命令运行回归测试和静态检查。

```bash
flutter test --no-pub -j 1 --reporter compact
flutter analyze --no-pub --no-fatal-infos
```

## 构建 APK

在项目根目录执行以下命令构建普通包。

```bash
flutter build apk --release
```

默认输出路径为 `build/app/outputs/flutter-apk/app-release.apk`。当前工程的 release 构建使用调试签名，供个人测试。公开发布前请配置正式签名。

如需与普通包同时安装，改用以下命令构建独立测试包。

```powershell
flutter build apk --release --android-project-arg=testBuild=true
```

| 构建版本 | 安卓桌面名称 | 应用包名 |
| --- | --- | --- |
| 普通包 | E621浏览器 | `com.example.flutter_e621_viewer` |
| 测试包 | `E621浏览器_测试_<版本号>` | `com.example.flutter_e621_viewer.test` |

版本号来自 `pubspec.yaml` 或 `--build-name`。普通包与测试包的设置、收藏和历史各自独立。后续测试包会升级同一个测试应用。

## Android 模拟器使用本机代理

App 启动时读取 Android 系统的 HTTP 代理，API、图片缓存和下载统一使用该配置。
以下示例使用主机代理端口 8080，请将 `<设备号>` 和端口替换为实际值。

```sh
adb -s <设备号> reverse tcp:8080 tcp:8080
adb -s <设备号> shell settings put global http_proxy 127.0.0.1:8080
```

设置后重开 App。模拟器重启后需要重新执行转发命令。此方式不需要开启 TUN 或允许局域网连接。
停用时执行 `adb -s <设备号> shell settings put global http_proxy :0`，
再执行 `adb -s <设备号> reverse --remove tcp:8080`。

## 项目结构

```text
lib/
├── core/        网络、主题、黑名单和通用组件
├── features/    home / search / posts / favorites / history / popular / download / settings
└── main.dart
test/            核心流程与界面回归测试
screenshots/     README 用的界面截图（已打码）
```

## 已知限制与路线图

- **旧式 .swf（Flash）作品暂不支持播放**，会显示“停止支持”提示。
- 当前通过公开接口读取内容，**不支持 e621 账号登录、评论、上传或远端收藏**。
- 当前主要支持 Android。Web 与桌面端沿用 Flutter 工程骨架，尚未完整验证。
- 受 e621 新接口返回结构影响，标签分类信息暂时无法完整还原，当前统一显示在“通用”下。
- 开发计划中延后的体验优化（搜索补全光标、设置损坏恢复、保存搜索词等）不在本版本范围内。

## 参与贡献

欢迎通过 [Issues](https://github.com/baozbao/BaobaoE621Viewer/issues) 反馈问题，也欢迎提交 Pull Request。提交前请检查以下事项。

1. 运行 `flutter test --no-pub -j 1 --reporter compact` 和 `flutter analyze --no-pub --no-fatal-infos`。
2. 说明复现步骤、实际结果和期望结果；界面问题可以附打码后的截图。
3. 确认改动中没有本地路径、代理端口、设备序列号或其他环境信息。

## 声明

E621安卓浏览器是独立开发的非官方客户端，与 e621、e926 及其运营方没有关联。作品与站点内容的版权归各自权利人所有，MIT 许可仅适用于本项目代码。

## 许可

本项目采用 [MIT License](LICENSE) 开源。

Copyright (c) 2026 baozbao
