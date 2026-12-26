#!/usr/bin/env bash
# 手动进入 LFS chroot 环境（自动先挂载虚拟文件系统）。需要 root。
# 用法：sudo bash scripts/39-enter-chroot.sh
# 退出：在 chroot 里输入 exit
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
LFS="${LFS:-/mnt/lfs}"

[ "${EUID:-$(id -u)}" -eq 0 ] || { echo "ERROR: 请用 root 运行: sudo bash $0" >&2; exit 1; }
. "$ROOT/scripts/lib-chroot.sh"

chroot_mount
echo "[chroot] 进入 $LFS （环境同 LFS 7.4 节；exit 退出，虚拟文件系统保持挂载）"
chroot_run
