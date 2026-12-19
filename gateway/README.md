# iLink 路由器受限网关（v1.5.0）

网关是独立的 `uhttpd -F` + 常驻 Lua 守护进程（`ilinkd.lua`）服务，仅依赖系统已有组件，零 Python/Node 依赖，不修改 LuCI 的 80/443 配置。

## 代理双后端支持（Retuor / OpenClash）

`v1.4.0` 起原生自动探测并兼容 [luci-app-retuor](https://github.com/LERNEN814/retuor) 与 OpenClash，**全部 `/v1/openclash/*` HTTP 路由保持向后兼容**：

| 项目 | Retuor 模式 | OpenClash 模式 |
|---|---|---|
| 探测条件 | 存在 `/etc/init.d/retuor` 且 `retuor.main.enabled='1'`，或未安装/已停用 OpenClash | 存在 `/etc/init.d/openclash` 且 `openclash.config.enable='1'` |
| 配置目录 | `/etc/retuor/config` | `/etc/openclash/config` |
| 活动配置 UCI | `retuor.main.config_file` | `openclash.config.config_path` |
| 控制器端口 UCI | `retuor.main.controller_port`（默认 `9090`） | `openclash.config.cn_port`（默认 `9090`） |
| 代理端口 / 认证 | `retuor.main.mixed_port`、`proxy_auth`/`auth_user`/`auth_pass` | `openclash.config.http_port`、`@authentication[0]` |
| 自定义规则 | `/etc/retuor/custom/rules.list`（`enable_custom_rules='1'`） | `/etc/openclash/custom/openclash_custom_rules.list` |
| 订阅段 | `retuor.@subscription`（`name`/`url`/`ua`/`enabled`），导入前调用 `updater.sh validate-yaml` | `openclash.@config_subscribe`（`name`/`address`/`sub_ua`/`enabled`） |
| 日志文件 | `/tmp/retuor.log` | `/tmp/openclash.log` |
| 进程 / 服务 | `mihomo` / `concord` · `/etc/init.d/retuor` | `clash` / `/etc/init.d/openclash` |

> `/etc/config/retuor` 默认为 `0600 root:root`，低权限 `ilink` 进程不会直接放宽该文件权限，而是通过 root 运行的 `ubus call ilink-action proxy-meta` 读取不含密钥的后端元数据（后端名、当前配置名、配置目录与控制器端口），并在 `openclash.lua` 内缓存 5 秒。

## 接口清单

- **聚合与只读状态**：`GET /v1/dashboard`、`GET /v1/status`、`GET /v1/clients`、`GET /v1/network`
- **代理控制（Retuor / OpenClash 双后端，密钥留在路由器）**：
  - `GET /v1/openclash/{status,groups,connections,overview,configs,ipcheck,rules,logs,watchdog}`
  - `POST /v1/openclash/{select,test-delay,group-delay,close,subscription,mode,service,switch-config,core,rule-action,import-config,delete-config,failover,watchdog-set}`
- **文件、流媒体与外接存储（限定 `/mnt/data_sdb1`）**：
  - `GET /v1/files/{storage,disk-health}`
  - `POST /v1/files/{list,mkdir,rename,remove,download,stream-ticket,upload,copy,move,preview,disk-action}`
  - `GET/HEAD /v1/files/stream`（支持 HTTP `Range`，15 分钟路径锁定短时票据）
  - `POST /v1/files/upload-raw`（直写目标磁盘并原子重命名）
- **AList 桥接**：`POST /v1/alist/{list,mkdir,rename,remove,upload,download}`
- **下载器（qBittorrent / yt-dlp）**：`GET /v1/downloader/jobs`、`POST /v1/downloader/{submit,remove}`
- **FastNet 网络体检**：`GET /v1/fastnet/{quick,nat,ipv6}`（`uhttpd -F` 超时已放宽至 150s，内置多源 UDP STUN 回退）
- **系统管控与运维救砖**：
  - `GET /v1/system/{services,updates,traffic,network-backups,firmware,upgrade-status,ports,tunnel-cert,client-policies}`
  - `POST /v1/system/{exec,network-snapshot,network-restore,network-confirm,upgrade,service-control,logs,wol,client-policy}`

## 安全边界

- 控制器密钥仅存于 `/etc/ilink/clash_secret`（`root:ilink 0640`），从不返回给客户端；
- 不暴露 `/ubus`、LuCI、SSH 或通用 RPC 转发；
- 手机使用独立 64 位十六进制 token（Android Keystore 安全存储）；
- 路由器网关进程运行于无 shell 的低权限 `ilink` 用户；特权操作仅通过 `/usr/libexec/rpcd/ilink-action` 与严格限定的 `ubus-acl.json` 执行；
- DDNSTO 仅映射 `127.0.0.1:8089`；LAN 使用 `https://<LAN-IP>:8443` 并校验证书 SHA-256 指纹；
- 全局请求限流每秒 90 次（含认证失败）；失败认证写入系统日志但不记录 token；响应均禁用缓存。

撤销手机访问时，以 root 执行（下次请求立即生效）：

```sh
openssl rand -hex 32 > /etc/ilink/device_token
chown root:ilink /etc/ilink/device_token
chmod 0640 /etc/ilink/device_token
cat /etc/ilink/device_token
```

## 安装与升级（会修改路由器）

安装脚本会创建/复用低权限 `ilink` 用户、同步 ACL 与启动项，优先从 `retuor`（其次 `openclash`）同步 `/etc/ilink/clash_secret` 与 `/etc/ilink/clash_config`，保留已有 `device_token` 与 `alist_credentials`：

```sh
cd gateway
chmod +x install.sh test.sh ilink.init ilink-upgrade.sh
sh install.sh
sh test.sh
```

> 若仅从 `v1.3.x` 升级至 `v1.4.0`，务必同时更新 `/usr/share/acl.d/ilink.json` 并对 `ubusd` 发送 `HUP` 后重启 `rpcd` 与 `ilink`（`install.sh` 会自动完成；如手工覆盖文件请参照 `install.sh` 执行对应 reload）。

## DDNSTO 与 Android 配置

- **DDNSTO 映射**：外部 `https://<你的前缀>.ddnsto.com` → 内网 `HTTP` `127.0.0.1:8089`（切勿指向 `:80` / `:443` / `:22` / `:8443`）。
- **Android 端**：必填 DDNSTO 地址与 64 位设备凭据；可选填 LAN 地址（`https://192.168.100.1:8443`）与证书 SHA-256 指纹（局域网优先，失败自动回退 DDNSTO；认证失败不跨通道重试）。

## 验证命令

```sh
sh -n gateway/install.sh gateway/test.sh gateway/ilink.init gateway/ilink-upgrade.sh
lua gateway/test_v120.lua        # 可在开发机或路由器上运行
lua gateway/test_openclash.lua   # 需 OpenWrt/iStoreOS（依赖 luci.jsonc）
```
