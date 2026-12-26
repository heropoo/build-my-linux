#!/usr/bin/env bash
# 卸载 LFS 的 chroot 虚拟文件系统（/dev /dev/pts /proc /sys /run [/dev/shm]）。需要 root。
# 用法：sudo bash scripts/39-umount-chroot.sh
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
LFS="${LFS:-/mnt/lfs}"

[ "${EUID:-$(id -u)}" -eq 0 ] || { echo "ERROR: 请用 root 运行: sudo bash $0" >&2; exit 1; }
. "$ROOT/scripts/lib-chroot.sh"

chroot_umount
echo "[chroot] 虚拟文件系统已卸载（剩余的 $LFS 挂载：$(mount | grep -c " $LFS/" || true) 条）"
