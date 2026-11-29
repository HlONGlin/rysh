#!/bin/sh
set -eu

SS_RUST_REPO_RAW="${SS_RUST_REPO_RAW:-https://raw.githubusercontent.com/HlONGlin/rysh/main}"
SS_RUST_DIR="${SS_RUST_DIR:-/opt/rysh-ss-rust}"
SS_RUST_PORT="${SS_RUST_PORT:-8388}"
SS_RUST_VERSION="${SS_RUST_VERSION:-1.25.0}"
COMPOSE_FILE="$SS_RUST_DIR/compose.ss-rust.yaml"
RUNTIME=""

msg() { printf '%s\n' "$*"; }
die() { printf '错误: %s\n' "$*" >&2; exit 1; }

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

select_runtime() {
    if command -v podman >/dev/null 2>&1 && podman compose version >/dev/null 2>&1; then
        RUNTIME=podman
    elif command -v docker >/dev/null 2>&1 && docker compose version >/dev/null 2>&1; then
        RUNTIME=docker
    elif command -v docker-compose >/dev/null 2>&1; then
        RUNTIME=docker-compose
    else
        die '未找到 Podman Compose、Docker Compose 或 docker-compose'
    fi
}

compose() {
    case "$RUNTIME" in
        podman) podman compose -f "$COMPOSE_FILE" "$@" ;;
        docker) docker compose -f "$COMPOSE_FILE" "$@" ;;
        docker-compose) docker-compose -f "$COMPOSE_FILE" "$@" ;;
    esac
}

prepare_files() {
    mkdir -p "$SS_RUST_DIR" || die "无法创建目录: $SS_RUST_DIR"
    download "$SS_RUST_REPO_RAW/Containerfile.ss-rust" "$SS_RUST_DIR/Containerfile.ss-rust" || die '下载容器构建文件失败'
    download "$SS_RUST_REPO_RAW/compose.ss-rust.yaml" "$COMPOSE_FILE" || die '下载 Compose 配置失败'
    chmod 600 "$COMPOSE_FILE"

    config_file="$SS_RUST_DIR/ss-rust-config.json"
    if [ ! -f "$config_file" ]; then
        command -v openssl >/dev/null 2>&1 || die '首次安装需要 openssl 生成随机密钥'
        password=$(openssl rand -base64 32 | tr -d '\r\n') || die '生成密钥失败'
        cat > "$config_file" <<CONFIG_EOF
{
  "server": "0.0.0.0",
  "server_port": 8388,
  "password": "$password",
  "method": "2022-blake3-aes-256-gcm",
  "mode": "tcp_and_udp"
}
CONFIG_EOF
        chmod 600 "$config_file"
        msg "已生成配置: $config_file"
        msg "SS2022 密钥: $password"
        msg '请立即保存密钥，之后可从配置文件中查看。'
    fi
}

case "${1:-install}" in
    install|start|stop|status|logs|uninstall) action="${1:-install}" ;;
    help|-h|--help)
        cat <<'USAGE_EOF'
ss-rust-one-click.sh [install|start|stop|status|logs|uninstall]

环境变量:
  SS_RUST_DIR      安装目录，默认 /opt/rysh-ss-rust
  SS_RUST_PORT     宿主机端口，默认 8388
  SS_RUST_VERSION  shadowsocks-rust 版本，默认 1.25.0
USAGE_EOF
        exit 0
        ;;
    *) die "未知命令: $1（运行 --help 查看用法）" ;;
esac

case "$SS_RUST_PORT" in
    ''|*[!0-9]*) die 'SS_RUST_PORT 必须是 1-65535 之间的端口号' ;;
esac
[ "$SS_RUST_PORT" -ge 1 ] && [ "$SS_RUST_PORT" -le 65535 ] || die 'SS_RUST_PORT 必须是 1-65535 之间的端口号'

select_runtime
export SS_RUST_PORT SS_RUST_VERSION

if [ "$action" = install ]; then
    prepare_files
    compose up -d --build
    msg "Shadowsocks-rust 已启动，监听 TCP/UDP $SS_RUST_PORT。"
elif [ "$action" = start ]; then
    [ -f "$COMPOSE_FILE" ] || prepare_files
    compose up -d --build
elif [ "$action" = stop ]; then
    compose stop
elif [ "$action" = status ]; then
    compose ps
elif [ "$action" = logs ]; then
    compose logs -f
else
    compose down
    msg "容器已移除，配置仍保存在 $SS_RUST_DIR。"
fi
