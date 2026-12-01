# rysh · Shadowsocks-rust 极简版与 Xray 多协议节点

## Xray-Lite Reality 变体

此变体用 Xray-Lite 提供 VLESS + REALITY 服务端，只管理 Reality 节点。它保留 rysh 的数字管理菜单、节点链接、流量统计、限速、到期、备份和服务控制，不提供月流量配额。用量统计由 iptables 按监听端口采样，可能有少量误差。安装器按架构下载上游服务端和 keygen，并校验 Release 提供的 SHA-256。当前支持 x86_64 和 aarch64。安装命令如下：

```sh
curl -fsSL https://raw.githubusercontent.com/HlONGlin/rysh/main/one-click-xray-lite.sh -o /tmp/ry-xray-lite.sh
sh /tmp/ry-xray-lite.sh install
```

安装完成后执行 `ry` 打开管理菜单。请在切换核心前备份已有配置。该变体使用独立的 `/etc/ry-xray-lite` 节点数据目录和 `/usr/local/etc/xray-lite/config.json` 核心配置。

## 一键部署

项目提供两种部署方式，可按用途选择。只运行 Shadowsocks 服务时，使用下面的极简版；需要节点管理、流量统计和多协议支持时，使用原版 rysh。

### Shadowsocks-rust 极简版

原生 Linux 安装无需容器运行时。安装器会按 CPU 架构下载官方 `ssserver` musl 二进制，校验 SHA-256，生成 SS2022 密钥和服务配置，并注册 systemd、OpenRC 或 SysVinit 服务。没有这些 init 系统时使用内置进程管理。安装需要 `curl` 或 `wget`、`tar`、`xz`、`sha256sum` 和 `base64`。密钥优先由系统随机源生成，检测到 OpenSSL 时作为回退，因此 Alpine 等精简系统无需额外安装 OpenSSL：

```sh
curl -fsSL https://raw.githubusercontent.com/HlONGlin/rysh/main/ss-rust-one-click.sh -o /tmp/ss-rust-one-click.sh
sh /tmp/ss-rust-one-click.sh install
```

安装器会先检查下载、解压、校验和密钥生成所需命令；缺少工具时会尝试通过系统包管理器自动安装，并在安装后重新检查。依赖安装失败或必需命令仍缺失时会停止部署，不会继续配置不完整的服务。

安装完成后，在任意目录执行 `ss` 会打开数字管理界面。菜单支持启动、停止、重启、状态、日志、卸载，以及设置公网域名或 IP 和外部端口。选择“查看 v2rayN 分享链接”即可生成标准 `ss://` 链接，也可以直接执行：

```sh
ss link
```

如果服务器使用了 NAT 或端口映射，请先在菜单中设置实际对外地址和端口。链接使用当前配置中的 SS2022 加密方法和密钥生成，配置变更后应重新生成并导入客户端。

默认监听 TCP/UDP `8388` 端口，程序、配置和日志保存在 `/opt/rysh-ss-rust`。安装时会显示一次随机密钥，后续可从该目录的 `config.json` 查看。首次安装时可指定端口：

```sh
SS_RUST_PORT=443 sh /tmp/ss-rust-one-click.sh install
```

安装后使用 `ss` 管理服务：

```sh
ss status
ss logs
ss stop
ss start
ss restart
ss uninstall
```

默认使用 `2022-blake3-aes-256-gcm`，启用 TCP 和 UDP。安装器支持 x86_64 和 aarch64，可通过 `SS_RUST_VERSION` 指定 shadowsocks-rust 版本。配置文件权限为 `600`。升级到原生版本时会迁移旧的 `ss-rust-config.json` 配置，保留密钥和端口。卸载会移除程序和服务并保留配置。

原生安装使用以下路径：

```text
/usr/local/bin/ssserver          shadowsocks-rust 服务程序
/usr/local/bin/ss                管理命令（`ss-rust` 保留为兼容入口）
/opt/rysh-ss-rust/config.json    SS2022 配置和密钥
/opt/rysh-ss-rust/ssserver.log   无 init 系统时的服务日志
```

