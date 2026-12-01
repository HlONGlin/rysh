#!/bin/sh
set -eu

SS_RUST_DIR="${SS_RUST_DIR:-/opt/rysh-ss-rust}"
SS_RUST_BIN="/usr/local/bin/ssserver"
SS_RUST_CTL="/usr/local/bin/ss"
SS_RUST_LEGACY_CTL="/usr/local/bin/ss-rust"
SS_RUST_INSTALLER="/usr/local/bin/ss-rust-installer"
SS_RUST_PORT="${SS_RUST_PORT:-8388}"
SS_RUST_VERSION="${SS_RUST_VERSION:-1.25.0}"
CONFIG_FILE="$SS_RUST_DIR/config.json"
PUBLIC_HOST_FILE="$SS_RUST_DIR/public-host"
PUBLIC_PORT_FILE="$SS_RUST_DIR/public-port"
PID_FILE="$SS_RUST_DIR/ssserver.pid"
LOG_FILE="$SS_RUST_DIR/ssserver.log"
INIT_SYSTEM=process

msg() { printf '%s\n' "$*"; }
die() { printf '错误: %s\n' "$*" >&2; exit 1; }

require_root() {
    [ "$(id -u)" -eq 0 ] || die '请使用 root 运行安装器'
}

need_cmd() {
    command -v "$1" >/dev/null 2>&1
}

detect_package_manager() {
    if [ -n "${SS_RUST_PKG_MANAGER:-}" ]; then
        PKG_MANAGER=$SS_RUST_PKG_MANAGER
    elif need_cmd apk; then
        PKG_MANAGER=apk
    elif need_cmd apt-get; then
        PKG_MANAGER=apt
    elif need_cmd dnf; then
        PKG_MANAGER=dnf
    elif need_cmd microdnf; then
        PKG_MANAGER=microdnf
    elif need_cmd tdnf; then
        PKG_MANAGER=tdnf
    elif need_cmd yum; then
        PKG_MANAGER=yum
    elif need_cmd zypper; then
        PKG_MANAGER=zypper
    elif need_cmd pacman; then
        PKG_MANAGER=pacman
    elif need_cmd xbps-install; then
        PKG_MANAGER=xbps
    elif need_cmd emerge; then
        PKG_MANAGER=emerge
    else
        PKG_MANAGER=
    fi
}

pkg_install() {
    [ "$#" -gt 0 ] || return 0
    case "$PKG_MANAGER" in
        apk) apk add --no-cache "$@" ;;
        apt)
            DEBIAN_FRONTEND=noninteractive apt-get update -qq >/dev/null 2>&1 &&
                DEBIAN_FRONTEND=noninteractive apt-get install -y -qq "$@"
            ;;
        dnf|microdnf|tdnf) "$PKG_MANAGER" install -y "$@" ;;
        yum) yum install -y "$@" ;;
        zypper) zypper --non-interactive install "$@" ;;
        pacman) pacman -Sy --needed --noconfirm "$@" ;;
        xbps) xbps-install -Sy "$@" ;;
        emerge) emerge --ask=n "$@" ;;
        *) return 1 ;;
    esac
}

package_for_command() {
    command_name=$1
    case "$PKG_MANAGER" in
        apk|apt|dnf|microdnf|tdnf|yum|zypper|pacman|xbps)
            case "$command_name" in
                curl) printf '%s' curl ;;
                wget) printf '%s' wget ;;
                ca-certificates) printf '%s' ca-certificates ;;
                tar) printf '%s' tar ;;
                xz) [ "$PKG_MANAGER" = apt ] && printf '%s' xz-utils || printf '%s' xz ;;
                sha256sum|base64|dd|mktemp|install) printf '%s' coreutils ;;
            esac
            ;;
        emerge)
            case "$command_name" in
                curl) printf '%s' net-misc/curl ;;
                wget) printf '%s' net-misc/wget ;;
                ca-certificates) printf '%s' app-misc/ca-certificates ;;
                tar) printf '%s' app-arch/tar ;;
                xz) printf '%s' app-arch/xz-utils ;;
                sha256sum|base64|dd|mktemp|install) printf '%s' sys-apps/coreutils ;;
            esac
            ;;
    esac
}

