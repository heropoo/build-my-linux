#!/usr/bin/env bash
# 阶段 0：创建 LFS 目标盘镜像 -> 分区 -> 格式化 -> 挂载 -> 目录骨架 -> lfs 用户
# 幂等，可重复执行。需要 root（在真实终端里运行）：
#   sudo bash scripts/02-create-disk.sh
#
# 可用环境变量覆盖：IMG SIZE LFS LFS_USER LFS_PASS
set -euo pipefail

[ "${EUID:-$(id -u)}" -eq 0 ] || { echo "请用 root 运行: sudo bash $0"; exit 1; }

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
IMG="${IMG:-$ROOT/images/lfs.img}"
SIZE="${SIZE:-40G}"            # 稀疏文件；实际占用随写入增长
ESP_MIB="${ESP_MIB:-1024}"     # EFI 系统分区大小（MiB）
LFS="${LFS:-/mnt/lfs}"
LFS_USER="${LFS_USER:-lfs}"
LFS_PASS="${LFS_PASS:-lfs}"    # 仅构建用户，跑完可 passwd lfs 改掉

step() { printf '\n==> %s\n' "$*"; }
die()  { echo "ERROR: $*" >&2; exit 1; }

# 全部输出同时写入 logs/02-create-disk.log，失败时自动记下出错行
mkdir -p "$ROOT/logs"
LOG="${LOG:-$ROOT/logs/02-create-disk.log}"
exec > >(tee "$LOG") 2>&1
trap 'echo "[!!] 第 ${LINENO} 行失败（退出码 $?）：$BASH_COMMAND" >&2' ERR

for c in parted losetup mkfs.vfat mkfs.ext4 blkid; do
  command -v "$c" >/dev/null 2>&1 || die "缺少命令 $c，请先运行 scripts/01-install-deps.sh"
done

# ---------- 1. 稀疏镜像 + GPT ----------
step "镜像：$IMG（逻辑大小 $SIZE）"
mkdir -p "$(dirname "$IMG")"
[ -f "$IMG" ] || truncate -s "$SIZE" "$IMG"

if ! parted -s "$IMG" print 2>/dev/null | grep -q "Partition Table: gpt"; then
  step "创建 GPT：p1 BIOS boot 1MiB | p2 EFI ${ESP_MIB}MiB | p3 根分区 剩余空间"
  parted -s "$IMG" mklabel gpt
  # 注意：GPT 分区名不能带空格，否则 parted 会把后半截当成文件系统类型
  parted -s "$IMG" unit MiB mkpart biosboot 1 2
  parted -s "$IMG" set 1 bios_grub on
  parted -s "$IMG" unit MiB mkpart ESP fat32 2 $((2 + ESP_MIB))
  parted -s "$IMG" set 2 esp on
  parted -s "$IMG" unit MiB mkpart lfs ext4 $((2 + ESP_MIB)) 100%
else
  echo "镜像已有 GPT，保留现有分区表"
fi
parted -s "$IMG" unit MiB print

# ---------- 2. 挂到 loop ----------
step "关联 loop 设备"
modprobe loop 2>/dev/null || true
LOOP="$(losetup -j "$IMG" 2>/dev/null | head -n1 | cut -d: -f1 || true)"
if [ -z "$LOOP" ]; then
  if ! out="$(losetup --find --show --partscan "$IMG" 2>&1)"; then
    echo "losetup 报错：$out"
    echo "已占用的 loop 设备："; losetup -a 2>&1 || true
    echo "loop 模块状态："; lsmod 2>/dev/null | grep -E '^loop' || echo "  loop 模块未加载"
    die "无法把 $IMG 关联到 loop 设备"
  fi
  LOOP="$out"
  partprobe "$LOOP" 2>/dev/null || true
fi
echo "LOOP=$LOOP"
P_EFI="${LOOP}p2"
P_ROOT="${LOOP}p3"

# 等内核扫描出分区节点
command -v udevadm >/dev/null 2>&1 && udevadm settle 2>/dev/null || true
for _ in $(seq 1 25); do
  [ -b "$P_EFI" ] && [ -b "$P_ROOT" ] && break
  sleep 0.2
done
# 还没出现就用 partx 兜底再催一次
if [ ! -b "$P_EFI" ] || [ ! -b "$P_ROOT" ]; then
  partx -a "$LOOP" 2>/dev/null || true
  sleep 0.5