### rysh 原版一键部署

直接使用项目提供的一键脚本完成 rysh 的安装与管理。脚本使用 POSIX `sh`，不要求系统预装 Bash：

```sh
curl -fsSL https://github.com/HlONGlin/rysh/raw/main/one-click.sh -o /tmp/rysh-oneclick.sh
sh /tmp/rysh-oneclick.sh
```

脚本提供数字菜单：

1. 安装或更新 rysh（含 Xray 核心与依赖）
2. 启动 rysh / Xray 服务
3. 停止 rysh / Xray 服务
4. 彻底卸载并清除全部数据
5. 重置节点凭据（保留节点数据）
6. 进入 rysh 节点管理菜单
0. 退出

如果想完全清除后重新开始，在一键管理工具中选择 `4`，并输入 `DELETE` 确认。该操作会删除 rysh、Xray、全部节点配置、流量记录、限速与防火墙规则；清除后重新选择 `1` 安装即可。

脚本会从本项目 `main` 分支下载 `rysh.sh`，安装到 `/usr/local/bin/rysh`，并自动识别发行版、软件包管理器、容器运行时和 init 系统，完成依赖安装、Xray 核心安装、服务注册和监控任务创建。安装完成后选择 `6` 进入节点管理菜单，即可创建 Reality、SS2022 或 SOCKS5 节点。

部署完成后，在任意目录输入 **`ry`** 即可直接唤出面板（脚本会自动创建 `/usr/local/bin/ry` 快捷命令，等价于 `rysh`）：

```sh
ry
```

rysh 没有 Web 面板，也没有管理员账号。菜单 `5` 对应的是**重置全部节点的协议凭据**：VLESS 节点重置 UUID、ShortID 和 Reality 密钥，SS2022 节点重置密钥。节点记录、端口、限额、到期时间和流量统计都会保留，但旧客户端链接会立即失效，需要重新导入。只重置单个节点，可以进入菜单 `6` 后使用「修改节点」。

如果提示没有 `curl` 或 `wget`，请先安装：

```sh
# Alpine
apk add curl wget

# Ubuntu / Debian
apt-get install -y curl wget

# Fedora
dnf install -y curl wget

# CentOS / Rocky / AlmaLinux / Oracle Linux / Amazon Linux
yum install -y curl wget

# openSUSE
zypper install -y curl wget

# Arch Linux / Manjaro
pacman -S --needed curl wget

# Void Linux
xbps-install -Sy curl wget

# Gentoo
emerge --ask=n net-misc/curl net-misc/wget
```

## 特性

- **一键部署**：自动安装依赖、Xray 核心、systemd/OpenRC/runit/SysV 服务与监控任务。
- **多协议节点**：创建 VLESS Reality、Shadowsocks 2022 或密码认证的 SOCKS5 节点；节点独立监听端口、配额、到期时间和限速。
- **批量创建**：一次生成多个节点，自动分配空闲端口，统一设置 SNI、限额、到期和限速。
- **流量统计**：通过 Xray Stats API 按节点统计上下行流量，重启不丢量，支持本月与历史月份。
- **月流量限额**：按 GB 设置每月额度，超限自动封禁对应端口，次月自动恢复。
- **到期时间**：按剩余天数或指定日期限制节点有效期，到期自动封禁。
- **端口限速**：使用 tc `clsact` police 规则按节点端口限制上传和下载，不接管 root qdisc。
- **自动封禁**：使用 nftables 独立表阻断超限端口，失败时回退 iptables。
- **实时监控**：终端内查看每个节点的实时上下行速率。
- **链接管理**：查看 VLESS / SS2022 / SOCKS5 连接链接、终端二维码，导出全部链接和 Base64 订阅。
- **域名路由**：按来源节点设置 domain / full / keyword 规则，让匹配的网站直连或经另一个节点的上游出口访问。
- **出口设置**：可为单个节点或全局设置 socks5 / http 代理或 v2rayN 分享链接（vmess / vless / trojan / ss）作为上游出口，实现中转。
- **跨发行版**：支持主流包管理器和 init 系统；也可在 rootful Podman / Docker 容器中运行。
- **轻量**：POSIX `sh` 编写，无外部数据库、无 Web 面板。

