# Changelog

## v1.5.0 — 2026-12-19

配合 [luci-app-retuor v1.1.0-1](https://github.com/LERNEN814/retuor/releases/tag/v1.1.0-1) 支持 **Mihomo / Concord 双内核可插拔识别与手机端一键切换**。**需要同步更新网关**（新增 `ubus` 方法 `ilink-action switch-core` 与 `POST /v1/openclash/core`）。

- **网关双内核适配**：
  - [gateway/rpcd/ilink-action](gateway/rpcd/ilink-action)：进程探测与系统日志过滤扩展至 `concord`；新增 `retuor_core_state()`，在 `proxy-meta` 中透传 `coreType`、`runningCore`、`installedCores`；新增 `switch-core`（严格白名单 `mihomo | concord`、二进制存在校验、重启失败自动回滚回原内核）。
  - [gateway/openclash.lua](gateway/openclash.lua)、[gateway/gateway.lua](gateway/gateway.lua)、[gateway/ubus-acl.json](gateway/ubus-acl.json)：暴露 `POST /v1/openclash/core` 并在 `/v1/openclash/status`（及 `overview`）下发可选双内核字段；授权 `ilink` 调用 `switch-core`。
  - [gateway/systeminfo.lua](gateway/systeminfo.lua)：`mihomo` 与 `concord` 均识别为 `Retuor` 运行中。
- **客户端 UI 与模型**：
  - [lib/ilink/ilink_feature_models.dart](lib/ilink/ilink_feature_models.dart) / [lib/ilink/ilink_feature_api.dart](lib/ilink/ilink_feature_api.dart)：`OpenClashData` 新增 `coreType`、`runningCore`、`installedCores` 与 `supportsCoreSwitch` / `coreVersionLabel`；新增 `OpenClashService.switchCore()`。
  - [lib/ilink/proxy_page.dart](lib/ilink/proxy_page.dart)：顶部「核心」展示内核名与版本；在「配置 → 运行模式」卡片中，检测到 Retuor 双内核均已安装时显示 **`代理内核` 分段开关（`Mihomo` / `Concord`）**（切至 `Concord` 附 `jp_home` OpenVPN 已知限制提示），对 OpenClash 或老网关自动隐藏。
- **测试与发布**：
  - 扩充 [gateway/test_openclash.lua](gateway/test_openclash.lua)、[gateway/test_v120.lua](gateway/test_v120.lua) 与 [test/ilink_feature_pages_test.dart](test/ilink_feature_pages_test.dart)；发布 `iLink-v1.5.0-arm64-v8a-public.apk`、`iLink-gateway-v1.5.0.zip` 与 `SHA256SUMS-v1.5.0`。

## v1.4.0 — 2026-12-19

原生适配 [luci-app-retuor](https://github.com/LERNEN814/retuor) 并实现 **Retuor / OpenClash 双后端自动探测**。**需要同步更新网关**（新增 `ubus` 方法 `ilink-action proxy-meta` 与对应 `ubus-acl.json` 授权）。

- **网关双后端适配（保留全部 `/v1/openclash/*` 路由向后兼容）**：
  - [gateway/openclash.lua](gateway/openclash.lua)：新增带 5 秒缓存的 `proxy_meta()`（调用 `ilink-action proxy-meta`，失败时按 `/proc` 与 UCI 回退），避免非 root 的 `ilink` 账号无法读取 `0600` 权限的 `/etc/config/retuor`；`status()` 与 `configs()` 新增 `backend` 字段并动态读取配置目录、控制器端口及错误提示；切换配置/服务时自动失效缓存。
  - [gateway/rpcd/ilink-action](gateway/rpcd/ilink-action)：新增 `use_retuor()`、`proxy_cfg()` 与只读 `proxy-meta`；自动适配 Retuor 配置目录（`/etc/retuor/config`）、自定义规则（`/etc/retuor/custom/rules.list` + `retuor.main.enable_custom_rules`）、日志（`/tmp/retuor.log`）、订阅（`retuor.@subscription` 的 `url`/`ua`/`enabled` 及 `updater.sh validate-yaml` 校验）、代理端口/认证（`mixed_port`、`proxy_auth`/`auth_user`/`auth_pass`）、`service-control` 与 `start_upgrade`（`retuor` + `mihomo`）、`switch-config`（同步 `/etc/ilink/clash_config`）与系统日志过滤（新增 `retuor`，`openclash` 过滤在 Retuor 模式下兼容匹配 `retuor`/`mihomo`）。
  - [gateway/systeminfo.lua](gateway/systeminfo.lua)：服务项 `id="openclash"` 按 `mihomo`/`clash` 进程与 UCI 状态下发 `label: "Retuor"` 或 `"OpenClash"`。
  - [gateway/ubus-acl.json](gateway/ubus-acl.json) 与 [gateway/install.sh](gateway/install.sh)：为 `ilink` 新增 `proxy-meta` ACL；安装脚本优先从 `retuor` 同步 `/etc/ilink/clash_secret` 与 `/etc/ilink/clash_config`。
- **客户端 UI 与模型适配**：
  - [lib/ilink/ilink_feature_models.dart](lib/ilink/ilink_feature_models.dart)：`OpenClashData` 新增可选 `backend` 字段与 `backendLabel` getter。
  - [lib/ilink/proxy_page.dart](lib/ilink/proxy_page.dart) / [lib/ilink/dashboard_page.dart](lib/ilink/dashboard_page.dart)：将界面标题、弹窗与提示文案动态切换为 `Retuor` / `OpenClash`（未加载时回退为 `代理`）；点击 Retuor 服务日志自动带 `initialFilter: 'retuor'`。
  - [lib/ilink/ilink_ops.dart](lib/ilink/ilink_ops.dart)：系统日志筛选器新增 `('retuor', 'Retuor')`。
- **测试与文档**：
  - 扩充 [gateway/test_openclash.lua](gateway/test_openclash.lua)（修复在已部署设备上 `require` 命中旧模块的问题并新增 Retuor `proxy-meta` 测试）、[gateway/test_v120.lua](gateway/test_v120.lua)（Retuor 探测、订阅解析与停机状态测试）与 [test/ilink_feature_pages_test.dart](test/ilink_feature_pages_test.dart)（`Retuor` 标签渲染用例）；
  - 全面更新 `README.md` 与 `gateway/README.md`，发布 `iLink-v1.4.0-arm64-v8a-public.apk`、`iLink-gateway-v1.4.0.zip` 与 `SHA256SUMS-v1.4.0`。

## v1.3.0 — 2026-12-11

架构原理文档补充、项目说明重构与 `arm64-v8a` 双变体构建工具链升级。**本版本 GitHub Release 仅提供功能说明与原理文档，不提供 APK 下载。**

- **路由器直连 Captive Portal 原理文档**：
  - 新增 [docs/campus_portal_auth_principle.md](docs/campus_portal_auth_principle.md)，系统整理在透明代理环境中基于 WAN 口直连（`--interface` + `--noproxy '*'`）实现 Portal 认证的状态机、双重 `encodeURIComponent` 提交规范、`0600` 凭据隔离及 3 分钟幂等保活设计原理（完全脱敏，不含具体学校标识、内网地址或特定客户端代码）。
- **`README.md` 全面重构**：
  - 同步补充 `v1.1.0` 至 `v1.3.0` 的全部功能说明（Liquid Glass、`ilinkd` 常驻网关与双端 `Range` 拖动、设备策略、规则回写、故障转移看门狗、USB 存储健康监测、日志与 WoL/端口转发、DDNSTO/TLS 证书守卫等），移除过时表述。
- **`arm64-v8a` 单架构规范与双包构建脚本**：
  - 统一客户端默认 Release 构建仅针对 `arm64-v8a` 架构；
  - 新增 [tool/build_apks.ps1](tool/build_apks.ps1)，支持通过独立 `git worktree` 在同一构建流程中安全产出公开版 `public` 与本地私有分支 `private` 两份已校验签名的 `arm64-v8a` APK（存放于本地被忽略的 `dist/` 目录）。

## v1.2.0 — 2026-12-11

路由器协同控制闭环、外接存储健康守护与运维救砖增强。**需要更新网关**（`v1.2.0` 新增 `ilink-action` 控制方法与网关路由）。

- **网络与分流控制闭环**：
  - 首页「设备」支持点击设备配置强制直连 / 强制代理 / 一键断网 / 带宽限速（`nftables` + OpenClash 自定义规则同步），并支持一键发送 Wake-on-LAN 唤醒包；
  - 代理页「连接」支持一键将任意连接域名/IP 写入自定义分流规则并踢除旧连接；
  - 代理页新增「立即巡检降级」与 5 分钟后台自动故障转移看门狗；支持导入订阅配置、删除停用配置、管理自定义规则列表及查看 Mihomo 内核日志；
- **外接 USB 存储健康监测与安全管控**：
  - 文件页新增「外接存储健康」卡片，结合 `smartctl`（自动识别 USB 桥接兼容性）与内核 `/sys/block` I/O 统计及 `/proc/mounts` 只读监测，提供安全卸载、重新挂载与缓存落盘/休眠操作；
- **运维可观测性与无痛救砖**：
  - 修复 `ddnstod` 服务进程检测，首页「服务」支持 6 大核心服务一键启动/停止/重启与直达日志；
  - 工具页新增「系统日志」（按服务过滤 `logread`）与「端口转发与唤醒」（防火墙转发 + UPnP 租约 + 手动 WoL）；
  - 设置页新增「DDNSTO 与网关证书」卡片，实时核对隧道状态、证书剩余有效期、SHA-256 指纹一致性及免令牌配对摘要复制。

## v1.1.1 — 2026-12-11

细节修复与网关体检/更新增强版。**建议更新网关**（放宽 `uhttpd` 超时并新增多源 UDP STUN 回退与自动刷新 `opkg` 索引）。

- **网络体检修复**：将 `uhttpd -F` 的网络超时从 30s 放宽至 150s（`fastnet.lua` 放宽至 120s），解决 `快速体检` 在 ~46s 时被网关掐断返回 503 的问题；新增纯 Lua RFC 5389/5780 UDP STUN 多源探测回退（优先 `stun.miwifi.com` / `stun.cloudflare.com`），解决内置 `stun1.ddnsto.com` 超时问题并完整展示公网映射与 IPv6 状态；
- **软件包更新修复**：网关 `updates` 接口在 `/tmp/opkg-lists` 为空或过期时自动执行 `opkg update` 后再汇总可更新软件包，客户端同步区分「尚未检查」「已是最新」与「N 个可更新」；
- **顶栏刷新按钮重绘**：重写圆形质感 `ILinkRefreshButton` 与对齐的 `ILinkGlyphs.refresh`，修复圆弧与箭头错位分离问题；
- **代理规则组排序优化**：`orderedProxyGroups` 将「最终出口」分组置顶在第一位，方便切换常用出站节点。

## v1.1.0 — 2026-12-10

全面性能优化、安全与交互修复、以及 Liquid Glass UI 重塑。**需要更新网关**（常驻守护进程 `ilinkd.lua` + `uhttpd -F`）。

### 网关架构与连接提速

- 新增非特权常驻 Lua HTTP/1.1 守护进程 `gateway/ilinkd.lua`，挂在 `uhttpd -F` 后方：消除逐请求 CGI 进程派生风暴，激活内存级 ubus/AList 会话复用与全局限流，并同时解锁 LAN 与 DDNSTO 远程播放的 HTTP Range 拖动；
- 新增 `/v1/dashboard` 单往返聚合端点；`systeminfo.lua` 改为纯 Lua 读取 `/proc/net/dev` 与 `/proc`，消除高频子进程派生；
- `rpcd/ilink-action` `ipcheck` 并行查询并缓存 45 秒；`files/upload-raw` 直接落盘目标磁盘并原子重命名，不再占满 `/tmp` 内存；
- 客户端 `ILinkGatewayClient` 持久化复用 `Dio` 连接池、增加 1.8s LAN 快速超时与 60s 冷却记忆、修复仅配 LAN 与 HTML 502 错误解析、禁止非幂等 POST 跨通道重放。

### 安全与交互修复

- 修复 `files/stream` 设备令牌分支跳过 `canonical()` 沙箱的任意文件读取漏洞；
- 修复网络配置回滚看门狗目标错误与 shell 优先级错误，并加入实时倒计时；
- 补齐 `openclash/mode` 实现；修复 `alist.lua` 重复代码块与 401 刷新；修复 `downloader.lua` 完成态匹配与任务清理；修复 `ilink-upgrade.sh` 并发锁与状态判定；
- 修复切换 Tab 销毁 `IndexedStack` 全部状态、主题索引映射错位、设置页编辑/清除不退栈、服务卡片展开逻辑反转、视频错误流未监听、下载进度无节流导致 Android 13+ 反复弹权限、文件覆盖与返回栈等问题；
- 清理 132 个未使用的历史 LuCI Mobile 遗留文件与冗余依赖。

### Liquid Glass UI 重塑

- 新增 Impeller SDF 折射与色散着色器 `shaders/liquid_glass.frag` 与 `ILinkGlassSurface`、`ILinkSpringPress`、非阻塞 Liquid Glass 通知横幅与骨架屏；
- `ILinkPage` 升级为滚动收起悬浮 Liquid Glass 顶栏、支持下拉刷新与子页返回按钮；消除双层阴影套娃卡片，统一矢量图标，流量图升级为平滑三次贝塞尔渐变曲线；
- 代理页改为 2 列舒适节点卡片与按组批量测速；文件页新增路径面包屑、修改日期与图片缩放；终端页改为全高弹性布局与快捷命令条。

## v1.0.1 — 2026-11-15

掉盘检测。**需要更新网关**（新增 `files/storage` 端点）。

### 背景

USB 磁盘被拔出或掉盘后，`/mnt/data_sdb1` 只剩路由器闪存上的残留目录，
文件页会把它当成真实内容展示——用户可能误删残留，也看不到「盘没了」的真相。

### 改进

- 网关新增 `files/storage`：读 `/proc/mounts` 判断共享目录是否真的挂载了磁盘，
  在线时返回设备名与容量；
- 文件页（路由器存储）进入或刷新时**先检测再列目录**：
  掉盘时显示红色横幅「存储设备未挂载」与说明，隐藏重命名/删除入口，
  并提供「重新检测」；
- AList 源在报出「storage not found / no such file」时显示同一横幅
  （AList 的存储后端指向同一块盘）；
- 重新插入磁盘后点「重新检测」即恢复。

## v1.0.0 — 2026-11-12

功能终版。**无需更新网关**（与 v0.9.2 完全一致）。

### 功能总览

| 页面 | 能力 |
|---|---|
| 概览 | 出口 IP 纯净度（类型/等级/评分/风险标记）、实时流量双色平滑曲线（1 秒采样、峰值自适应）、系统信息、内存/负载、服务状态、在线设备、网络接口（可折叠） |
| 代理 | OpenClash 启停/重启、模式切换、代理组与节点三列卡片、一键测速（6 路并发、逐个点亮）、连接列表与断开、配置列表（订阅流量条 + 切换） |
| 文件 | 路由器存储与 AList 双来源、预览（mpv/文本/图片）、无上限下载到 `Download/idownload`（逐文件进度）、无上限上传、重命名/复制/移动/删除 |
| 工具 | 下载器（磁链→qBittorrent、视频→yt-dlp）、网络体检、终端（root、64 KB 截断）、固件检查 + 应用一键更新（保留服务重启） |
| 设置 | 连接信息、网络配置回滚（120 秒看门狗）、外观（主题/Glass）、清除本机配置 |

### 安全模型

固定业务接口 + 白名单参数；特权动作经 `rpcd` 助手执行，`ubusd` ACL 只放行 `ilink`；
文件接口限定 `/mnt/data_sdb1`；播放使用 15 分钟单文件票据；写操作与危险操作二次确认。
终端是唯一例外——等同于 SSH，仅受设备令牌保护。

### 本版改动

- 版本号定为 1.0.0，功能冻结；
- README 更新验证项数（527 项测试）并注明终版与签名说明；
- 公开仓库敏感信息审计通过（当前文件与全部提交历史均无凭据、令牌、个人域名）。

## v0.9.2 — 2026-11-12

代码审查后的精简。**需要更新网关**（新增 `ilink_util.lua`）。

### 死代码

- 删除 `cycleTheme` / `toggleGlass`（v0.7.2 改用分段开关后已无调用者）；
- 删除 `WirelessNetwork` 模型、`ILinkData.wireless` 字段及解析（v0.7.2 移除无线卡片后无人消费）。

### 网关去重

- 新增 `gateway/ilink_util.lua`：`shell_quote`、`temp_path`、`valid_name`、
  `encode_file`、`decode_to`、MIME 表统一一处。
  `files.lua`、`alist.lua`、`downloader.lua`、`ilink-streamd.lua` 改为引用它，
  删掉各自的副本；
- `urlcode.lua` 补上 `unescape` 与 `query_value`，取代 `gateway.lua`、
  `files.lua`、`ilink-streamd.lua` 里三份各自的 percent-decode；
- `gateway.cgi` 补 `package.path`（共享模块从 CGI 入口也要能解析）。

### 客户端拆分

- `ilink_home.dart` 1047 → **144 行**，只保留导航外壳；
- 概览拆到 `dashboard_page.dart`（301 行），工具拆到 `tools_page.dart`（619 行）。

### 测试

- 新增 6 项：通知 ID 映射、无平台通道时不抛异常、权限异常不中断传输、
  `ExecResult.truncated` 默认值、快照时间戳换算。

## v0.9.1 — 2026-11-12

工具页整理。**纯客户端改动，网关不用更新。**

### 工具页

- 删除重复的**连接卡片**（连接信息只保留在设置页）；
- 新增**长条设置入口**，位于所有卡片上方，点开进设置页（取代原来的右上角齿轮）；
- 卡片顺序调整为：**终端 → 下载 → 网络体检 → 固件与应用更新**。

### 设置页

- 新增**网络配置回滚**卡片（从工具页搬入，与其他配置项归在一起）。

## v0.9.0 — 2026-11-11

通知栏任务、设置拆页、上传无上限、网络配置回滚。**需要更新网关**。

### 通知栏传输任务

下载、应用升级在通知栏显示进度，完成后转为完成/失败通知。
走自建平台通道（`ilink/notify`），不引入新插件；Android 13+ 首次使用时请求通知权限。

### 终端输出截断

网关把命令输出写到临时文件并只回传前 **64 KB**，附 `truncated` 标记；
终端页提示「输出超过 64 KB，只显示前面部分」。此前 `cat` 大文件会把整份输出
一路塞进 JSON、CGI 管道和 UI。

### 设置拆页

外观（主题 / Liquid Glass）、连接信息、清除本机配置、版本信息移到独立**设置页**，
从工具页右上角齿轮进入。工具页只剩对路由器生效的操作。

### 上传解除 32MB（路由器存储）

新增原始体上传通道 `files/upload-raw`（专用 CGI，不走 JSON）。
上传按块流式落盘，实测 20 MB 用时 1.3 秒、字节一致。
AList 上传仍走 base64，保留 32MB 上限。

### 网络配置回滚

工具页新增卡片：给 `/etc/config/network` 拍快照（保留最近 5 份）、一键恢复。
恢复后**自动看门狗**：120 秒内没有点「保持当前配置」，路由器自动退回原文件并重载网络
——防止改错 LAN 配置后彻底失联。

### 其它

- 流量看板标题右侧显示**峰值速率**，一眼能读出曲线尺度；
- 代理节点卡片改为**三列**，内边距与字号同步收紧。

## v0.8.1 — 2026-11-11

播放器可播、可拖动。**需要更新网关**（新增 `ilink-streamd.lua` 与 8444 端口）。

### 修复：播放器进得去但无法播放

`Player` 在 libmpv 尚未启动完成时调用 `platform.setProperty()` 会抛异常，
而 `_open()` 里没有捕获，导致后面的 `open()` 根本没执行——界面在、画面黑。

改为把 `tls-verify=no` 作为 **media extras** 随文件一起下发（连接前生效），
并对整个打开流程加错误捕获，失败时在播放器上直接显示原因。

### 新增：独立流媒体进程，Range 与拖动可用

uhttpd 的 CGI 环境变量是**编译期固定白名单，不含 `Range`**，所以网关永远收不到
分段请求。现在拆出一个专用进程：

```text
mpv → https://<LAN>:8444/s?ticket=…（TLS 由 uhttpd 终止）
    → -F 原始流转发 → 127.0.0.1:8092（ilink-streamd.lua，nixio 实现）
    → 解析 Range，返回 206 + Content-Range，逐块推送字节
```

- `ilink-streamd.lua`：每连接一个子进程，支持 `GET`/`HEAD`、多段并发、
  416 越界、403 坏票据；
- 8444 只监听 LAN IP，TLS 复用网关同一套证书；
- 票据机制不变（15 分钟、单文件、过期自动清理）；
- DDNSTO 远程播放仍走 CGI 路由（无 Range），本地局域网播放走 8444（可拖动）。

真机实测（LAN 8443 取票、8444 播放）：

```text
Range bytes=500000-500999 → 206, Content-Range: bytes 500000-500999/181266960
全量                       → 200, 181,266,960 字节
并发 3 段                  → 各 206 正确
坏票据                     → 403
```

## v0.8.0 — 2026-11-11

修复预览与下载，重写文档，精简代码。**需要更新网关**。

### 修复

- **下载 HTTP 404**：网关的令牌分支从未把 `?path=` 写进 `STREAM_PATH`，
  于是回退到存储根目录、`stat` 到目录后返回 404。现已按路径校验并流式返回
  （真机 173MB 完整下载，字节级一致）。
- **播放器空白**：`main()` 缺少 `MediaKit.ensureInitialized()`，libmpv 未初始化，
  播放器有壳无画面。已补；同时修正 mpv 的 TLS 选项名（`tls-verify`）。

### 代码精简

- 网关客户端把三处重复的「逐 endpoint 重试」循环收敛为一个 `_perEndpoint` 助手；
- 文件页三张扩展名表（可预览 / 可播放 / MIME）合并为一张 `_mimeTypes`，
  分类从 MIME 派生，新增类型只改一处；
- 删除未被调用的 `streamTicket()`（`videoStreamUrl()` 自行签发票据）。

总代码量：`ilink_api.dart` 373 行（少 1 个重复循环），`files_page.dart` 758 行。

### 文档

`README.md` 重写：删除 v0.1 / v0.2 的历史功能清单，改为按页面完整说明当前能力，
补充安全模型、已知限制（视频回退拖动、AList 上限、固件检查语义）与验证命令。

## v0.7.5 — 2026-11-11

视频预览与无上限下载。**需要更新网关**（新端点 `files/stream`、`files/stream-ticket`）。

### 1. 一键测速：逐节点渐进显示

测速改为 6 路并发的单节点探测池：一个节点测完立刻亮出它的延迟，
不再等最慢的节点把整批结果憋回来。同组共享的节点只测一次。

### 2. 文件点击改为「预览 / 下载」二次确认

点文件不再直接下载，先弹确认框：

- **预览**：视频/音频用内置 **mpv 播放器**（media_kit，libmpv 内核）全屏播放；
  文本/图片沿用原预览；其他类型灰色不可预览。
- **下载**：流式保存到手机 **Download/idownload** 文件夹（系统下载目录可见）。

### 3. 下载大小限制解除（路由器存储）

新增网关流式端点 `files/stream`：原始字节 + Content-Length，
**不再有 32MB 上限**——真机实测 173MB 视频完整传输、字节级一致。
下载先写入系统临时目录，完成后经 MediaStore（Android 10+，无需权限）
落入 `Download/idownload`；Android 9 及以下走旧版存储权限。

> AList 下载仍走网关 base64 通道，保留 32MB 上限（代理流量无上限会拖垮路由器内存）。

### 4. 下载转圈收敛到对应文件

下载状态按文件路径记录：只有正在下载的那一行显示转圈/百分比，
其他行不受影响。此前是页面级标志，同目录所有行一起转。

### 安全设计：流媒体票据

mpv 进程不持有长期设备令牌。播放 URL 使用**短时（15 分钟）、路径锁定**的
一次性票据（`files/stream-ticket`），即使被局域网中间人截获，
损失也被限定为单个文件、15 分钟内。票据由设备令牌换取，过期自动清理。

## v0.7.4 — 2026-11-10

代理页四项改进。**需要更新网关**（新端点 `openclash/group-delay`）。

### 1. 一键测速

代理页新增按钮：一次调用 Clash 内核的 `/group/{name}/delay` 接口，
当前配置的**所有分组所有节点并发实测**。25+ 节点约 8 秒完成
（此前逐个点击，每节点一次往返）。

### 2. 停止后可从 App 启动

此前页面完全依赖 Clash 控制器接口，服务一停整页只剩报错，启动按钮
在数据卡片里永远渲染不出来。现在服务无响应时显示独立卡片，
带「启动服务」（启动后自动轮询直到控制器就绪）和「重新加载」。

### 3. 当前配置以 uci 为准

网关不再读快照文件 `/etc/ilink/clash_config`，改读
`uci openclash.config.config_path`——这是 OpenClash 实际加载的配置。
LuCI、SSH 或任何终端里切换的配置，App 刷新时都会如实显示；
App 内切换后也立即显示新配置，不再等重启完成。

### 4. 测速更快、更稳

- 测速 URL 从 `https://` 改为 `http://www.gstatic.com/generate_204`，
  不再做 TLS 握手，实测延迟降低约 100-500ms，也不再因证书问题超时；
- 超时上限 5000ms → 8000ms；
- 整组并发测速本身就是成功率提升：慢节点不再被逐个串行排队。

## v0.7.3 — 2026-11-10

出口 IP 纯净度检测与平滑曲线。**需要更新网关**（新端点 `openclash/ipcheck`）。

### 概览：出口 IP 卡片

放在实时流量卡片上方，展示当前代理节点的出口地址与其信誉：

- IP、国家与城市、归属组织与 ASN；
- 类型标签：原生家宽 / 移动网络 / 商业宽带 / 机房 IP；
- 等级与评分：良好 / 一般 / 风险，附 0-100 评分；
- 风险标签：代理标记、VPN 标记、Tor 出口、滥用记录；
- 「重新检测」按钮，数据来源（ipapi.is / ipquery.io / ident.me）写在卡片里。

机制移植自 FlClash 的 `ip_quality`：先通过代理读取真实出口 IP，
再用公开库查询该 IP 的类型与风险标记。FlClash 只给三级结论，
评分是 iLink 自己按类型与标记推导的，卡片里注明了来源。

### 概览：流量曲线改为平滑弧线

采样点之间用三次贝塞尔连接，控制点取相邻点中点，
所以曲线不会冲出数据范围——尖峰不会被画得比实测更高。

## v0.7.2 — 2026-11-10

流量看板、终端、界面收尾。**需要更新网关**（新端点：`system/traffic`、`system/exec`、`system/firmware`）。

### 概览

- 新增**实时流量看板**：1 秒采样 WAN 计数器，下行/上行画在同一坐标系，
  两条曲线用主题色区分，纵向按最近 60 个采样的峰值自适应，
  计数器回绕或路由器重启时回落为 0 而不是画尖刺。
- 删除**无线网络**卡片与系统信息里的对应行（TP-Link 方案已放弃）。

### 工具

- **固件**列现在两个按钮：「检查固件更新」比较系统组件版本并给出结论，
  「打开固件升级」跳系统浏览器到 LuCI 刷写页。
- **应用**列只列真正能一键升级的包。iStoreOS 用 `hold` 锁定的
  luci-*/openssl/base-files 等（当前 20 个）不再出现，界面显示「N 个由系统锁定」。
- 新增**终端**入口：二次确认后进入，命令以 root 执行（30 秒超时），
  输出可选中复制。
- 「清除本机配置」保持原有二次确认，未改动。
- 外观的两个选项改为左右分段开关（浅色/深色/跟随；标准/关闭）。

### 导航

- 切换标签页时新页面从行进方向滑入并淡入（260ms），不再硬切；
  `IndexedStack` 保留，各页状态与滚动位置不丢。

## v0.7.1 — 2026-11-09

更新页拆分与配额快照。**需要更新网关**。

### 固件 / 应用两列

- **固件**列：显示当前版本，按钮用系统浏览器打开 LuCI 固件页面；
  应用不下发任何固件指令。
- **应用**列：检查可更新包，支持一键更新；更新期间显示状态与日志尾部。
- 一键更新会把升级前**正在运行**的服务（OpenClash/AList/Aria2/qBittorrent/FastNet/DDNSTO）
  在完成后自动重启。

### 配置流量快照

- 订阅流量在使用后**保留在内存快照**中，切换页面、返回代理页仍显示上次数据；
- 只有手动点刷新（或之后接入的定时刷新）才会覆盖。

### TP-Link 无线客户端：已放弃

实测结论：TL-XDR3060 的本地管理依赖浏览器执行动态脚本，
`/cgi-bin/luci/;stok=...` 一律 302 到 `tplogin.cn:80`，同一 URL 还会返回不同长度
（0 字节 / 12KB）。在路由器上复刻等于内嵌浏览器引擎，既臃肿也不稳定，
按约定不做，保留现有基于 ARP 的设备列表。

## v0.7.0 — 2026-11-09

下载器、服务总览、更新检查与 CI 收尾。**需要更新网关**。

### 下载器（工具页）

- 单一输入框：粘贴视频链接、m3u8、磁力链接或 `.torrent`。
- 自动分流：磁链/种子 → **qBittorrent**（保存到 `/mnt/data_sdb1/download`）；
  视频链接 → **yt-dlp**（保存到 `/mnt/data_sdb1/video`）。
- 复用你已有的 `/mnt/data_sdb1/bin/yt-dlp`，不改动 Telegram bot 及其状态。
- 任务列表显示进度与状态，可单独移除（视频任务按 pid 结束进程）。

### 服务总览（概览折叠卡片）

- 显示 OpenClash / AList / Aria2 / qBittorrent / FastNet / DDNSTO 的运行状态。
- 进程名与 init 名不同（`clash`、`aria2c`、`qbittorrent-nox`、`FastNet`），已按实际进程匹配。

### 固件与应用更新（工具页）

- 检查可升级包，显示数量与前 8 个名称。
- `opkg` 需要 root，因此经 ACL 受限的 rpcd 助手以只读方式执行。

### CI

- `release.yml` 改为**仅手动触发**：它继承自上游、包含 iOS 构建，且需要签名密钥，
  每次打 tag 都会失败并发送邮件。`ci.yml` 保留。

### 环境调整（已执行）

- qBittorrent 的 `WebUI\LocalHostAuth` 由 `true` 改为 `false`（经 uci），
  使本机网关能免密调用其 API；备份位于 `/root/Configs/qb/qBittorrent/config/qBittorrent.conf.bak.*`。

### 验证（真机）

- 磁链提交 → qBittorrent 任务出现（`metaDL`），随后从列表移除。
- m3u8 链接 → yt-dlp 开始下载到 `video/`（测试后已终止并清理）。
- 非法 scheme（`ftp://`）被拒。
- 服务状态 6/6 正确（DDNSTO 未运行为真实状态）。
- 更新检查返回 80 个可升级包。

## v0.6.0 — 2026-11-09

设备过滤、配置流量与 CI 修复。**需要更新网关**。

### 设备列表

- 概览的设备数由 24 修正为真实的 5 台。
- 只保留位于 LAN 子网内的邻居：排除 docker 网桥（`02:42:*`）、隧道/CGNAT 对端、
  路由自身地址与重复条目；租约表用于补齐缺失的主机名。
- 子网掩码按 ubus 返回的前缀长度解析（此前被当作点分格式，导致过滤失效）。

### 配置流量

- 配置列表改为逐条显示：名称、使用中标记、余量、到期时间。
- 每条右侧新增刷新按钮：向订阅源读取 `subscription-userinfo`，
  显示已用/总量与进度条（超过 90% 变红）。
- 订阅未提供该头时如实显示「订阅未提供流量信息」，不伪造数据。
- 订阅地址不离开路由器；由 rpcd 特权助手取数，只回传数字。

### CI

- 修正 4 个文件的 `dart format` 差异。
- CI 的 Flutter 版本由 3.47.1 对齐到本机的 3.47.9，避免版本差异导致的假失败。
- 本地已通过 `dart format --set-exit-if-changed`、`flutter analyze --fatal-infos`、
  `flutter test`（511 项），与 CI 三步一致。

## v0.5.1 — 2026-11-09

AList 接入。**需要更新网关**。

### 文件页

- 新增来源切换：**路由器存储 / AList**。
- AList 侧支持：浏览（含虚拟根下各存储）、新建文件夹、上传、重命名、删除、下载。
- AList 数据与本地存储分开维护路径与返回层级，互不干扰。
- 路由器存储专属的「复制/移动」在 AList 下隐藏。

### 网关

- 新增 `alist/{list,mkdir,rename,remove,upload,download}`，固定路径。
- 凭据只存于路由器 `/etc/ilink/alist_credentials`（root:ilink 0640），
  App 不保存 AList 密码，也不经手任何凭据。
- token 在网关内缓存 1 小时；路径拒绝 `..`、反斜杠与控制字符。
- 上传上限 32 MB；下载经本机 `raw_url` 取回后转 Base64。

### 验证（真机）

- 登录成功，账号为非管理员（role 0），根目录仅见授权存储。
- 六个接口逐一通过：list / mkdir / upload / download / rename / remove。
- 越权路径 `/../etc` 被拒。
- 实测根目录 1 项、`/video` 42 项，上传 12 字节与下载内容一致。

## v0.5.0 — 2026-11-09

FastNet 网络体检接入。**需要更新网关**。

### 工具页

- 新增「网络体检」卡片：快速体检 / NAT / IPv6 三个入口。
- 快速体检展示延迟与抖动、上下行速率、NAT 与 IPv6 结论，并附最近日志。
- 失败时显示原因（例如 `stun timeout`），不会静默失败。

### 网关

- 新增 `GET /v1/fastnet/{quick,nat,ipv6}`：代理本机 FastNet 服务
  （`127.0.0.1:3200`），路径固定、不接收调用方参数。
- FastNet 的 SSE 流在网关内收集后返回精简 JSON（摘要 + 最多 40 行日志），
  手机侧无需长连接。
- `/api/nat` 返回普通 JSON，与流式接口分开解析。

### 图标

- 新图标按反馈缩小：自适应前景 62% → 50%，传统图标 78% → 70%，
  避免「S」被遮罩裁到。

### 验证

- Flutter 测试 511 项通过，新增 FastNet 解析契约测试。
- 真机：`quick` 返回 ping 33.9 ms / 下行 530 Mbps / 上行 865 Mbps；
  `nat` 正确返回 `stun timeout`；`ipv6` 日志完整。

### 范围说明

- AList 接入需要先创建一个仅限指定目录的受限账号，未完成前不纳入本版。

## v0.4.0 — 2026-11-09

代理数据链路优化。**需要更新网关**。

### 网关

- 新增 `GET /v1/openclash/overview`：状态与代理组在一次往返内返回。
- 代理组响应裁剪：移除内核原始的 `history` 与 `all` 字段，只保留手机渲染所需字段。
  实测 61.6 KB → 36 KB，请求数 2 → 1。

### 客户端

- 应用图标更换为新的 iS OS 标记（白底自适应 + 单色层），版本号不变。
- 代理页优先调用 `overview`；遇到旧网关（404）自动回落到 `status` + `groups`。

### 验证

- Flutter 测试 511 项通过。
- 网关单测：新增 overview 结构与裁剪断言（无 `history`/`all`）。
- 真机：`overview` 0.09 s / 36 KB，20 个组 420 个节点；裁剪后节点列表仍完整。
- 修复裁剪引入的缺陷：`group.all` 被移除后节点列表曾变为空，改为遍历原始对象。

## v0.3.1 — 2026-11-09

纯客户端体验优化，网关无需更新。

### 速度

- 代理页 `status` 与 `groups` 改为并行请求，省掉一次往返。
- 连接列表改为**按需加载**：只有切到「连接」页才请求这块最大体积的数据。
- 代理页数据缓存在控制器中（15 秒），再次进入直接渲染，不再转圈。
- 启动不再阻塞：先显示界面，再后台拉取；失败也能进入并看到错误。

### 交互

- 四个标签页改为保活（IndexedStack）：切换回来不再重建页面，滚动位置与「代理/连接/配置」子页签都保留。

### 验证

- Flutter 测试 511 项通过，新增：暖缓存不发请求、加载后写入快照、连接页只加载一次。

## v0.3.0 — 2026-11-09

### 代理

- 代理组顺序：**节点选择 → 自动选择 → 其他 → GLOBAL 最后**（按你的要求）。
- 运行模式切换：规则 / 全局 / 直连，均有二次确认。
- 服务控制：启动 / 重启 / 停止，停止为破坏性操作，需确认。
- 配置切换：列出 `/etc/openclash/config` 中的配置，标出使用中的一项；
  切换会重启 OpenClash 并提示网络短暂中断。

### 文件

- 点击文件预览：文本直接显示，图片内嵌显示，其它类型提示下载。
- 长按菜单新增：复制到…、移动到…、下载。
- 上传：调用系统文件选择器，上限 32 MB，重名时询问是否覆盖。

### 网关

- 新增接口：`openclash/{configs,mode,service,switch-config}`、
  `files/{upload,copy,move,preview}`。
- 启停与配置切换通过 **rpcd 特权助手** `ilink-action` 执行：
  rpcd 以 root 运行、ubusd ACL 只放行 `ilink` 的这两个方法，
  参数白名单校验（操作枚举、配置名正则且必须真实存在），不经 shell 拼接。
- 文件编解码改用系统自带 `openssl`（本机无 `/usr/bin/base64`）。

### 验证

- Flutter 508 项测试通过。
- 网关单测：认证/路由/限流、OpenClash 分块 HTTP 与参数过滤、文件路径隔离与复制移动上传预览。
- 真机 iStoreOS 24.10.8：配置列表、模式切换、配置切换（重启后 running=true）、
  上传/预览/下载、`../etc` 与非法配置名均被拒绝、`ilink` 可调用特权助手。

## v0.2.1 — 2026-11-09

### 修复

- 页面标题与首张卡片重叠：内容区现在预留「状态栏 + 页面栏」高度。
- 概览指标区上方的异常空白：改用确定性两列布局，移除嵌套 GridView。
- 只填写局域网地址时被误判为「请填写 DDNSTO 地址」；现在 LAN 或远程填其一即可。
- 概览挂载点解析对非数组返回值做了防御，避免文件页布局异常。

### 变更

- 概览中的 **设备**、**无线网络**、**网络接口** 改为可折叠卡片，默认收起，标题处显示摘要。
- 全页面顶部区域改为两种模式：静止在顶部时内容位于状态栏下方、顶栏不透明；
  上滑超过阈值后顶栏淡出、状态栏透明、内容延伸至状态栏下方；回到顶部自动恢复。

## v0.2 — 2026-11-09

### 新增

- 底部导航调整为 **概览 / 代理 / 文件 / 工具**；原「客户端」「网络」并入概览卡片。
- **代理页**：OpenClash 运行状态、核心版本、配置名、模式、混合端口、连接数与上下行；
  代理组标签、节点卡片、延迟测速、节点切换；活跃连接查看与断开；累计流量。
- **文件页**：浏览 `/mnt/data_sdb1`、面包屑返回、搜索、名称排序、容量显示、
  新建文件夹、重命名、删除（仅空文件夹）、下载到手机应用文档目录。
- 网关新增固定接口：`openclash/{status,groups,connections,select,test-delay,close}`、
  `files/{list,mkdir,rename,remove,download}`。
- 网关读取 OpenClash 控制器密钥仅存于路由器（`/etc/ilink/clash_secret`），不下发客户端。

### 安全

- 文件操作只允许 `/mnt/data_sdb1` 规范化路径，拒绝 `..`、绝对路径、反斜杠与符号链接。
- OpenClash 参数经白名单校验，拒绝路径穿越与换行注入；控制器 secret 不返回给客户端。
- 限流覆盖无效认证请求；写入方法需 POST 且仅限固定路由。

### 验证

- Flutter 测试 504 项通过（含 OpenClash/文件页面与 HTTPS 契约测试）。
- 网关单元测试：认证/路由/限流、分块 HTTP 与参数过滤、文件路径隔离。
- 真机 iStoreOS 24.10.8：`status` 248B、`groups` 61KB、`connections` 17KB、
  文件列表、节点测速 46ms、路径逃逸被拒、密钥零泄露。

### 已知限制

- 文件下载上限 32 MB，经 Base64 传输；大文件与断点续传留待后续版本。
- 不做上传、预览、复制移动；配置切换与启停不在本版。
- OpenClash 启停/模式切换、网络配置回滚与通知栏传输任务列入 v0.6 目标。

## v0.1 — 2026-11-08

首个 iLink Android 版本。

### 功能

- 概览、客户端、网络、工具四个页面。
- 基于 Prism UI 的 Liquid Glass 浮动导航、连续圆角卡片与页面转场。
- DDNSTO 远程访问，支持可选 LAN HTTPS 加速及失败切换。
- Android 安全存储保存独立设备 token，不保存 root 密码。
- LAN 自签名证书 SHA-256 固定，拒绝 HTTP 与重定向。
- 明暗主题、玻璃效果开关和本机配置清除。
- 独立应用图标、名称与 Android 包名 `com.istoreos.ilink`。

### 路由器网关

- 固定只读接口：`GET /v1/status`、`GET /v1/clients`、`GET /v1/network`。
- 独立低权限 `ilink` 用户与最小 RPC ACL，无 UCI 或写权限。
- DDNSTO 仅映射 loopback 网关，不暴露 LuCI、SSH 或通用 `/ubus`。
- 无效认证与有效请求均受限流保护；认证失败记录日志但不记录 token。
- 使用 iStoreOS 已有的 Lua 与 uhttpd，无 Python 或额外运行时。

### 验证

- 501 项 Flutter 测试通过。
- 网关认证、固定路径、只读 RPC 与限流测试通过。
- 在 FriendlyElec NanoPi R3S / iStoreOS 24.10.8 上验证三个真实接口。
- Android 实机安装与使用、LAN HTTPS 和 DDNSTO 外网连接均已确认。

### 范围与安装说明

- v0.1 仅提供只读管理，不包含 Wi-Fi 修改、重启、文件或备份恢复。
- Release APK 面向 arm64 Android 7.0 及以上设备，使用测试签名，不是应用商店正式签名。
