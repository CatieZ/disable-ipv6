#!/usr/bin/env bash
set -euo pipefail

SYSCTL_FILE="/etc/sysctl.d/99-disable-ipv6.conf"
GRUB_FILE="/etc/default/grub"
BACKUP_ROOT="/var/backups/disable-ipv6"
GRUB_TOKEN="ipv6.disable=1"

MODE="disable"
FULL=0
FORCE=0
YES=0
DRY_RUN=0
STATUS=0

usage() {
  cat <<'EOF'
关闭 / 恢复 Linux IPv6（默认只做持久化 sysctl，不修改 GRUB）

用法:
  sudo bash disable-ipv6.sh                # 关闭 IPv6
  sudo bash disable-ipv6.sh --full         # 关闭 IPv6，并加内核参数（需重启）
  sudo bash disable-ipv6.sh --enable       # 恢复 IPv6
  sudo bash disable-ipv6.sh --status       # 查看当前状态
  sudo bash disable-ipv6.sh --dry-run      # 只打印将执行的操作

选项:
  --full       同时写入 GRUB ipv6.disable=1，彻底禁用（需要重启）
  --enable     恢复 IPv6
  --status     查看状态，不修改
  --dry-run    不修改，只打印
  --yes        跳过确认
  --force      当前 SSH 使用 IPv6 时仍继续（危险，可能断线）
  -h, --help   显示帮助

说明:
  默认写入 /etc/sysctl.d/99-disable-ipv6.conf 并立即生效，重启后仍然有效。
  如果内核把 IPv6 编译进内核，--full 会在下次启动时完全禁用 IPv6。
  修改前会备份到 /var/backups/disable-ipv6/<时间>/。
EOF
}

log()  { printf '%s\n' "$*"; }
warn() { printf '警告: %s\n' "$*" >&2; }
die()  { printf '错误: %s\n' "$*" >&2; exit 1; }

while [[ $# -gt 0 ]]; do
  case "$1" in
    --full) FULL=1 ;;
    --enable) MODE="enable" ;;
    --status) STATUS=1 ;;
    --dry-run) DRY_RUN=1 ;;
    --yes) YES=1 ;;
    --force) FORCE=1 ;;
    -h|--help) usage; exit 0 ;;
    *) die "未知参数: $1（使用 --help 查看用法）" ;;
  esac
  shift
done

backup_file() {
  local src="$1" rel dst
  [[ -e "$src" ]] || return 0
  rel="${src#/}"
  dst="$BACKUP_DIR/files/$rel"
  mkdir -p "$(dirname "$dst")"
  cp -a "$src" "$dst"
  log "已备份: $src -> $dst"
}

need_root() {
  [[ "$(id -u)" -eq 0 ]] || die "应用修改需要 root，请使用 sudo"
}

show_status() {
  log "IPv6 sysctl:"
  for key in \
    net.ipv6.conf.all.disable_ipv6 \
    net.ipv6.conf.default.disable_ipv6 \
    net.ipv6.conf.lo.disable_ipv6; do
    printf '  %-45s = %s\n' "$key" "$(sysctl -n "$key" 2>/dev/null || echo 'n/a')"
  done
  if command -v ip >/dev/null 2>&1; then
    log "IPv6 地址:"
    ip -6 addr show scope global 2>/dev/null || true
    log "IPv6 默认路由:"
    ip -6 route show default 2>/dev/null || true
  fi
  log "持久化文件: $SYSCTL_FILE $([[ -f "$SYSCTL_FILE" ]] && echo '存在' || echo '不存在')"
  if [[ -f "$GRUB_FILE" ]] && grep -q "$GRUB_TOKEN" "$GRUB_FILE"; then
    log "GRUB: 已包含 $GRUB_TOKEN（重启后彻底禁用）"
  else
    log "GRUB: 未包含 $GRUB_TOKEN"
  fi
}

if [[ "$STATUS" -eq 1 ]]; then
  show_status
  exit 0
fi

if [[ "$FULL" -eq 1 && "$MODE" == "enable" ]]; then
  die "--full 与 --enable 不能同时使用"
fi

if [[ "$DRY_RUN" -eq 0 ]]; then
  need_root
fi

# 如果 SSH 走 IPv6，立即关闭会让当前会话断开。
if [[ "$DRY_RUN" -eq 0 && -n "${SSH_CONNECTION:-}" ]]; then
  read -r _client server_ip _client_port _server_port <<<"$SSH_CONNECTION" || true
  if [[ "${server_ip:-}" == *:* && "$FORCE" -ne 1 ]]; then
    die "当前 SSH 连接使用 IPv6（服务器地址 $server_ip）。关闭后会断线；确认有控制台时加 --force"
  fi
fi

if [[ "$MODE" == "enable" ]]; then
  log "模式: 恢复 IPv6"
else
  log "模式: 关闭 IPv6$([[ "$FULL" -eq 1 ]] && echo ' + GRUB 内核参数')"
fi
if [[ "$DRY_RUN" -eq 1 ]]; then
  log "dry-run: 不修改系统"
fi

if [[ "$YES" -ne 1 && "$DRY_RUN" -eq 0 ]]; then
  printf '继续？输入 yes: '
  read -r answer
  [[ "$answer" == "yes" || "$answer" == "y" ]] || { log "已取消"; exit 0; }
fi

if [[ "$DRY_RUN" -eq 0 ]]; then
  BACKUP_DIR="$BACKUP_ROOT/$(date +%Y%m%d-%H%M%S)"
  mkdir -p "$BACKUP_DIR/files"
  backup_file "$SYSCTL_FILE"
  backup_file "$GRUB_FILE"