## 系统兼容性

| 系统 / 家族 | 建议版本 | 包管理器 | 服务管理 |
|---|---|---|---|
| Alpine Linux | 3.18+ | `apk` | OpenRC |
| Debian / Ubuntu | Debian 11+ / Ubuntu 20.04+ | `apt` | systemd / SysVinit |
| Fedora | 当前受支持版本 | `dnf` | systemd |
| RHEL / Rocky / AlmaLinux / Oracle Linux / CentOS Stream | 8+ | `dnf` / `yum` | systemd |
| Amazon Linux | 2 / 2023+ | `yum` / `dnf` | systemd |
| Azure Linux / CBL-Mariner / Photon OS | 当前受支持版本 | `tdnf` | systemd |
| Fedora minimal / RHEL UBI 等精简镜像 | 当前受支持版本 | `microdnf` | 容器 supervisor / 进程模式 |
| openSUSE Leap / Tumbleweed | 15.5+ / 当前版本 | `zypper` | systemd |
| Arch Linux / Manjaro | 滚动版本 | `pacman` | systemd |
| Void Linux | 当前版本 | `xbps` | runit |
| Gentoo | 当前稳定版 | `emerge` | OpenRC / systemd |
| Podman / Docker 容器 | rootful，推荐 Podman 4.4+ | 镜像内 `apk` | 容器 supervisor |

支持 `x86_64`、`aarch64/arm64`、`armv8l`、`armv7`、`armv6`、`armv5`、`i386/i686`、`s390x`、`loongarch64/loong64`、`mips32`、`mips32le`、`mips64`、`mips64le`、`ppc64`、`ppc64le` 和 `riscv64`。脚本会把本机架构映射到 Xray 官方发布资产；实际可运行性仍取决于发行版内核、用户空间以及对应上游资产的兼容性。

脚本会自动安装这些基础依赖：

```text
curl unzip jq nftables iptables iproute2 ca-certificates
```

按需补装（包名随发行版不同）：

- Alpine：`iproute2-tc`、`iproute2-ss`、`libqrencode-tools`
- Debian / Ubuntu / openSUSE：`iproute2`、`qrencode`
- Fedora / RHEL：`iproute`、`iproute-tc`、`qrencode`
- Arch Linux / Void Linux：`iproute2`、`qrencode`
- Gentoo：`sys-apps/iproute2`、`media-gfx/qrencode`

基础管理功能通常只需要 root 权限和以上软件包。端口限速、自动封禁等高级功能还要求宿主机内核支持 nftables，以及 tc 的 `clsact`、`flower` 和 police action。非 systemd 系统、精简内核、OpenVZ/LXC 等环境可能只能使用部分功能，脚本会在执行时给出警告。

## 快速开始

1. 执行一键脚本，选择 `1` 完成安装。
2. 选择 `6` 进入节点管理菜单，再选择 `2` 创建节点。
3. 创建 VLESS 节点时按提示填写名称、端口、SNI、目标地址；端口留空会自动选择空闲端口。SS2022 节点使用主菜单 `29` 创建。
4. 创建 VLESS 节点后会输出 VLESS 分享链接；主菜单 `29` 创建 SS2022，`31` 创建 SOCKS5，成功后都会显示连接链接。
5. 需要二维码时，在节点管理菜单选择 `5`；需要导出全部链接时选择 `6`。

在节点修改菜单中选择“管理路由规则”，可按来源节点添加 `domain`（域名及子域名）、`full`（完整域名）或 `keyword`（域名关键词）规则，并将匹配流量指定为直连或其他已启用节点当前使用的上游出口。目标节点只提供出口配置，不会把流量重新转发回它的入站端口。

创建单个或批量节点时，rysh 会先对 CDN 分类中的前三个候选执行快速 Reality 条件检测，并把合规且握手较快的域名作为默认 SNI/目标地址；检测失败时继续使用全局默认值，仍可在交互提示中修改。

