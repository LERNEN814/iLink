# 路由器直连校园网 Portal 认证与无感保活架构原理

本文档仅阐述 iLink 在旁路由 / 主路由 OpenWrt（iStoreOS）环境中实现 **WAN 口直连 Captive Portal 认证与定时保活** 的通用技术原理与安全隔离模型，不包含任何特定高校域名、内网网关 IP 或可用客户端二进制。

---

## 1. 背景与技术痛点

在常见的网关运行拓扑中，路由器上往往同时部署了透明代理内核（如 Mihomo / OpenClash，工作在 `TPROXY` / `TUN` + `Fake-IP` 模式）。当路由器 WAN 口重新拨号或校园网认证会话到期时，局域网终端（手机 / 电脑）通过浏览器访问认证网关常遇到三类阻塞：

1. **流量劫持与 DNS 失真**：终端请求在进入协议栈时被透明代理规则拦截或返回 `Fake-IP`（`198.18.0.0/16`），触发不了运营网段的 HTTP 302 / JS 跳转，导致认证页无法弹出或请求超时。
2. **源地址与物理接口错位**：Captive Portal 网关（如典型的 Ruijie ePortal 系统）通常只信任**直接挂接在其二层/三层接入网段上的设备源 IP / MAC**；当网关开启复杂策略路由时，普通应用的出站流量未必绑定到物理 WAN 接口。
3. **无浏览器环境与定时续期需求**：路由器本身是无头 Linux 系统，无法弹起 WebView，且认证会话存在时效性，需要轻量化、可脚本化的周期性在线探测与无感重连机制。

---

## 2. 总体架构与流量隔离

为彻底摆脱客户端浏览器“卡状态”的临时做法，认证动作与保活状态机必须下沉至**路由器本地的独立高权限执行面**，并强制将 HTTP 请求绑定至物理 WAN 接口且绕过任何本地代理。

```mermaid
flowchart TD
    App["App 控制端（展示会话状态与开关）"] -->|HTTPS / DDNSTO + Bearer Token| Gw["受限网关 ilinkd（低权限用户 ilink）"]
    Gw -->|ubus ACL 白名单方法| Rpcd["rpcd 权限助手 ilink-action（root 执行）"]
    Rpcd -->|读写凭据与状态| Cred["/etc/ilink/credentials.json（0600）"]
    Rpcd -->|cron */3 周期调用| Keepalive["保活巡检任务（幂等检查）"]
    Rpcd -->|curl --interface wan0 --noproxy '*'| Wan["物理 WAN 接口（直通接入网）"]
    Wan -->|1. 查询在线会话| Portal["Portal API（<portal-host>）"]
    Wan -->|2. 离线时探测跳转参数| Probe["HTTP 明文探测（<probe-url>）"]
```

核心隔离要点：

- **传输层直通**：路由器侧发起探测与登录请求时显式指定 `--interface <wan-iface>` 与 `--noproxy '*'`，确保流量完全绕开本机透明代理规则和 `HTTP_PROXY` 环境变量，以真实 WAN IP/MAC 与认证网关通信。
- **权限最小化**：对外暴露的网关进程 `ilinkd` 以低权限用户 `ilink` 运行，无法直接读取认证凭据或任意执行 HTTP；只能通过 `ubusd` ACL 放行的 5 个固定方法与 `rpcd` 助手通信。

---

## 3. 通用协议状态机（以 Ruijie ePortal 为例）

抓包分析表明，典型 Ruijie ePortal Web 认证接口并非单纯的 HTTP Basic 表单，而依赖一次**动态重定向参数提取 + 双重编码参数提交**：

### 3.1 会话探测（Session Check）

- 路由器通过 WAN 口直连发送 `POST http://<portal-host>/eportal/InterFace.do?method=getOnlineUserInfo`（空请求体）。
- 若返回 JSON 中 `result != "fail"` 且包含非空 `userIndex`，说明当前 WAN 口已持有合法认证会话，可直接解析 `userId`、`userName`、`userIp`、`userMac`、`service` 等只读元信息展示给客户端。

### 3.2 重定向参数捕获（Captive Query Extraction）