ensure_dependencies() {
    detect_package_manager
    missing=
    if ! need_cmd curl && ! need_cmd wget; then
        missing="$missing curl"
    fi
    for command_name in tar xz sha256sum base64 dd mktemp install; do
        need_cmd "$command_name" || missing="$missing $command_name"
    done

    if [ -n "$missing" ]; then
        [ -n "$PKG_MANAGER" ] || die "缺少安装依赖:$missing；未检测到可用包管理器"
        packages=
        for command_name in $missing ca-certificates; do
            package=$(package_for_command "$command_name")
            [ -n "$package" ] || die "无法为 $command_name 映射系统软件包"
            case " $packages " in
                *" $package "*) ;;
                *) packages="$packages $package" ;;
            esac
        done
        msg "正在检查并安装 Shadowsocks-rust 依赖:$missing"
        pkg_install $packages || die "自动安装依赖失败，请检查软件源后重试"
    fi

    if ! need_cmd curl && ! need_cmd wget; then
        die '安装后仍缺少 curl 或 wget'
    fi
    for command_name in tar xz sha256sum base64 dd mktemp install; do
        need_cmd "$command_name" || die "安装后仍缺少必需命令: $command_name"
    done
}

download() {
    url="$1"
    output="$2"
    if command -v curl >/dev/null 2>&1; then
        curl -fsSL --retry 3 --connect-timeout 10 "$url" -o "$output"
    elif command -v wget >/dev/null 2>&1; then
        wget -q -O "$output" "$url"
    else
        die '需要 curl 或 wget'
    fi
}

detect_init() {
    if command -v systemctl >/dev/null 2>&1 && [ -d /run/systemd/system ]; then
        INIT_SYSTEM=systemd
    elif command -v rc-service >/dev/null 2>&1 && [ -d /run/openrc ]; then
        INIT_SYSTEM=openrc
    elif [ -d /etc/init.d ] && command -v service >/dev/null 2>&1; then
        INIT_SYSTEM=sysv
    fi
}

ss_arch() {
    case "$(uname -m)" in
        x86_64|amd64) printf '%s' x86_64 ;;
        aarch64|arm64) printf '%s' aarch64 ;;
        *) die "当前架构暂不支持: $(uname -m)，支持 x86_64 和 aarch64" ;;
    esac
}

validate_port() {
    case "$SS_RUST_PORT" in
        ''|*[!0-9]*) die 'SS_RUST_PORT 必须是 1-65535 之间的端口号' ;;
    esac
    [ "$SS_RUST_PORT" -ge 1 ] && [ "$SS_RUST_PORT" -le 65535 ] || die 'SS_RUST_PORT 必须是 1-65535 之间的端口号'
}

clear_screen() {
    if command -v clear >/dev/null 2>&1; then
        clear
    else
        printf '\033[2J\033[H'
    fi
}

pause_menu() {
    printf '\nPress Enter to continue...'
    read -r _pause 2>/dev/null || true
}

config_value() {
    key="$1"
    sed -n "s/^[[:space:]]*\"$key\"[[:space:]]*:[[:space:]]*\"\([^\"]*\)\".*/\1/p" "$CONFIG_FILE" | head -n 1
}

config_number() {
    key="$1"
    sed -n "s/^[[:space:]]*\"$key\"[[:space:]]*:[[:space:]]*\([0-9][0-9]*\).*/\1/p" "$CONFIG_FILE" | head -n 1
}