## 容器部署 rysh + Xray 完整版

容器部署建议使用 **rootful Podman**。项目自带 `Containerfile`、`container-entrypoint.sh` 和 `compose.yaml`。容器入口会在首次启动时安装 Xray，之后由 `rysh serve` 托管 Xray、自动重启和流量监控，不依赖容器内的 systemd/OpenRC，也不需要 cron。

### 直接使用 Podman

```sh
sudo podman build -t localhost/rysh:latest .

sudo podman run -d \
  --name rysh \
  --restart=unless-stopped \
  --network=host \
  --cap-add=NET_ADMIN \
  --cap-add=NET_RAW \
  -v rysh-config:/etc/rysh \
  -v xray-config:/usr/local/etc/xray \
  -v xray-bin:/usr/local/xray \
  -v xray-assets:/usr/local/share/xray \
  -v rysh-sni-data:/usr/local/share/rysh \
  -v xray-logs:/var/log/xray \
  localhost/rysh:latest
```

使用 `--network=host` 后，新建节点时填写的监听端口会直接监听宿主机端口，不需要再执行 `-p` 映射。`NET_ADMIN` 用于 nftables/tc，`NET_RAW` 用于网络诊断；缺少这两个能力时，Xray 本身仍可运行，但宿主机级限速和封禁不保证生效。

常用管理命令：

```sh
sudo podman ps
sudo podman logs -f rysh
sudo podman healthcheck run rysh
sudo podman exec -it rysh ry
sudo podman exec -it rysh rysh status
sudo podman exec -it rysh rysh stop
sudo podman exec -it rysh rysh start
```

容器内手动执行 `rysh stop` 会暂停 Xray，但保持容器和 supervisor 存活；执行 `rysh start` 会恢复。删除容器时使用 `sudo podman rm -f rysh`，具名卷中的数据不会删除。

如果使用 systemd 宿主机并希望开机后自动拉起，请启用 Podman 的重启服务：`sudo systemctl enable --now podman-restart.service`。也可以改用 Quadlet 管理容器。

### 使用 Compose

```sh
sudo podman compose up -d --build
sudo podman compose ps
sudo podman compose logs -f rysh
```

如果系统使用独立的 Compose 插件，可改为：

```sh
sudo podman-compose up -d --build
```

升级镜像或脚本：

```sh
git pull
sudo podman compose build --pull
sudo podman compose up -d
```

Compose 使用以下具名卷持久化数据：`rysh-config`、`xray-config`、`xray-bin`、`xray-assets`、`rysh-sni-data`、`xray-logs`。执行 `podman compose down` 不会删除具名卷；只有显式执行 `podman volume rm` 才会清除节点与流量数据。

### rootless Podman 限制

rootless Podman 可以运行 Xray 进程，但无法可靠修改宿主机 nftables 和 tc 规则，也无法保证 host 网络下的宿主机级限速/封禁。需要完整功能时请使用 rootful Podman；rootless 模式更适合仅运行 Xray、由外层防火墙负责端口策略的场景。

创建节点的默认参数：

| 项目 | 默认值 |
|------|--------|
| 流控 | `xtls-rprx-vision` |
| 客户端指纹 | `chrome` |
| SNI | `www.amazon.com` |
| 目标地址 | `www.amazon.com:443` |
| 限速 | 不限 |
| 月限额 | 不限 |
| 到期时间 | 永久 |

Reality 的目标站点需要支持 TLS 1.3 和 HTTP/2，并且能从你的服务器正常访问。默认使用 `www.amazon.com`，其他常见可用目标包括 `www.microsoft.com`、`www.apple.com`、`www.cloudflare.com` 等。

SS2022 节点从菜单 `29` 创建，可选择 AES-128-GCM、AES-256-GCM 或 ChaCha20-Poly1305。脚本按算法生成所需长度的密钥并输出 `ss://` 分享链接；客户端也需支持对应的 Shadowsocks 2022 算法。SS2022 节点同样支持流量统计、限额、到期、限速和出口设置。

