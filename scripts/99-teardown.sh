#!/usr/bin/env bash
# 卸载目标盘并释放 loop 设备（重启前 / 需要重新挂载前用）。需要 root。
# 用法：sudo bash scripts/99-teardown.sh
set -euo pipefail

[ "${EUID:-$(id -u)}" -eq 0 ] || { echo "请用 root 运行: sudo bash $0"; exit 1; }

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
IMG="${IMG:-$ROOT/images/lfs.img}"
LFS="${LFS:-/mnt/lfs}"

for m in "$LFS/boot/efi" "$LFS"; do
  if mountpoint -q "$m"; then
    echo "umount $m"
    umount "$m" || echo "警告：$m 忙，先退出 chroot / 关闭占用它的进程"
  fi
done

LOOP="$(losetup -j "$IMG" | head -n1 | cut -d: -f1 || true)"
if [ -n "$LOOP" ]; then
  echo "释放 $LOOP"
  losetup -d "$LOOP"
else
  echo "$IMG 没有关联的 loop 设备"
fi