fi
for d in "$P_EFI" "$P_ROOT"; do
  if [ ! -b "$d" ]; then
    echo "当前块设备："; lsblk -o NAME,SIZE,TYPE "$LOOP" 2>&1 || true
    echo "/dev 下的节点："; ls ${LOOP}* 2>&1 || true
    die "等待分区设备失败：$d"
  fi
done

# ---------- 3. 格式化（按签名判断，幂等）----------
step "格式化分区"
if blkid -s TYPE -o value "$P_EFI" 2>/dev/null | grep -q vfat; then
  echo "$P_EFI 已是 vfat，跳过"
else
  mkfs.vfat -F 32 -n ESP "$P_EFI"
fi
if blkid -s TYPE -o value "$P_ROOT" 2>/dev/null | grep -q ext4; then
  echo "$P_ROOT 已是 ext4，跳过"
else
  mkfs.ext4 -q -L lfs "$P_ROOT"
fi

# ---------- 4. 挂载 ----------
step "挂载到 $LFS"
mkdir -p "$LFS" "$LFS/boot/efi"
mountpoint -q "$LFS"           || mount "$P_ROOT" "$LFS"
mountpoint -q "$LFS/boot/efi" || mount "$P_EFI" "$LFS/boot/efi"

# ---------- 5. 最小目录骨架（LFS 4.2）----------
step "创建目录骨架"
mkdir -pv "$LFS"/{etc,var} "$LFS"/usr/{bin,lib,sbin}
for i in bin lib sbin; do
  [ -L "$LFS/$i" ] || ln -sv "usr/$i" "$LFS/$i"
done
if [ "$(uname -m)" = x86_64 ]; then mkdir -pv "$LFS/lib64"; fi
mkdir -pv "$LFS/tools" "$LFS/sources"
chmod -v a+wt "$LFS/sources"

# ---------- 6. 同步源码到 $LFS/sources ----------
step "同步源码到 $LFS/sources（不覆盖已有）"
if [ -d "$ROOT/sources" ]; then
  cp -an "$ROOT/sources/." "$LFS/sources/"
  echo "已同步：$(find "$LFS/sources" -maxdepth 1 -type f | wc -l) 个文件"
else
  echo "警告：$ROOT/sources 不存在，跳过同步"
fi

# ---------- 7. lfs 用户（LFS 4.3）----------
step "创建构建用户 $LFS_USER"
if id "$LFS_USER" >/dev/null 2>&1; then
  echo "用户 $LFS_USER 已存在，跳过创建"
else
  useradd -m -s /bin/bash "$LFS_USER"
  echo "$LFS_USER:$LFS_PASS" | chpasswd
  echo "已创建 $LFS_USER，初始密码：$LFS_PASS（可用 passwd $LFS_USER 修改）"
fi

chown -R "$LFS_USER:" "$LFS"/{usr,var,etc,tools}
[ -d "$LFS/lib64" ] && chown -R "$LFS_USER:" "$LFS/lib64"
chown -R "$LFS_USER:" "$LFS/sources"

# ---------- 8. ~lfs/.bashrc（LFS 4.4）----------
step "写入 /home/$LFS_USER/.bashrc"
cat > "/home/$LFS_USER/.bashrc" <<'EOF'
set +h
umask 022
LFS=/mnt/lfs
LC_ALL=POSIX
LFS_TGT=$(uname -m)-lfs-linux-gnu
PATH=/usr/bin
if [ ! -L /bin ]; then PATH=/bin:$PATH; fi
PATH=$LFS/tools/bin:$PATH
CONFIG_SITE=$LFS/usr/share/config.site
export LFS LC_ALL LFS_TGT PATH CONFIG_SITE
EOF
chown "$LFS_USER:" "/home/$LFS_USER/.bashrc"

# ---------- 9. 汇总 ----------
step "阶段 0 完成"
echo "loop 设备 : $LOOP  (分区: ${LOOP}p1 BIOS / ${LOOP}p2 EFI -> $LFS/boot/efi / ${LOOP}p3 root -> $LFS)"
echo "$LFS 用量: $(df -h "$LFS" | awk 'NR==2{print $3" / "$2" ("$5")"}')"
ls -la "$LFS"
echo
echo "后续："
echo "  1) su - $LFS_USER   # 进入构建用户（环境变量已由 .bashrc 设置）"
echo "  2) 重启后若 $LFS 没挂载：重新 sudo bash scripts/02-create-disk.sh（幂等）"
echo "  3) 卸载：sudo bash scripts/99-teardown.sh"