SS2022 同时监听 TCP 和 UDP；使用 UDP 时，需要在防火墙和 NAT 面板放行并映射对应的 UDP 端口。

SOCKS5 节点从菜单 `31` 创建，使用独立用户名和随机密码认证，TCP 与 UDP 均启用。节点流量按独立入站计数，可设置限额、到期和限速。NAT 创建时可填写 UDP 客户端可达的公网 IPv4，用于 SOCKS UDP Associate 响应。SOCKS5 本身不加密代理数据；在不可信网络中使用时，应通过可信 VPN、SSH 隧道或其他加密传输保护连接。NAT 部署时需同时映射 TCP/UDP 端口。

## 节点管理菜单

```text
 1. 安装/更新 Xray 核心          2. 创建 Reality 节点
 3. 批量创建 Reality 节点        4. 查看节点列表
 5. 查看节点链接/二维码          6. 导出全部节点链接
 7. 修改节点                     8. 删除节点
 9. 启用/禁用节点               10. 重置节点流量
11. 设置月流量限额             12. 设置节点到期时间
13. 设置节点限速               14. 实时流量监控
15. 流量统计/月报              16. 应用所有规则
17. 启动/停止/重启 Xray        18. 查看 Xray 状态/日志
19. 安装/更新监控定时任务      20. 全局设置
21. 备份/恢复                  22. 系统信息/依赖检查
23. 卸载                       24. 编辑 Xray 配置
25. 测试节点连通性             26. Reality SNI 检测
27. NAT VPS 部署检查           28. 设置节点出口
29. 创建 SS2022 节点           30. 配置域名路由
31. 创建 SOCKS5 节点
                                    0. 退出
```

菜单 `26` 提供快速测试、全部分类、指定分类、按地区推荐和自定义域名检测。内置 98 个候选站点，地区包括 global、美国/北美、欧洲、日本、香港、新加坡/东南亚、中国大陆、澳洲和韩国；地区检测自动包含对应站点与 global 候选。检查项包括 TLS 1.3、ALPN h2、X25519、证书主机名校验和 TLS 握手耗时；命中随项目分发的 GFWList 域名后缀库时会标记风险并排除推荐。检测结果只反映当时从本机到目标站的连通情况；Reality 节点的 SNI 与目标地址主机名应保持一致。

NAT VPS 创建节点时分别填写实例内监听端口和面板外部映射端口。Xray 与实例防火墙使用监听端口，生成的客户端链接使用外部端口；请在服务商面板将外部 TCP 端口映射到该监听端口。已有节点默认沿用监听端口作为外部端口。菜单 `27` 检查本机地址、服务管理器、资源、SSH 和节点监听状态；NAT 面板映射需在服务商面板确认，并从实例外部网络测试。

「修改节点」按协议显示对应设置。重置 UUID、Reality 密钥、SS2022 密钥或 SOCKS5 密码后旧链接立即失效；修改监听端口或协议凭据后，脚本会重新生成配置并重启 Xray。

## 域名路由

菜单 `30`（或「修改节点」中的路由规则）按来源节点管理规则。规则按添加顺序匹配，并排在该节点默认出口规则之前。可选择 `domain:`（域名及子域名）、`full:`（完整域名）或 `keyword:`（包含关键词）匹配，并把流量设为 `direct`，或指定另一个已启用节点。

添加规则时，目标也可以直接粘贴 v2rayN 的 `vmess://`、`vless://`、`trojan://` 或 `ss://` 分享链接。脚本会解析并使用 Xray 校验出口配置，规则列表不会显示凭据；链接对应的出口配置随规则保存在本机，修改远端节点后需要删除并重新添加规则。请保护配置目录及备份，Base64 并不是加密。

指定的目标节点表示使用该节点当前配置的上游出口（自定义出口或全局出口）；若目标节点设置为直出，匹配流量也会直连。目标节点被禁用或不存在时，对应规则会阻断流量，避免回落到默认出口；删除目标节点会将规则改为阻断，可手动删除并重新添加。路由依赖入站域名嗅探，因此基于 IP 直连且没有可嗅探域名的连接不会命中域名规则。规则保存在 `/etc/rysh/routes/<来源节点ID>.routes`。