get_public_host() {
    if [ -n "${SS_RUST_HOST:-}" ]; then
        printf '%s' "$SS_RUST_HOST"
        return 0
    fi
    if [ -s "$PUBLIC_HOST_FILE" ]; then
        tr -d '\r\n' < "$PUBLIC_HOST_FILE"
        return 0
    fi
    if command -v curl >/dev/null 2>&1; then
        host=$(curl -4 -fsS --max-time 5 https://api.ipify.org 2>/dev/null || true)
        [ -n "$host" ] && {
            printf '%s' "$host"
            return 0
        }
        host=$(curl -4 -fsS --max-time 5 https://ifconfig.me/ip 2>/dev/null || true)
        [ -n "$host" ] && {
            printf '%s' "$host"
            return 0
        }
    fi
    if command -v ip >/dev/null 2>&1; then
        ip -4 route get 1.1.1.1 2>/dev/null | awk '{for (i = 1; i <= NF; i++) if ($i == "src") {print $(i + 1); exit}}'
    fi
}

get_public_port() {
    if [ -n "${SS_RUST_PUBLIC_PORT:-}" ]; then
        printf '%s' "$SS_RUST_PUBLIC_PORT"
    elif [ -s "$PUBLIC_PORT_FILE" ]; then
        tr -d '\r\n' < "$PUBLIC_PORT_FILE"
    else
        config_number server_port
    fi
}

format_uri_host() {
    case "$1" in
        *:*)
            case "$1" in
                \[*\]) printf '%s' "$1" ;;
                *) printf '[%s]' "$1" ;;
            esac
            ;;
        *) printf '%s' "$1" ;;
    esac
}

b64_urlsafe() {
    if command -v base64 >/dev/null 2>&1; then
        printf '%s' "$1" | base64 2>/dev/null | tr -d '\r\n=' | tr '+/' '-_'
    elif command -v openssl >/dev/null 2>&1; then
        printf '%s' "$1" | openssl base64 2>/dev/null | tr -d '\r\n=' | tr '+/' '-_'
    else
        return 1
    fi
}

build_share_link() {
    [ -f "$CONFIG_FILE" ] || return 1
    method=$(config_value method)
    password=$(config_value password)
    port=$(get_public_port)
    host=$(get_public_host)
    [ -n "$method" ] && [ -n "$password" ] && [ -n "$port" ] && [ -n "$host" ] || return 1
    userinfo=$(b64_urlsafe "$method:$password") || return 1
    uri_host=$(format_uri_host "$host")
    printf 'ss://%s@%s:%s#shadowsocks-rust\n' "$userinfo" "$uri_host" "$port"
}

service_running() {
    case "$INIT_SYSTEM" in
        systemd) systemctl is-active --quiet ss-rust.service ;;
        openrc) rc-service ss-rust status >/dev/null 2>&1 ;;
        sysv) service ss-rust status >/dev/null 2>&1 ;;
        process)
            [ -f "$PID_FILE" ] || return 1
            pid=$(cat "$PID_FILE" 2>/dev/null || true)
            case "$pid" in
                ''|*[!0-9]*) return 1 ;;
            esac
            kill -0 "$pid" 2>/dev/null && process_matches "$pid"
            ;;
    esac
}

service_status_line() {
    if service_running; then
        printf 'running'
    else
        printf 'stopped'
    fi
}

show_share_link() {
    link=$(build_share_link 2>/dev/null || true)
    [ -n "$link" ] || {
        msg '无法生成链接，请先设置公网地址或检查配置文件。'
        return 1
    }
    printf '\n%s\n' "$link"
    msg '复制以上 ss:// 链接后，可直接导入 v2rayN。'
}

set_public_endpoint() {
    current_host=$(get_public_host || true)
    current_port=$(get_public_port || true)
    printf '公网地址 [%s]: ' "$current_host"
    read -r new_host 2>/dev/null || new_host=""
    [ -n "$new_host" ] || new_host="$current_host"
    printf '公网端口 [%s]: ' "$current_port"
    read -r new_port 2>/dev/null || new_port=""
    [ -n "$new_port" ] || new_port="$current_port"
    case "$new_port" in
        ''|*[!0-9]*) msg '端口必须是 1-65535。'; return 1 ;;
    esac
    [ "$new_port" -ge 1 ] && [ "$new_port" -le 65535 ] || {
        msg '端口必须是 1-65535。'
        return 1
    }
    printf '%s\n' "$new_host" > "$PUBLIC_HOST_FILE"
    printf '%s\n' "$new_port" > "$PUBLIC_PORT_FILE"
    chmod 600 "$PUBLIC_HOST_FILE" "$PUBLIC_PORT_FILE"
    msg "公网地址已保存: $new_host:$new_port"
}

