# E621 Viewer

<div align="center">
  <p><strong>面向 Android 的 e621 / e926 浏览客户端 · Flutter</strong></p>
  <p>快速搜索与筛选、瀑布流 / 网格浏览、本地收藏与历史、批量下载。</p>
  <p>
    <img src="https://img.shields.io/badge/Flutter-3.44-02569B?logo=flutter&amp;logoColor=white" alt="Flutter" />
    <img src="https://img.shields.io/badge/Android-7.0%2B-3DDC84?logo=android&amp;logoColor=white" alt="Android 7.0+" />
    <img src="https://img.shields.io/badge/tests-233%20passed-brightgreen" alt="233 tests passed" />
    <img src="https://img.shields.io/badge/status-beta-orange" alt="Beta" />
    <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT-yellow.svg" alt="MIT License" /></a>
  </p>
</div>

一个用 Flutter 编写的第三方 e621 / e926 客户端，面向 Android 打造。项目专注浏览体验：从搜索、筛选、收藏到下载，都尽量用更少的步骤完成。

> **分级提示**：e621 包含成人内容。请确认你已达到所在地区的法定年龄，并遵守当地法律与站点服务条款。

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

- **启动年龄确认** — 首次启动显示 18+ 内容提示与年龄确认；未确认前内容被遮罩并阻止交互，可勾选“记住我的选择”跳过下次启动。
- **e621 / e926 双内容源** — 在设置中一键切换完整内容或仅 Safe 内容；切换后立即刷新浏览和下载列表，不混用旧站结果。
- **搜索与筛选** — 支持关键词搜索、排序（高分 / 收藏 / 最新 / 热度 / 随机）、评级与媒体类型筛选；搜索历史可点击恢复完整条件。
- **浏览体验** — 瀑布流 / 等高网格两种布局，无限滚动 / 分页两种模式；每页数量、缩略图高度与列数可调；列表按帖子 ID 去重，追加失败可原地重试。
- **详情与画廊** — 查看评分、收藏数、标签与来源；支持双指缩放、双击放大与左右滑动切换作品；视频在当前详情页单独播放，切页自动暂停。
- **本地收藏与浏览历史** — 不依赖账号的本地收藏和最近浏览记录；收藏状态按当前帖子 ID 即时更新。
- **热门榜单** — 日榜 / 周榜 / 月榜。
- **下载** — 原图 / 采样图下载，视频清晰度与转码优先选项；支持批量选择、取消，以及保留失败项重试。
- **黑名单** — 支持标签、评分、数值范围等规则；简单规则下推服务端减少请求，复杂规则在本地匹配。
- **三套主题** — E621、深色、浅色；可开关预览信息（类型 / 点赞 / 评分），并调整预览与网格设置。
- **系统 HTTP 代理** — 读取 Android 系统代理，API、图片缓存和下载统一使用；适合通过本机代理访问 e621 / e926。

## 技术栈

| 模块 | 使用 |
| --- | --- |
| UI / 状态 | Flutter 3.44.1 · Material 3 · Riverpod 3 |
| 路由 / 模型 | go_router · Freezed · json_serializable |
| 网络 / 缓存 | Dio · cached_network_image |
| 媒体 | video_player · chewie |
| 存储 | shared_preferences · path_provider · gal |
| 测试 | flutter_test · 29 个测试文件 · 233 项回归测试 |

## 快速开始

**环境要求**：Flutter 3.44+（Dart 3.12+），Android 7.0（API 24）或更高。

```bash
git clone https://github.com/baozbao/BaobaoE621Viewer.git
cd BaobaoE621Viewer
flutter pub get
flutter run
```

运行回归测试和静态检查：

```bash
flutter test --no-pub -j 1 --reporter compact
flutter analyze --no-pub --no-fatal-infos
```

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

## 项目结构

```text
lib/
├── core/        网络、主题、黑名单和通用组件
├── features/    home / search / posts / favorites / history / popular / download / settings
└── main.dart
test/            29 个测试文件，覆盖核心流程和 UI 回归
screenshots/     README 用的界面截图（已打码）
```

## 已知限制与路线图

- **旧式 .swf（Flash）作品暂不支持播放**，会显示“停止支持”提示；后续再评估 Ruffle Web/WASM + WebView 方案，本版本不包含。
- 当前是公开接口的只读客户端：**没有 e621 账号登录、评论、上传或远端收藏**；收藏和浏览历史只保存在本机。
- 当前主要支持并验证 Android；Web / 桌面端沿用 Flutter 工程骨架，尚未完整验证。
- 受 e621 新接口返回结构影响，标签分类信息暂时无法完整还原，当前统一显示在“通用”下。
- 开发计划中延后的体验优化（搜索补全光标、设置损坏恢复、保存搜索词等）不在本版本范围内。

## 参与贡献

欢迎提交 Issue 和 Pull Request。提交前请：

1. 运行 `flutter test --no-pub -j 1 --reporter compact` 和 `flutter analyze --no-pub --no-fatal-infos`。
2. 说明复现步骤、实际结果和期望结果；界面问题可以附打码后的截图。
3. 确认改动中没有本地路径、代理端口、设备序列号或其他环境信息。

## 声明

本项目是非官方第三方客户端，与 e621 / e926 或其运营方没有关联。作品与站点内容版权归原作者及站点所有，本项目仅通过公开接口展示和下载内容。

## 许可

本项目采用 [MIT License](LICENSE) 开源。

Copyright (c) 2026 baozbao