## 设置出口

节点默认直出。菜单 `28`（或在「修改节点」中选择 `11`）可为指定节点设置上游出口，让该节点的流量经代理或另一台服务器中转：

```text
支持的输入格式:
  socks5://user-af:globe-server-af@10.91.0.1:8080#user-af
  socks5h://user:pass@host:port
  http://user:pass@host:port
  vmess://...   vless://...   trojan://...   ss://...
  { "protocol": "...", "settings": { ... } }   完整 outbound JSON
```

`socks5://` 链接中的用户名和密码支持 URL 编码（如 `p%40ss`），`#` 后为备注。解析出的出口会先经过 Xray 配置校验，未通过时不会写入。

每个节点有独立的出站路由：脚本在 `routing.rules` 中按 `inboundTag` 将该节点流量指向专属 outbound tag，因此不同节点可以走不同出口，互不影响。全局设置 `8` 可配置默认出口，节点出口选择「继承全局」时使用它；选择「直出」则始终直连。

出口仅影响服务器到目标网站的出站流量。若上游是另一台 rysh 节点，可先在其上创建节点，再把生成的 `vless://` 链接粘贴为本节点的出口。

## 流量统计

脚本在 Xray 配置中启用了 `StatsService` API（仅监听 `127.0.0.1:10085`），每个节点对应一个用户邮箱 `n<节点ID>`。

宿主机默认由 cron 每分钟执行一次；容器模式由 supervisor 按「监控间隔」循环执行，不需要 cron：

```text
* * * * * /usr/local/bin/rysh monitor --quiet
```

每次执行读取 Xray 的累计用户和入站计数，并与状态文件保存的上次计数作差后累加。SOCKS5 按节点入站 tag 独立计量。状态文件同时保存 Xray 进程代次；检测到进程重启时，以新进程计数作为新增流量，不再通过 `-reset` 清空 Xray 计数器。若一次监控在保存状态前异常退出，下次轮询仍可从未清零的累计值恢复。

查看方式：

- 节点管理菜单 `4`：节点列表，显示本月 / 总计 / 限额 / 到期 / 限速
- 节点管理菜单 `14`：实时上下行速率
- 节点管理菜单 `15`：本月统计和历史月份统计
- 节点管理菜单 `10`：重置某个节点的本月或全部流量

## 月流量限额

菜单 `11` 设置节点每月允许的流量，单位 GB，支持小数，`0` 表示不限。

- 达到限额后，脚本会把该节点端口加入封禁规则，阻断新连接和已有连接
- 每月 1 日第一次监控运行时自动清零本月用量
- 新月份用量归零后，如果节点未到期且未禁用，会自动解封
- 提高限额或重置流量后会立即重新检查

限额统计的是上行 + 下行总流量，Xray 重启不会丢失已累计的用量。

## 到期时间

菜单 `12` 支持三种方式：

1. 设置剩余天数
2. 设置具体到期日期 `YYYY-MM-DD`
3. 取消到期限制

到期后脚本会把节点端口加入防火墙封禁列表；延长到期时间或取消限制后，下一次监控运行会自动解封。

## 端口限速

菜单 `13` 设置节点限速，单位 Mbps，`0` 表示不限。限速作用于该节点的监听端口，使用 tc `clsact` 上的 police 规则：

- 下载方向（服务器 → 客户端）：按 TCP 源端口匹配
- 上传方向（客户端 → 服务器）：按 TCP 目标端口匹配
- 优先使用 `flower` 匹配 IPv4 / IPv6；内核不支持时回退到 IPv4 `u32`

注意：

- 脚本只添加和删除自己记录的 `clsact` 过滤规则，不删除网卡原有 root qdisc，也不重定向全网卡流量。
- police 是超速丢包式限速，不是平滑排队；TCP 通常会因重传降低吞吐。实际速率受内核、线路和短时突发影响。
- 需要内核支持 `clsact`、`flower`（建议）和 police action；规则不支持时会报错，不会改动 root qdisc。
- 限速规则由系统服务 `rysh` 在开机时自动恢复，也可以在菜单 `16` 手动重新应用。

