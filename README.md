# iLink

面向 **iStoreOS / OpenWrt** 的 Android 客户端管理应用（[Prism UI](https://github.com/chen08209/prism_ui) 风格 Liquid Glass 界面）。通过 **DDNSTO 远程穿透 / LAN HTTPS + 路由器受限常驻网关 `ilinkd`** 协同工作，**不暴露 LuCI、SSH 或通用 `/ubus` 接口**，App 自身不持有路由器 root 密码。

- 视觉交互沿用 [Prism UI](https://github.com/chen08209/prism_ui)（流光玻璃、连续圆角、浮动底栏与页面平滑转场）。
- 部分基础数据模型继承并重构自上游 [LuCI Mobile](https://github.com/cogwheel0/luci-mobile)。
- 仅面向 Android（**`arm64-v8a` 架构**）；遵循 GPL-3.0 协议，上游版权与历史记录保留于 [NOTICE](NOTICE)。

---

## 版本与下载说明

| 产物 | 说明 |
|---|---|
| `iLink-v1.5.0-arm64-v8a-public.apk` | Android 64 位（`arm64-v8a`）公开版安装包 |
| `iLink-vX.Y.Z-arm64-v8a-private.apk` | 本地私有构建分支生成的自用包（含定制校园网认证模块，不公开分发） |
| `iLink-gateway-v1.5.0.zip` | 路由器侧轻量级 Lua 网关组件（零 Python/Node 运行时依赖） |
| `SHA256SUMS-v1.5.0` | 发布附件 SHA-256 校验清单 |

> [!NOTE]
> - 历史版本与最新包见 [Releases](https://github.com/LERNEN814/iLink/releases)。
> - **`v1.5.0` 起配合 [luci-app-retuor v1.1.0-1](https://github.com/LERNEN814/retuor/releases/tag/v1.1.0-1) 支持 `Mihomo` / `Concord` 双内核识别与手机端一键切换**（自动回滚保护，老网关/OpenClash 自动隐藏）。
> - **`v1.4.0` 起原生支持 [luci-app-retuor](https://github.com/LERNEN814/retuor) 与 OpenClash 双后端自动探测**，保留全部 `/v1/openclash/*` 路由向后兼容。
> - **关于 `v1.3.0`**：该历史版本 Release 仅发布架构文档（[docs/campus_portal_auth_principle.md](docs/campus_portal_auth_principle.md)），不附带 APK。
> - 默认构建聚焦 `arm64-v8a` 单一主流手机架构（不再默认生成 `armeabi-v7a` / `x86_64` 包）；未配置正式签名时会自动回退到标准 Android debug keystore，公开分发前请自行替换正式签名密钥。

---

## 核心功能概览

### 1. 概览（Dashboard）

- **出口 IP 质量卡片**：探测当前代理出口 IP、网络类型（原生家宽 / 移动网络 / 商业宽带 / 机房 IP）、信誉评分、国家地区、ASN 归属组织与风险标签。
- **实时 WAN 流量看板**：高频率采样路由器 WAN 接口计数器，双色平滑折线同轴渲染实时下行 / 上行速率，Y 轴按近 60 个样本自适应缩放。
- **核心服务一键管控（6 大服务）**：实时监控 `Retuor / OpenClash`（自动按 `mihomo`/`concord`/`clash` 进程与 UCI 状态识别并动态展示标签）、`AList`、`Aria2`、`qBittorrent`、`FastNet`、`DDNSTO`（完整兼容 `ddnsto` / `ddnstod` 进程识别），支持卡片内直接启动 / 停止 / 重启服务或一键跳转对应服务日志。
- **终端设备策略闭环**：精准过滤 Docker 网桥、隧道及路由本机地址，仅展示 LAN 真实客户端；点击设备可配置**默认 / 强制直连 / 强制代理 / 一键断网 / 带宽限速（Mbps）**（`nftables` 策略 + 代理自定义规则自动同步至 Retuor `/etc/retuor/custom/rules.list` 或 OpenClash），离线设备支持一键发送 **Wake-on-LAN** 唤醒包。
- 系统硬件信息、内存占比、系统负载与网络接口明细。

### 2. 代理（Retuor / OpenClash 双后端）

- **双后端与双内核自动探测**：网关通过特权 `ubus` 方法 `ilink-action proxy-meta` 读取真实后端、配置名、配置目录、控制器端口与 Retuor 双内核状态（兼容 `0600 root:root` 的 `/etc/config/retuor`），API 路由保持 `/v1/openclash/*` 向后兼容，App 自动切换为 `Retuor` / `OpenClash` 标签，并在双内核均已安装时于「配置 → 运行模式」提供 **`Mihomo` / `Concord` 分段切换开关**（`POST /v1/openclash/core`，失败自动回滚）。
- 服务状态展示与启动 / 停止 / 重启控制（服务停止时支持直接在 App 内唤醒启动）。
- 代理模式切换（规则 / 全局 / 直连），规则分组自动置顶 **`🎯 最终出口`** 分组，支持节点测速（6 路并发池，逐个实时刷新延迟）。
- **连接诊断与规则回写**：查看实时活跃连接列表，支持单条断开，或点击任意连接一键将其域名/IP 写入自定义分流规则并自动踢除旧连接。
- **配置与订阅管理**：真实展现订阅流量与到期信息、切换配置（Retuor 读 `retuor.main.config_file` / OpenClash 读 `openclash.config.config_path`）、导入新订阅链接（Retuor 下自动调用 `updater.sh validate-yaml` 预检并写入 `retuor.@subscription`）、删除停用配置（含关联订阅清理）以及管理自定义规则。
- **内核日志与故障转移看门狗**：内置代理日志查看面板（Retuor 读 `/tmp/retuor.log` / OpenClash 读 `/tmp/openclash.log`）；支持「立即巡检降级」一键测优切线，以及每 **5 分钟**自动运行的高延迟故障转移后台看门狗。

### 3. 文件与外接存储（Files）

- 双源统一浏览：**路由器挂载存储**（默认 `/mnt/data_sdb1`）与 **AList** 挂载网盘。
- 完整文件操作：检索、排序、新建目录、重命名、复制、移动、删除。
- **音视频硬解与远程拖动**：内置 `media_kit`（`libmpv`）播放器支持倍速/手势/字幕；网关基于持久化进程 `ilinkd` + `uhttpd -F` 提供流媒体服务，**局域网与 DDNSTO 远程播放均支持 HTTP `Range` 拖拽**；播放凭据采用 15 分钟路径锁定短时票据。
- **流式下载**：大文件直接流式写入手机 **`Download/idownload`**（Android 10+ 经 MediaStore 写入）。
- **USB 外接存储健康监测与安全管控**：整合 `smartctl`（自动识别 USB 桥接芯片与 `--device=sat` 参数回退）、内核 `/sys/block` I/O 读写与休眠状态统计、`/proc/mounts` 只读异常告警，提供**安全卸载 / 重新挂载 / 缓存落盘休眠**控制。

### 4. 工具与运维诊断（Tools）

- **路由器直连认证架构原理**：针对透明代理环境下 WAN 口直连 Captive Portal 的协议与安全隔离模型设计，详见 [docs/campus_portal_auth_principle.md](docs/campus_portal_auth_principle.md)。
- **下载器集成**：磁链 / 种子直投 `qBittorrent`；视频 / m3u8 链接调用 `yt-dlp` 解析下载，支持任务查看与移除。
- **网络体检（FastNet）**：快速连通性体检、纯 Lua RFC 5780 STUN NAT 类型探测与 IPv6 检测（150 秒长超时保护）。
- **运维诊断中心**：
  - **系统日志查看器**：按 `全部 / iLink / Retuor / OpenClash / DDNSTO / 内核 / AList / qBittorrent / FastNet` 分类过滤 `logread` 与内核日志，支持一键复制（点击 Retuor 服务日志自动带入 `retuor` 筛选）。
  - **端口转发与 WoL**：查看防火墙端口转发规则与 UPnP 动态租约，并支持手动输入 MAC 发送局域网魔术唤醒包。
  - **受控终端**：二次确认后在路由器上执行维护命令（30 秒超时，仅作为应急运维保留）。
- **固件与软件包管理**：先刷新 `opkg update` 再检查可升级包并自动过滤系统 `hold` 锁定组件；支持后台异步一键升级，完成后按升级前快照自动拉起服务。
- **设置与防断连救砖**：
  - DDNSTO 远程 + LAN HTTPS（固定证书 SHA-256 指纹校验）双通道自动回退；
  - DDNSTO 运行态与 LAN TLS 证书到期天数可视化守卫；
  - 网络配置快照、手动/定时回滚保护（救砖窗口未确认自动还原）；
  - 主题（浅色 / 深色 / 跟随系统）与 Liquid Glass 特效开关。

---

## 架构与技术栈

- **客户端**：Android / Flutter 3.47+ / Dart 3.10+、Riverpod、Dio、`media_kit`（`libmpv`）、Custom Shaders / Liquid Glass。
- **路由器网关（`gateway/`）**：
  - 常驻核心 [gateway/ilinkd.lua](gateway/ilinkd.lua)（由 `uhttpd -F` 转发请求，支持单进程 `epoll`/协程风格流式响应与 HTTP `Range`）；
  - 特权助手 [gateway/rpcd/ilink-action](gateway/rpcd/ilink-action)（`root` 运行，通过 `ubusd` ACL 严格限制可调用方法）；
  - 其余全部路由与状态读取均运行在受限非特权账号 `ilink` 下。

```text
lib/ilink/       iLink UI 页面、Riverpod 状态管理与受限网关客户端
lib/             上游 LuCI Mobile 复用底层
gateway/         路由器 Lua 网关（ilinkd / gateway.lua / 模块与 rpcd 助手 / 安装与测试脚本）
docs/            设计文档与技术原理说明
tool/            Android 构建辅助脚本（含双包 arm64-v8a 构建与 android_only_plugins 适配）
test/            客户端单元与 Widget 集成测试
```

---

## 构建（仅 `arm64-v8a`）与双包工作流

### 日常单一公开包构建

```sh
flutter pub get
dart analyze --fatal-infos
flutter test --no-pub
flutter build apk --release --split-per-abi --target-platform android-arm64
```

产物位于 `build/app/outputs/flutter-apk/app-arm64-v8a-release.apk`。

### 公开包 + 私有定制双包自动构建（`tool/build_apks.ps1`）

为了在仓库 `main` 分支完全不含敏感或定制校园网认证代码的前提下，仍能在本地同时产出“不含认证的公开包”和“包含本地私有分支功能的自用包”，可使用 [tool/build_apks.ps1](tool/build_apks.ps1)：

```powershell
# 仅构建当前公开分支（arm64-v8a）
powershell -ExecutionPolicy Bypass -File .\tool\build_apks.ps1

# 同时基于独立 git worktree 分别构建公开包（main）与本地私有分支自用包（例如 local/private）
powershell -ExecutionPolicy Bypass -File .\tool\build_apks.ps1 -PrivateBranch local/private
```

脚本会自动执行：
1. 仅编译 `android-arm64`（`arm64-v8a`）Release APK；
2. 对每个产物自动运行 `zipalign -c -P 16 4` 与 `apksigner verify --verbose --print-certs`；
3. 输出至 `dist/`（已被 `.gitignore` 忽略，不会误提交）：
   - `dist/iLink-v<version>-arm64-v8a-public.apk`
   - `dist/iLink-v<version>-arm64-v8a-private.apk`（指定 `-PrivateBranch` 且分支存在时生成）

> [!TIP]
> Windows 环境下保留了 `tool/android_only_plugins/path_provider_foundation` 覆盖，用于跳过含空格用户目录会失败的 Apple 原生钩子，不影响 Android `path_provider_android` 编译。

---

## 路由器网关部署与验证

安装脚本会创建低权限 `ilink` 账号、配置 `ubus` ACL 与 `ilinkd` 常驻服务，并自动优先从 `retuor`（其次 `openclash`）同步控制器密钥与当前配置路径，**不会**开放 LuCI 或通用 `/ubus`。请先阅读 [gateway/README.md](gateway/README.md) 并在维护窗口手动执行：

```sh
unzip iLink-gateway-v1.5.0.zip -d ilink-new
cd ilink-new/gateway
sh install.sh   # 输出手机端配对 Token 与 LAN 证书 SHA-256 指纹
sh test.sh      # 校验服务状态、认证拦截与路由隔离
```

> 配套推荐：在 NanoPi R3S / iStoreOS 24.10 上可使用 [luci-app-retuor](https://github.com/LERNEN814/retuor) 替代 OpenClash；`iLink v1.5.0` 会自动探测并切换至 Retuor 后端，并支持在 `Mihomo` / `Concord` 双内核间一键切换。

本地测试与代码规范检查：

```sh
dart format --output=none --set-exit-if-changed lib/ilink test
dart analyze lib/ilink test
flutter test --no-pub
sh -n gateway/install.sh gateway/test.sh gateway/ilink.init gateway/ilink-upgrade.sh
lua gateway/test_v120.lua
# 在 OpenWrt/iStoreOS（含 luci.jsonc）上运行：
lua gateway/test_openclash.lua
```
