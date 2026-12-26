#!/usr/bin/env bash
# 共用函数：chroot 虚拟文件系统挂载 / 卸载 / 进入 chroot 执行
# 对应 LFS 13.1 第 7.3 节与 7.4 节；只能在宿主机侧以 root source 使用：
#   . "$ROOT/scripts/lib-chroot.sh"
# 提供：chroot_pre_mounted / chroot_mount / chroot_umount / chroot_run
: "${LFS:=/mnt/lfs}"

chroot_pre_mounted() {
  mountpoint -q "$LFS/proc" || mountpoint -q "$LFS/dev/pts"
}

chroot_mount() {
  mkdir -pv "$LFS"/{dev,proc,sys,run} >/dev/null
  mountpoint -q "$LFS/dev"     || mount -v --bind /dev "$LFS/dev"
  mountpoint -q "$LFS/dev/pts" || mount -vt devpts devpts -o gid=5,mode=0620 "$LFS/dev/pts"
  mountpoint -q "$LFS/proc"    || mount -vt proc proc "$LFS/proc"
  mountpoint -q "$LFS/sys"     || mount -vt sysfs sysfs "$LFS/sys"
  mountpoint -q "$LFS/run"     || mount -vt tmpfs tmpfs "$LFS/run"
  if [ -h "$LFS/dev/shm" ]; then
    install -v -d -m 1777 "$LFS$(realpath /dev/shm)"
  else
    mountpoint -q "$LFS/dev/shm" || mount -vt tmpfs -o nosuid,nodev tmpfs "$LFS/dev/shm"
  fi
  echo "[chroot] 虚拟文件系统已挂载：$(mount | grep -c " $LFS/" || true) 条"
}

chroot_umount() {
  if mountpoint -q "$LFS/dev/shm"; then umount -v "$LFS/dev/shm" || true; fi
  local m
  for m in "$LFS/dev/pts" "$LFS/sys" "$LFS/proc" "$LFS/run" "$LFS/dev"; do
    if mountpoint -q "$m"; then
      umount -v "$m" || echo "[chroot] 警告：$m 仍被占用，未能卸载（先退出 chroot / 结束占用进程）" >&2
    fi
  done
}

chroot_run() {
  # chroot_run <chroot 内的命令...>；环境变量严格按书上 7.4 节（env -i）
  local jobs="${JOBS:-$(nproc)}"
  chroot "$LFS" /usr/bin/env -i \
      HOME=/root \
      TERM="${TERM:-xterm}" \
      PS1='(lfs chroot) \u:\w\$ ' \
      PATH=/usr/bin:/usr/sbin \
      MAKEFLAGS="-j$jobs" \
      TESTSUITEFLAGS="-j$jobs" \
      JOBS="$jobs" \
      FORCE="${FORCE:-0}" \
      CHROOTED=1 \
      /bin/bash --login +h "$@"
}