## 自动封禁

自动封禁使用独立的 nftables 表 `inet rysh`，同时阻断：

- 入站 `tcp dport <节点端口>`
- 出站 `tcp sport <节点端口>`

如果系统没有 nftables，会尝试使用 iptables 自定义链 `RYSH_IN` / `RYSH_OUT`。

被禁用的节点不会出现在 Xray 配置中，端口可以留给其他服务使用。到期或超流量的节点仍保留在配置中，但会被防火墙阻断，便于续费后立即恢复。

## 常用命令

一键脚本本身支持子命令，便于自动化：

```sh
one-click.sh install        安装或更新 rysh
one-click.sh start          启动 rysh / Xray
one-click.sh stop           停止 rysh / Xray
one-click.sh purge          彻底卸载并清除全部数据
one-click.sh reset          重置节点凭据
one-click.sh menu           进入交互菜单
```

安装后的 `rysh` 支持（`ry` 是 `rysh` 的快捷命令，两者等价）：

```sh
ry                          进入节点管理菜单
rysh                        进入节点管理菜单
rysh install [--yes]        安装/更新 Xray 与依赖
rysh monitor [--quiet]      统计流量并执行限额/到期策略
rysh apply                  应用限速和防火墙规则
rysh clear                  清除限速和防火墙规则
rysh gen                    输出生成的 Xray 配置
rysh list                   列出节点
rysh start|stop|restart     启动/停止/重启服务
rysh status                 查看服务状态与日志
rysh health                 检查 Xray 与容器托管状态
rysh reset-credentials      重置全部节点凭据（保留节点数据）
rysh uninstall [--purge]    卸载 rysh；--purge 同时删除 Xray 与全部数据
rysh version                显示脚本版本
```

## 文件位置

```text
/usr/local/bin/rysh                    主脚本
/usr/local/bin/ry                      rysh 快捷命令（指向 rysh 的软链接）
/etc/init.d/rysh                       OpenRC / SysVinit 策略服务
/etc/init.d/xray                       OpenRC / SysVinit Xray 服务
/etc/systemd/system/rysh.service       systemd 策略服务
/etc/systemd/system/xray.service       systemd Xray 服务
/etc/sv/rysh                           runit 策略服务
/etc/sv/xray                           runit Xray 服务
/usr/local/bin/xray                    Xray 可执行文件
/usr/local/etc/xray/config.json        Xray 配置（由脚本生成）
/usr/local/share/xray/                 geoip.dat / geosite.dat
/usr/local/share/rysh/sni-candidates.tsv SNI 分类与地区候选库
/usr/local/share/rysh/sni-risk-suffixes.txt SNI 风险后缀库
/var/log/xray/error.log                Xray 错误日志
/etc/rysh/nodes/<节点ID>.conf          节点配置（含私钥，权限 600）
/etc/rysh/state/<节点ID>.state         节点流量状态
/etc/rysh/history/                     月度历史
/etc/rysh/settings.conf                全局设置
/etc/rysh/events.log                   封禁/解封事件
/etc/rysh/blocked.ports                当前被封禁的端口
/etc/crontabs/root 或 root crontab     cron 监控任务
```

在 Podman Compose 中，上述 `/etc/rysh`、`/usr/local/etc/xray`、`/usr/local/xray`、`/usr/local/share/xray`、`/usr/local/share/rysh` 和 `/var/log/xray` 会分别挂载到对应具名卷。容器内没有 cron 或 systemd，由 `rysh serve` 负责前台托管。

备份菜单 `21` 会把上述关键文件打包到 `/root/rysh-backup-<时间>.tar.gz`，恢复时从同一菜单选择备份文件即可。

## 常见问题

**Q: 执行一键脚本提示 `bash: command not found`？**

A: 当前一键脚本不依赖 Bash。请使用 `curl -fsSL ... -o /tmp/rysh-oneclick.sh && sh /tmp/rysh-oneclick.sh`。如果使用旧版脚本仍出现该提示，请更新到最新版本。