process_matches() {
    pid="$1"
    if [ -r "/proc/$pid/cmdline" ]; then
        cmdline=$(tr '\000' ' ' < "/proc/$pid/cmdline" 2>/dev/null || true)
        case "$cmdline" in
            *"$SS_RUST_BIN"*) return 0 ;;
        esac
    fi
    if command -v ps >/dev/null 2>&1; then
        ps -p "$pid" -o args= 2>/dev/null | grep -F "$SS_RUST_BIN" >/dev/null 2>&1 && return 0
    fi
    return 1
}

install_binary() {
    arch=$(ss_arch)
    asset="shadowsocks-v${SS_RUST_VERSION}.${arch}-unknown-linux-musl.tar.xz"
    base_url="https://github.com/shadowsocks/shadowsocks-rust/releases/download/v${SS_RUST_VERSION}"
    tmp_dir=$(mktemp -d) || die '无法创建临时目录'
    trap 'rm -rf "$tmp_dir"' EXIT HUP INT TERM

    download "$base_url/$asset" "$tmp_dir/$asset" || die '下载 shadowsocks-rust 失败'
    download "$base_url/$asset.sha256" "$tmp_dir/$asset.sha256" || die '下载 SHA-256 校验文件失败'
    (cd "$tmp_dir" && sha256sum -c "$asset.sha256") || die '上游发布包 SHA-256 校验失败'
    tar -xJf "$tmp_dir/$asset" -C "$tmp_dir" ssserver || die '解压 ssserver 失败'
    [ -f "$tmp_dir/ssserver" ] || die '发布包中未找到 ssserver'

    mkdir -p "$(dirname "$SS_RUST_BIN")"
    install -m 755 "$tmp_dir/ssserver" "$SS_RUST_BIN.new.$$" || die '安装 ssserver 失败'
    "$SS_RUST_BIN.new.$$" --version >/dev/null 2>&1 || die 'ssserver 无法启动，请检查系统架构与运行库'
    mv -f "$SS_RUST_BIN.new.$$" "$SS_RUST_BIN" || die '更新 ssserver 失败'
    rm -rf "$tmp_dir"
    trap - EXIT HUP INT TERM
}

write_config() {
    mkdir -p "$SS_RUST_DIR"
    chmod 700 "$SS_RUST_DIR"
    if [ ! -f "$CONFIG_FILE" ]; then
        legacy_config="$SS_RUST_DIR/ss-rust-config.json"
        if [ -f "$legacy_config" ]; then
            cp -p "$legacy_config" "$CONFIG_FILE" || die '迁移旧配置失败'
            chmod 600 "$CONFIG_FILE"
            msg "已从旧版本迁移配置: $CONFIG_FILE"
            return 0
        fi
        if command -v base64 >/dev/null 2>&1; then
            password=$(dd if=/dev/urandom bs=32 count=1 2>/dev/null | base64 | tr -d '\r\n') || die '生成密钥失败'
        elif command -v openssl >/dev/null 2>&1; then
            password=$(openssl rand -base64 32 | tr -d '\r\n') || die '生成密钥失败'
        else
            die '首次安装需要 base64 或 openssl 生成 SS2022 密钥'
        fi
        [ -n "$password" ] || die '生成密钥失败'
        cat > "$CONFIG_FILE.tmp.$$" <<CONFIG_EOF
{
  "server": "0.0.0.0",
  "server_port": $SS_RUST_PORT,
  "password": "$password",
  "method": "2022-blake3-aes-256-gcm",
  "mode": "tcp_and_udp"
}
CONFIG_EOF
        chmod 600 "$CONFIG_FILE.tmp.$$"
        mv -f "$CONFIG_FILE.tmp.$$" "$CONFIG_FILE"
        msg "已生成配置: $CONFIG_FILE"
        msg "SS2022 密钥: $password"
        msg '请立即保存密钥，后续可从配置文件中查看。'
    fi
    chmod 600 "$CONFIG_FILE"
}

write_service() {
    case "$INIT_SYSTEM" in
        systemd)
            cat > /etc/systemd/system/ss-rust.service <<SERVICE_EOF
