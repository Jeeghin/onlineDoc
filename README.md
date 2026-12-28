# 云文档（onlineDoc）

基于 [Search](https://github.com/driceroland/Search)（Office Commun 开源的 macOS WebKit 浏览器，MIT 协议）定制的**文档窗口浏览器**。

把飞书等在线文档固定在一个独立的应用里，与日常浏览网页的 Search 分开管理：工作文档用自己的窗口和 Dock 图标，普通链接仍交给主浏览器。

> 这是社区分支，不是 Office Commun 官方产品，与上游没有隶属或背书关系。
> 当前版本 **0.4.1**，Fork 自 Search **1.0.30**（上游提交 `24179990`）。

![云文档设置界面：白名单与外部浏览器路由](.github/screenshot.jpg)

## 相对上游的主要改动

- **中文化与改名**：应用名、窗口标题、界面文案改为「云文档」，附简体中文界面与独立应用图标。
- **蓝名单：域名 → 指定 App**：最高优先级。命中蓝名单的链接直接交给指定应用打开（如 `feishu.cn → 飞书`），不在「云文档」里新建标签页；支持子域名匹配、地址栏手动输入、更换/移除/测试打开，以及防止 App 把链接交回默认浏览器造成来回跳转。目标 App 未安装时自动回退到白名单/外部浏览器。
- **外部浏览器白名单路由**：只把白名单域名留在应用内。其余 `http/https` 链接在导航前取消，并交给指定外部浏览器打开，不在「云文档」里产生标签页。
  - 默认白名单：`feishu.cn`、`mp.weixin.qq.com`、`docs.qq.com`、`gemini.google.com`、`deepseek.com`（同时匹配各自子域名，不会误匹配 `not-feishu.cn`、`feishu.cn.evil.com` 这类仿冒域名）。
  - 设置里可增删域名、批量粘贴、导入/导出 JSON（包含蓝名单规则），并选择外部浏览器；可手动选择任意 `.app`。
  - 支持原版 `Search.app` 作为外部浏览器，自动避免「打开自己」的循环。
  - 可通过 `externalRouter.routeManualInput` 决定地址栏手动输入是否也走白名单/外部浏览器（默认开启；蓝名单始终生效）。
- **本地 HTML 外链**：`.html` / `.htm` / `.xhtml` 文件按白名单之外的链接处理——Finder 双击、拖入应用或页面内点击时交给外部浏览器，不在「云文档」内加载。
- **鼠标手势**：同一个识别内核支持两种作用域，默认只在「云文档」页面内生效，不需要额外权限。
  - 默认手势：`←` 后退、`→` 前进、`↑↓` 刷新、`↓→` / `↓←` 关闭标签页、`↑←` 恢复刚刚关闭的标签页；普通右键点击仍打开原来的菜单。
  - 在设置 → 通用 → 鼠标手势中可自定义手势方向和对应动作，最多 6 个手势（每个手势 1–2 段方向），可添加、删除或恢复默认；动作除了五个内置选项，还提供「自定义快捷键」并支持录制任意组合键；轨迹颜色和粗细（2–12 pt）也可调整。
  - 打开「全局手势」后，在其他 App 中按住右键划线也可用（发送标准 macOS 快捷键：`⌘[` 后退、`⌘]` 前进、`⌘R` 刷新、`⌘W` 关闭、`⇧⌘T` 恢复关闭的标签页）。浏览器类 App 支持这些快捷键时即可生效，不支持的 App（例如飞书没有标签概念）不会响应。首次开启需在「系统设置 › 隐私与安全性 › 辅助功能」授权；本分支不添加登录项，关闭最后一个窗口后会停止全局监听（不后台常驻），重新打开窗口后恢复。
- **更新内容与关于页**：更新内容只展示「云文档」自己的版本历史（0.1 起），不再列出上游 Search 的历史记录；关于页与设置 › 关于都提供 GitHub 仓库跳转。
- **小窗模式**：新增「复制页面链接」；「在云文档打开」改为「以标签页打开」。
- **空白标签清理**：外部路由取消导航后，清理因此留下的空白标签页。
- **旧数据迁移**：首次启动时若存在 `~/Library/Application Support/在线文档`，自动复制到 `~/Library/Application Support/云文档`。
- **独立的构建脚本**：`build-online-docs.sh` 生成 `build/云文档.app`，不改动上游 `build.sh`。
- **隔离上游网络服务**：本分支关闭了上游自动更新、邮件订阅与 iPhone beta 收集入口；反馈入口指向本仓库 Issues。浏览器本身仍不收集遥测。

## 构建

环境要求：macOS 14 或更高版本、Swift 工具链（Xcode 或 Command Line Tools）。

```bash
chmod +x build-online-docs.sh
./build-online-docs.sh release
```

产物：`build/云文档.app`。

可选环境变量：

- `SEARCH_ARCH=x86_64`：构建 Intel 版本，默认当前架构。
- `SEARCH_SIGN_IDENTITY="Developer ID Application: ..."`：使用开发者证书签名；不设置时使用本机 ad-hoc 签名。
- 图标优先用 Xcode 的 `actool` 编译 `Icon/AppIcon.icon`，没有 Xcode 时回退到 `Icon/AppIcon.icns`。

构建产物为本地签名，首次打开可能需要在 Finder 中右键 →「打开」。

## 使用说明

- 首次启动默认允许 `feishu.cn`、`mp.weixin.qq.com`、`docs.qq.com`、`gemini.google.com`、`deepseek.com` 留在「云文档」内，其他链接交给外部浏览器（默认 Safari，可在设置中更换）。
- 在设置中可修改蓝名单（域名 → 指定 App）、白名单域名、外部浏览器、以及是否接管地址栏手动输入。
- 鼠标手势默认在页面内开启；在设置 → 通用 → 鼠标手势中可调整轨迹颜色、粗细，或开启需要辅助功能权限的全局手势。
- 应用数据默认位于 `~/Library/Application Support/云文档/`。
- 原版 `Search` 与「云文档」可以同时安装、同时运行，各自拥有独立的窗口、标签页和进程；它们共享系统 WebKit 框架，但不共享内存会话。

## 许可与致谢

本项目沿用上游的 [MIT License](LICENSE)，原始版权归 **Office Commun** 所有；本分支的修改同样以 MIT 协议发布。

- 上游项目：[driceroland/Search](https://github.com/driceroland/Search)
- 第三方组件说明：[THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)
- 问题反馈：[Issues](https://github.com/Jeeghin/onlineDoc/issues)
- 安全漏洞：请按 [SECURITY.md](SECURITY.md) 私下报告

---

## English summary

**onlineDoc (云文档)** is a community fork of [Search](https://github.com/driceroland/Search) tailored for Chinese document workflows: a dedicated macOS WebKit window for online docs (Feishu by default), with configurable allowlist routing that sends all other links and local HTML files to a chosen external browser, optional right-button mouse gestures (in-page, plus opt-in global with Accessibility permission), customizable gesture mappings (up to six gestures, including custom shortcut actions) and trail color/width, plus its own fork changelog and GitHub links in About. Upstream auto-updates and email opt-ins are disabled in this fork. Licensed under MIT; original copyright © 2026 Office Commun.