**Q: 脚本提示没有受支持的软件包管理器？**

A: 先确认发行版版本在兼容性表中。极端精简镜像可能删除了包管理器；请手动安装 `curl unzip jq nftables iptables iproute2 openssl ca-certificates`，再运行 `rysh install --yes`。没有 nftables/iptables 时 Xray 仍可运行，但自动封禁不可用。

**Q: 输入 `ry` 提示 `command not found`？**

A: 确认 `/usr/local/bin` 在 `PATH` 中，并检查快捷命令是否存在：

```sh
ls -l /usr/local/bin/ry /usr/local/bin/rysh
echo $PATH
```

如果 `ry` 被其他程序占用，脚本会跳过创建，此时直接使用 `rysh` 即可；也可以手动重建：

```sh
ln -sf /usr/local/bin/rysh /usr/local/bin/ry
```

**Q: 安装时下载 Xray 失败？**

A: 多为 GitHub 访问受限。进入节点管理菜单 `20` 全局设置，填写下载代理（例如 `https://ghproxy.com`），再执行菜单 `1`。

**Q: 创建节点时提示「Xray 配置校验失败」？**

A: 1.0.1 之前的版本把临时配置写成 `config.json.tmp.<pid>`，新版 Xray 无法识别这种扩展名，会直接判定校验失败。请重新执行一键脚本并选择 `1` 更新到 1.0.1 或更高版本；更新后脚本会直接输出 Xray 的具体报错，便于定位其他配置问题。

**Q: Xray 启动失败？**

A: 查看日志：

```sh
tail -n 100 /var/log/xray/error.log
rysh status
```

常见原因是端口被占用、SNI / 目标地址不可用、配置被手动改坏，或下载的二进制架构不匹配。

**Q: 流量不更新？**

A: 依次检查：

```sh
rysh status
rysh health
systemctl status crond 2>/dev/null || rc-service crond status 2>/dev/null || sv status crond 2>/dev/null
crontab -l | grep rysh
rysh monitor
```

确认 Xray 配置中存在 `StatsService` API，并且 `127.0.0.1:10085` 可访问。手动执行 `rysh monitor` 可以立即刷新。

Podman/Docker 容器中不安装 cron；请确认容器 supervisor 正常：

```sh
podman logs --tail 100 rysh
podman healthcheck run rysh
```

**Q: 限速没有生效？**

A: 检查 `tc` 与内核模块：

```sh
command -v tc
tc qdisc show dev <网卡>
tc filter show dev <网卡> egress chain 1381589832
```

容器或精简内核可能缺少 `clsact`、`flower` 或 police action 支持。脚本会保留现有 qdisc，并提示无法创建的规则；确认内核支持后可重新执行菜单 `16`。Podman 部署需要 rootful、host 网络和 `NET_ADMIN`。

**Q: 到期或超流量没有封禁？**

A: 检查封禁规则和监控任务：

```sh
nft list table inet rysh
cat /etc/rysh/blocked.ports
grep rysh /etc/crontabs/root
rysh monitor
```

如果使用 iptables 回退，检查 `iptables -L RYSH_IN -n -v` 和 `iptables -L RYSH_OUT -n -v`。容器部署还要确认使用 rootful Podman 并添加了 `NET_ADMIN`。

**Q: 忘记节点链接或更换了公网 IP？**

A: 菜单 `5` 可重新查看任意节点的链接和二维码；菜单 `6` 可导出全部链接。如果服务器位于 NAT 后面，请在菜单 `20` 中手动设置公网 IP / 域名。

## 安全建议

- 脚本必须以 root 运行，请只在可信服务器上使用。
- 节点配置文件包含 Reality 私钥，权限为 `600`，不要随意分享或提交到仓库。
- Xray Stats API 只监听 `127.0.0.1:10085`，不要把它暴露到公网。
- 建议使用防火墙限制管理入口，并定期备份 `/etc/rysh`。
- 请遵守当地法律法规和服务器提供商的使用条款。

## License

MIT