[Unit]
Description=Shadowsocks-rust server
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
ExecStart=$SS_RUST_BIN -c $CONFIG_FILE
Restart=on-failure
RestartSec=3
NoNewPrivileges=true
PrivateTmp=true
ProtectSystem=strict
ProtectHome=true

[Install]
WantedBy=multi-user.target
SERVICE_EOF
            systemctl daemon-reload
            systemctl enable ss-rust.service >/dev/null
            ;;
        openrc)
            cat > /etc/init.d/ss-rust <<SERVICE_EOF
#!/sbin/openrc-run
description="Shadowsocks-rust server"
command="$SS_RUST_BIN"
command_args="-c $CONFIG_FILE"
command_background="yes"
pidfile="$PID_FILE"
output_log="$LOG_FILE"
error_log="$LOG_FILE"
SERVICE_EOF
            chmod 755 /etc/init.d/ss-rust
            rc-update add ss-rust default >/dev/null 2>&1 || true
            ;;
        sysv)
            cat > /etc/init.d/ss-rust <<SERVICE_EOF
#!/bin/sh
### BEGIN INIT INFO
# Provides:          ss-rust
# Required-Start:    \$network
# Required-Stop:     \$network
# Default-Start:     2 3 4 5
# Default-Stop:      0 1 6
# Short-Description: Shadowsocks-rust server
### END INIT INFO
SS_RUST_BIN="$SS_RUST_BIN"
CONFIG_FILE="$CONFIG_FILE"
PID_FILE="$PID_FILE"
LOG_FILE="$LOG_FILE"
case "\${1:-}" in
    start)
        if [ -f "\$PID_FILE" ] && kill -0 "\$(cat \"\$PID_FILE\")" 2>/dev/null; then exit 0; fi
        nohup "\$SS_RUST_BIN" -c "\$CONFIG_FILE" >>"\$LOG_FILE" 2>&1 </dev/null &
        echo "\$!" > "\$PID_FILE"
        ;;
    stop)
        if [ -f "\$PID_FILE" ]; then
            pid=\$(cat "\$PID_FILE")
            case "\$pid" in ''|*[!0-9]*) rm -f "\$PID_FILE"; exit 0 ;; esac
            kill "\$pid" 2>/dev/null || true
            rm -f "\$PID_FILE"
        fi
        ;;
    restart|force-reload) "\$0" stop; "\$0" start ;;
    status) [ -f "\$PID_FILE" ] && kill -0 "\$(cat \"\$PID_FILE\")" 2>/dev/null ;;
    *) echo "Usage: \$0 {start|stop|restart|status}"; exit 2 ;;
esac
exit 0
SERVICE_EOF
            chmod 755 /etc/init.d/ss-rust
            if command -v update-rc.d >/dev/null 2>&1; then
                update-rc.d ss-rust defaults >/dev/null
            elif command -v chkconfig >/dev/null 2>&1; then
                chkconfig --add ss-rust
                chkconfig ss-rust on
            fi
            ;;
        process)
            ;;
    esac
}

service_start() {
    case "$INIT_SYSTEM" in
        systemd) systemctl restart ss-rust.service ;;
        openrc)
            if rc-service ss-rust status >/dev/null 2>&1; then
                rc-service ss-rust restart
            else
                rc-service ss-rust start
            fi
            ;;
        sysv) service ss-rust start ;;
        process)
            if [ -f "$PID_FILE" ]; then
                pid=$(cat "$PID_FILE")
                case "$pid" in
                    ''|*[!0-9]*) rm -f "$PID_FILE" ;;
                    *)
                        if kill -0 "$pid" 2>/dev/null && process_matches "$pid"; then
                            msg "ssserver 已在运行，PID $pid"
                            return 0
                        fi
                        rm -f "$PID_FILE"
                        ;;
                esac
            fi
            nohup "$SS_RUST_BIN" -c "$CONFIG_FILE" >>"$LOG_FILE" 2>&1 </dev/null &
            echo "$!" > "$PID_FILE"
            sleep 1
            kill -0 "$(cat "$PID_FILE")" 2>/dev/null || die "ssserver 启动失败，请查看 $LOG_FILE"
            ;;
    esac
}

