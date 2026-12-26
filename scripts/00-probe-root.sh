#!/usr/bin/env bash
# 探测当前 root 环境支持哪些能力（阶段 0 排障）。只读检测 + /tmp 下临时测试，不改系统。
# 用法：sudo bash scripts/00-probe-root.sh
set -u

[ "${EUID:-$(id -u)}" -eq 0 ] || { echo "请用 root 运行: sudo bash $0"; exit 1; }

echo "== 身份 / 内核 =="
id
uname -a
echo "CapEff: $(awk '/CapEff/{print $2}' /proc/self/status)"

echo
echo "== 根文件系统 =="
findmnt -n -o TARGET,FSTYPE,SOURCE / 2>/dev/null || mount | grep ' on / '
echo "overlay 根: $(mount | grep -c ' on / type overlay')"
echo "container 迹象: /run/.containerenv=$([ -e /run/.containerenv ] && echo yes || echo no) /.dockerenv=$([ -e /.dockerenv ] && echo yes || echo no)"

echo
echo "== 设备节点 =="
for d in /dev/loop-control /dev/loop0 /dev/kvm "/dev/null"; do
  if [ -e "$d" ]; then echo "有   $d ($(ls -l "$d" | awk '{print $1,$5,$6}'))"; else echo "无   $d"; fi
done

echo
echo "== 逐项能力测试 =="
chroot / /bin/true 2>/dev/null && echo "OK    chroot" || echo "FAIL  chroot"

T="$(mktemp -d /tmp/probe-root.XXXXXX)" || exit 1
if mount -t tmpfs tmpfs "$T" 2>/dev/null; then echo "OK    mount tmpfs"; umount "$T"; else echo "FAIL  mount tmpfs (无 CAP_SYS_ADMIN 或 seccomp 拦截)"; fi
mkdir -p "$T/b"
if mount --bind /usr "$T/b" 2>/dev/null; then echo "OK    mount --bind"; umount "$T/b"; else echo "FAIL  mount --bind"; fi
mkdir -p "$T/dev"
if mknod "$T/dev/null" c 1 3 2>/dev/null; then echo "OK    mknod"; else echo "FAIL  mknod"; fi
if modprobe loop 2>/dev/null; then echo "OK    modprobe loop"; else echo "FAIL  modprobe loop"; fi
if losetup --find >/dev/null 2>&1; then echo "OK    losetup --find"; else echo "FAIL  losetup --find"; fi
rm -rf "$T"

echo
echo "== 结论参考 =="
echo "- chroot OK 且 mount OK：目录模式(02-setup-lfs.sh)可完整走 LFS 流程"
echo "- 仅 chroot OK、mount FAIL：仍可编译，但 chroot 内虚拟文件系统需用 mknod 等替代方案"
echo "- chroot FAIL：无法在本机原生构建，需改为 QEMU 虚拟机里构建"