fi

if [[ "$MODE" == "enable" ]]; then
  if [[ "$DRY_RUN" -eq 1 ]]; then
    log "将删除 $SYSCTL_FILE"
    log "将设置 disable_ipv6=0"
  else
    rm -f "$SYSCTL_FILE"
    sysctl -w net.ipv6.conf.all.disable_ipv6=0 >/dev/null 2>&1 || true
    sysctl -w net.ipv6.conf.default.disable_ipv6=0 >/dev/null 2>&1 || true
    sysctl -w net.ipv6.conf.lo.disable_ipv6=0 >/dev/null 2>&1 || true
    if command -v sysctl >/dev/null 2>&1; then
      sysctl --system >/dev/null 2>&1 || true
    fi
  fi

  if [[ -f "$GRUB_FILE" ]] && grep -q "$GRUB_TOKEN" "$GRUB_FILE"; then
    if [[ "$DRY_RUN" -eq 1 ]]; then
      log "将从 $GRUB_FILE 移除 $GRUB_TOKEN"
    else
      sed -i -E "s/(^|[[:space:]])${GRUB_TOKEN//./\\.}([[:space:]]|$)/ /g" "$GRUB_FILE"
      sed -i -E 's/[[:space:]]+/ /g; s/[[:space:]]+$//' "$GRUB_FILE"
      if command -v update-grub >/dev/null 2>&1; then
        update-grub
      elif command -v grub2-mkconfig >/dev/null 2>&1; then
        grub2-mkconfig -o /boot/grub2/grub.cfg
      elif command -v grub-mkconfig >/dev/null 2>&1; then
        grub-mkconfig -o /boot/grub/grub.cfg
      else
        warn "找不到 update-grub/grub-mkconfig，请手动更新 GRUB"
      fi
    fi
  fi
  if [[ "$DRY_RUN" -eq 1 ]]; then
    log "dry-run 完成：未修改系统"
  else
    log "IPv6 已恢复。GRUB 的 ipv6.disable=1 需要重启后彻底生效。"
    show_status
  fi
  exit 0
fi

# 关闭 IPv6
if [[ "$DRY_RUN" -eq 1 ]]; then
  log "将写入 $SYSCTL_FILE"
  log "将设置 all/default/lo disable_ipv6=1"
else
  cat >"$SYSCTL_FILE" <<'EOF'
# Managed by disable-ipv6.sh
# Remove this file or run disable-ipv6.sh --enable to restore IPv6.
net.ipv6.conf.all.disable_ipv6 = 1
net.ipv6.conf.default.disable_ipv6 = 1
net.ipv6.conf.lo.disable_ipv6 = 1
EOF
  chmod 0644 "$SYSCTL_FILE"

  sysctl -w net.ipv6.conf.all.disable_ipv6=1 >/dev/null 2>&1 || true
  sysctl -w net.ipv6.conf.default.disable_ipv6=1 >/dev/null 2>&1 || true
  sysctl -w net.ipv6.conf.lo.disable_ipv6=1 >/dev/null 2>&1 || true
  if command -v sysctl >/dev/null 2>&1; then
    sysctl --system >/dev/null 2>&1 || true
  fi
fi

if [[ "$FULL" -eq 1 ]]; then
  if [[ ! -f "$GRUB_FILE" ]]; then
    warn "$GRUB_FILE 不存在，跳过 GRUB"
  elif grep -q "$GRUB_TOKEN" "$GRUB_FILE"; then
    log "GRUB 已包含 $GRUB_TOKEN，无需修改"
  elif [[ "$DRY_RUN" -eq 1 ]]; then
    log "将在 $GRUB_FILE 的 GRUB_CMDLINE_LINUX_DEFAULT 加入 $GRUB_TOKEN"
  else
    if grep -q '^GRUB_CMDLINE_LINUX_DEFAULT=' "$GRUB_FILE"; then
      sed -i -E "s/^(GRUB_CMDLINE_LINUX_DEFAULT=\")([^\"]*)(\")/\1\2 ${GRUB_TOKEN}\3/" "$GRUB_FILE"
    else
      printf '\nGRUB_CMDLINE_LINUX_DEFAULT="%s"\n' "$GRUB_TOKEN" >>"$GRUB_FILE"
    fi
    if command -v update-grub >/dev/null 2>&1; then
      update-grub
    elif command -v grub2-mkconfig >/dev/null 2>&1; then
      grub2-mkconfig -o /boot/grub2/grub.cfg
    elif command -v grub-mkconfig >/dev/null 2>&1; then
      grub-mkconfig -o /boot/grub/grub.cfg
    else
      warn "找不到 update-grub/grub-mkconfig，请手动更新 GRUB"
    fi
    log "已加入 GRUB 参数，重启后内核将完全禁用 IPv6。"
  fi
fi

if [[ "$DRY_RUN" -eq 1 ]]; then
  log "dry-run 完成：未修改系统"
else
  log "IPv6 已关闭。当前状态："
  show_status
fi

if [[ "$FULL" -eq 1 ]]; then
  if [[ "$DRY_RUN" -eq 1 ]]; then
    log "重启后 ipv6.disable=1 将完全生效。"
  else
    log "请重启使 ipv6.disable=1 完全生效。"
  fi
fi

if [[ "$DRY_RUN" -eq 0 && -n "${SSH_CONNECTION:-}" ]]; then
  warn "当前 SSH 会话可能会在 IPv6 地址被移除后断开；请保持控制台可用。"
fi