service_stop() {
    case "$INIT_SYSTEM" in
        systemd) systemctl stop ss-rust.service ;;
        openrc) rc-service ss-rust stop ;;
        sysv) service ss-rust stop ;;
        process)
            if [ -f "$PID_FILE" ]; then
                pid=$(cat "$PID_FILE")
                case "$pid" in
                    ''|*[!0-9]*) rm -f "$PID_FILE"; return 0 ;;
                esac
                if process_matches "$pid"; then
                    kill "$pid" 2>/dev/null || true
                    count=0
                    while kill -0 "$pid" 2>/dev/null && [ "$count" -lt 10 ]; do
                        sleep 1
                        count=$((count + 1))
                    done
                    kill -0 "$pid" 2>/dev/null && kill -9 "$pid" 2>/dev/null || true
                fi
                rm -f "$PID_FILE"
            fi
            ;;
    esac
}

service_status() {
    case "$INIT_SYSTEM" in
        systemd) systemctl --no-pager --full status ss-rust.service ;;
        openrc) rc-service ss-rust status ;;
        sysv) service ss-rust status ;;
        process)
            if [ -f "$PID_FILE" ]; then
                pid=$(cat "$PID_FILE")
                case "$pid" in
                    ''|*[!0-9]*) ;;
                    *)
                        if kill -0 "$pid" 2>/dev/null && process_matches "$pid"; then
                            msg "ssserver 正在运行，PID $pid"
                            return 0
                        fi
                        ;;
                esac
            fi
            msg 'ssserver 已停止'
            return 1
            ;;
    esac
}

show_menu_logs() {
    if [ -f "$LOG_FILE" ]; then
        tail -n 100 "$LOG_FILE"
    elif [ "$INIT_SYSTEM" = systemd ]; then
        journalctl -u ss-rust.service -n 100 --no-pager
    else
        msg '暂时没有日志。'
    fi
}

uninstall_all() {
    service_stop || true
    if [ "$INIT_SYSTEM" = systemd ]; then
        systemctl disable ss-rust.service >/dev/null 2>&1 || true
        rm -f /etc/systemd/system/ss-rust.service
        systemctl daemon-reload
    elif [ "$INIT_SYSTEM" = openrc ]; then
        rc-update del ss-rust default >/dev/null 2>&1 || true
        rm -f /etc/init.d/ss-rust
    elif [ "$INIT_SYSTEM" = sysv ]; then
        if command -v update-rc.d >/dev/null 2>&1; then
            update-rc.d -f ss-rust remove >/dev/null 2>&1 || true
        elif command -v chkconfig >/dev/null 2>&1; then
            chkconfig --del ss-rust >/dev/null 2>&1 || true
        fi
        rm -f /etc/init.d/ss-rust
    fi
    rm -f "$SS_RUST_BIN" "$SS_RUST_CTL" "$SS_RUST_LEGACY_CTL" "$SS_RUST_INSTALLER" "$PID_FILE"
    msg "程序和服务已移除，配置保留在 $CONFIG_FILE"
}

management_menu() {
    while :; do
        clear_screen
        printf '\033[36m============================================================\033[0m\n'
        printf '\033[1m Shadowsocks-rust 极简版\033[0m\n'
        printf ' 状态: %s | 端口: %s | 地址: %s\n' "$(service_status_line)" "$(get_public_port)" "$(get_public_host || printf '未设置')"
        printf '\033[36m============================================================\033[0m\n'
        printf ' 1. 启动服务                 2. 停止服务\n'
        printf ' 3. 重启服务                 4. 查看服务状态\n'
        printf ' 5. 查看 v2rayN 分享链接     6. 设置公网地址和端口\n'
        printf ' 7. 查看最近日志             8. 卸载 Shadowsocks-rust\n'
        printf '                            0. 退出\n'
        printf '请选择: '
        read -r choice 2>/dev/null || return 0
        case "$choice" in
            1) service_start; pause_menu ;;
            2) service_stop; pause_menu ;;
            3) service_stop; service_start; pause_menu ;;
            4) service_status; pause_menu ;;
            5) show_share_link; pause_menu ;;
            6) set_public_endpoint; pause_menu ;;
            7) show_menu_logs; pause_menu ;;
            8) uninstall_all; return 0 ;;
            0|'') return 0 ;;
            *) msg '无效选项。'; sleep 1 ;;
        esac
    done
}

