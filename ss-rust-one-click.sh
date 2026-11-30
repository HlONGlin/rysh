#!/bin/sh
set -eu

SS_RUST_DIR="${SS_RUST_DIR:-/opt/rysh-ss-rust}"
SS_RUST_BIN="/usr/local/bin/ssserver"
SS_RUST_CTL="/usr/local/bin/ss-rust"
SS_RUST_INSTALLER="/usr/local/bin/ss-rust-installer"
SS_RUST_PORT="${SS_RUST_PORT:-8388}"
SS_RUST_VERSION="${SS_RUST_VERSION:-1.25.0}"
CONFIG_FILE="$SS_RUST_DIR/config.json"
PID_FILE="$SS_RUST_DIR/ssserver.pid"
LOG_FILE="$SS_RUST_DIR/ssserver.log"
INIT_SYSTEM=process

msg() { printf '%s\n' "$*"; }
die() { printf '错误: %s\n' "$*" >&2; exit 1; }

require_root() {
    [ "$(id -u)" -eq 0 ] || die '请使用 root 运行安装器'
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

install_all() {
    require_root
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
    write_service
    service_start
    msg "Shadowsocks-rust $SS_RUST_VERSION 已启动，监听 TCP/UDP 端口。"
}

usage() {
    cat <<'USAGE_EOF'
ss-rust-one-click.sh [install|start|stop|restart|status|logs|uninstall]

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

action="${1:-install}"
case "$action" in
    install) install_all ;;
    help|-h|--help) usage ;;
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
                rm -f "$SS_RUST_BIN" "$SS_RUST_CTL" "$SS_RUST_INSTALLER" "$PID_FILE"
                msg "程序和服务已移除，配置保留在 $CONFIG_FILE"
                ;;
        esac
        ;;
    *) usage; die "未知命令: $action" ;;
esac