- 直接访问认证首页若缺少入口交换机下发的上下文参数，往往无法确定 `wlanuserip`、`wlanacname`、`nasip`、`mac`、`vid`、`nasportid` 等链路绑定字段。
- 因此在确认离线后，首先由 WAN 口直连访问一个非 HTTPS 探测地址 `<probe-url>`（避免 HSTS 阻断），认证网关会拦截该明文 HTTP 请求并返回包含 `index.jsp?<queryString>` 的跳转脚本；从中正则提取原始 `<queryString>`。

### 3.3 登录握手与双重编码（PageInfo + Double-Encode Login）

1. **参数协商（可选/推荐）**：携带 URL 编码后的 `<queryString>` 请求 `method=pageInfo`，确认服务端当前加密策略（如 `passwordEncrypt` 是否为 `false`）及可用接入服务列表。
2. **双重 URL 编码（`enc2`）**：Portal 前端脚本通常对关键字段执行两次 `encodeURIComponent`（即 `enc2(x) = urlEncode(urlEncode(x))`），若仅编码一次会导致密码或 `queryString` 中的 `@`、`#`、`&`、`=` 被服务端二次解码后截断。
3. **表单提交**：向 `POST http://<portal-host>/eportal/InterFace.do?method=login` 提交 `application/x-www-form-urlencoded; charset=UTF-8` 数据：

```text
userId=<enc2(account)>&password=<enc2(secret)>&service=<enc2(serviceCode)>&queryString=<enc2(rawQueryString)>&operatorPwd=&operatorUserId=&validcode=&passwordEncrypt=false
```

### 3.4 主动注销（Logout）

- 获取在线会话中的 `userIndex`，向 `POST http://<portal-host>/eportal/InterFace.do?method=logout` 提交 `userIndex=<urlEncode(userIndex)>` 即可安全释放当前会话。

---

## 4. 安全与凭据保护设计

在多服务共存的嵌入式路由系统中，明文参数和脚本日志最容易造成横向泄露。本方案在实现层强制落实以下约束：

1. **凭据文件仅 root 可读**：账号配置写入独立 JSON 文件并以 `nixio.open(..., "w", "0600")` 原生创建，权限严格限定为 `0600`（`root:root`），低权限网关进程与普通系统账号均无法读取。
2. **密码永不进入进程命令行**：调用 `curl` 提交登录表单时，禁止使用 `-d "password=..."` 拼接命令字符串（否则任何本地进程都可通过 `/proc/<pid>/cmdline` 窥视）。改为在 `rpcd` 内通过 `"0600"` 模式创建临时请求体文件，配合 `--data-binary @<tmp>` 传参，并在请求返回后立即 `unlink` 删除临时文件。
3. **API 响应脱敏**：`GET /status` 等状态接口仅返回布尔标志 `hasPassword: true/false` 与脱敏账号状态，**永远不向客户端或日志系统回传明文密码**。

---

## 5. 定时保活状态机（3 分钟巡检）

为了应对夜间断线、线路瞬断或会话超时而不惊扰用户正常使用，保活任务采用**幂等 + 短路**设计：

1. 通过 `/etc/crontabs/root` 配置 `*/3 * * * *` 定时触发受限保活入口（带独立标记注释以便开关时精准增删，不干扰其他计划任务）。
2. 检查本地开关状态：若用户关闭自动保活，直接短路退出（不发起任何网络请求）。
3. 触发前先请求 `getOnlineUserInfo`：若仍在线则立即退出（`noop`），**不重复认证**以免顶掉会话或触发频控。
4. 仅当确认为离线且已保存完整凭据时，自动串联执行“探测 `<queryString>` -> `pageInfo` -> `login`”重连流程，并将带时间戳的结果摘要追加至固定长度环形日志（仅保留最近若干条状态记录，不记录密码）。

---

## 6. 合规与开源边界声明

- 本公开仓库仅提供通用的嵌入式网关协同架构设计与安全模型说明，**不内置任何特定院校/机构的认证端点、内网 IP 或专有认证发行包**。
- 文中涉及的协议流程仅适用于设备所有者在自有合法网络环境下排查连接故障或学习 HTTP 状态机原理，请严格遵守所在网络管理机构的使用规范与安全策略。
