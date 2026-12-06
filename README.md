# disable-ipv6

Linux IPv6 一键关闭/恢复脚本。完整工具 `lsharden` 的源码仓库保持私有；这里只放可公开执行的独立脚本。

## 一键关闭 IPv6（Debian / Ubuntu / Linux）

先下载到 `/tmp`，检查后再执行：

```bash
curl -fsSL https://raw.githubusercontent.com/CatieZ/disable-ipv6/main/disable-ipv6.sh -o /tmp/disable-ipv6.sh
less /tmp/disable-ipv6.sh
sudo bash /tmp/disable-ipv6.sh --status
sudo bash /tmp/disable-ipv6.sh
```

真正的一条命令：

```bash
curl -fsSL https://raw.githubusercontent.com/CatieZ/disable-ipv6/main/disable-ipv6.sh -o /tmp/disable-ipv6.sh && sudo bash /tmp/disable-ipv6.sh
```

也可以直接管道执行，但必须加 `--yes`，否则脚本的交互确认无法从管道读取：

```bash
curl -fsSL https://raw.githubusercontent.com/CatieZ/disable-ipv6/main/disable-ipv6.sh | sudo bash -s -- --yes
```

## 其他用法

```bash
# 查看状态
sudo bash /tmp/disable-ipv6.sh --status

# 关闭 IPv6，持久化，立即生效
sudo bash /tmp/disable-ipv6.sh

# 同时加 GRUB ipv6.disable=1，重启后彻底禁用
sudo bash /tmp/disable-ipv6.sh --full

# 恢复
sudo bash /tmp/disable-ipv6.sh --enable

# 只演练
sudo bash /tmp/disable-ipv6.sh --dry-run
```

## 注意

- 需要 root。
- 默认写 `/etc/sysctl.d/99-disable-ipv6.conf`，立即生效并持久化。
- `--full` 会修改 `/etc/default/grub` 并执行 `update-grub`，需要重启。
- 修改前备份到 `/var/backups/disable-ipv6/`。
- 如果当前 SSH 走 IPv6，脚本会拒绝执行；请使用 IPv4 或确保有云控制台后再加 `--force`。
- `curl | bash` 请只在你信任仓库内容时使用；推荐先下载、检查、再执行。

## 相关仓库

私有完整工具：`CatieZ/lsharden`