install_all() {
    require_root
    ensure_dependencies
    validate_port
    detect_init
    install_binary
    write_config
    install -m 755 "$0" "$SS_RUST_INSTALLER.new.$$"
    mv -f "$SS_RUST_INSTALLER.new.$$" "$SS_RUST_INSTALLER"
    cat > "$SS_RUST_CTL.new.$$" <<WRAPPER_EOF
#!/bin/sh
SS_RUST_DIR="\${SS_RUST_DIR:-$SS_RUST_DIR}"
export SS_RUST_DIR
exec "$SS_RUST_INSTALLER" "\$@"
WRAPPER_EOF
    chmod 755 "$SS_RUST_CTL.new.$$"
    mv -f "$SS_RUST_CTL.new.$$" "$SS_RUST_CTL"
    ln -sf "$SS_RUST_CTL" "$SS_RUST_LEGACY_CTL"
    write_service
    service_start
    msg "Shadowsocks-rust $SS_RUST_VERSION 已启动，监听 TCP/UDP 端口。"
}

usage() {
    cat <<'USAGE_EOF'
ss-rust-one-click.sh [install|start|stop|restart|status|logs|menu|link|uninstall]

命令:
  install     下载并安装 ssserver，生成配置和系统服务
  start       启动服务
  stop        停止服务
  restart     重启服务
  status      查看服务状态
  logs        查看最近日志
  uninstall   移除程序和服务，保留配置

环境变量:
  SS_RUST_PORT     新配置监听端口，默认 8388
  SS_RUST_VERSION  shadowsocks-rust 版本，默认 1.25.0
USAGE_EOF
}

action="${1:-}"
if [ -z "$action" ]; then
    if [ -x "$SS_RUST_BIN" ] && [ -f "$CONFIG_FILE" ]; then
        action=menu
    else
        action=install
    fi
fi
case "$action" in
    install) install_all ;;
    help|-h|--help) usage ;;
    menu)
        require_root
        detect_init
        management_menu
        ;;
    link)
        require_root
        detect_init
        show_share_link
        ;;
    start|stop|restart|status|logs|uninstall)
        require_root
        detect_init
        case "$action" in
            start) service_start ;;
            stop) service_stop ;;
            restart) service_stop; service_start ;;
            status) service_status ;;
            logs)
                if [ "$INIT_SYSTEM" = systemd ]; then
                    journalctl -u ss-rust.service -n 100 --no-pager
                elif command -v tail >/dev/null 2>&1; then
                    tail -n 100 -f "$LOG_FILE"
                fi
                ;;
            uninstall)
                service_stop || true
                if [ "$INIT_SYSTEM" = systemd ]; then
                    systemctl disable ss-rust.service >/dev/null 2>&1 || true
                    rm -f /etc/systemd/system/ss-rust.service
                    systemctl daemon-reload
                elif [ "$INIT_SYSTEM" = openrc ]; then
                    rc-update del ss-rust default >/dev/null 2>&1 || true
                    rm -f /etc/init.d/ss-rust
                elif [ "$INIT_SYSTEM" = sysv ]; then
                    if command -v update-rc.d >/dev/null 2>&1; then
                        update-rc.d -f ss-rust remove >/dev/null 2>&1 || true
                    elif command -v chkconfig >/dev/null 2>&1; then
                        chkconfig --del ss-rust >/dev/null 2>&1 || true
                    fi
                    rm -f /etc/init.d/ss-rust
                fi
                rm -f "$SS_RUST_BIN" "$SS_RUST_CTL" "$SS_RUST_LEGACY_CTL" "$SS_RUST_INSTALLER" "$PID_FILE"
                msg "程序和服务已移除，配置保留在 $CONFIG_FILE"
                ;;
        esac
        ;;
    *) usage; die "未知命令: $action" ;;
esac
