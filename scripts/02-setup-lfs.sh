#!/usr/bin/env bash
# 阶段 0（目录模式，不需要 loop 设备）：把宿主 ext4 上的普通目录 /mnt/lfs 作为 LFS 目标根，
# 建目录骨架 -> 同步源码 -> 建 lfs 用户 -> 写 ~lfs/.bashrc。
# 幂等，可重复执行。需要 root：
#   sudo bash scripts/02-setup-lfs.sh
#
# 之后可启动磁盘镜像由 scripts/50-make-image.sh 用 mkfs.ext4 -d 从该目录直接生成（同样不需要 loop）。
set -euo pipefail

[ "${EUID:-$(id -u)}" -eq 0 ] || { echo "请用 root 运行: sudo bash $0"; exit 1; }

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
LFS="${LFS:-/mnt/lfs}"
LFS_USER="${LFS_USER:-lfs}"
LFS_PASS="${LFS_PASS:-lfs}"

step() { printf '\n==> %s\n' "$*"; }
die()  { echo "ERROR: $*" >&2; exit 1; }

mkdir -p "$ROOT/logs"
LOG="${LOG:-$ROOT/logs/02-setup-lfs.log}"
exec > >(tee "$LOG") 2>&1
trap 'echo "[!!] 第 ${LINENO} 行失败（退出码 $?）：$BASH_COMMAND" >&2' ERR

# ---------- 1. 前置检查 ----------
step "检查目标目录 $LFS"
mkdir -p "$LFS"
if mountpoint -q "$LFS"; then
  echo "$LFS 是一个挂载点，将直接使用它"
else
  echo "$LFS 是普通目录（位于宿主机根文件系统）"
fi
echo "所在文件系统: $(findmnt -n -o FSTYPE,SOURCE -T "$LFS" 2>/dev/null || df -T "$LFS" | awk 'NR==2{print $2,$1}')"
free_mib="$(df -Pm "$LFS" | awk 'NR==2{print $4}')"
echo "可用空间: ${free_mib} MiB"
if [ "$free_mib" -lt 15000 ]; then
  echo "警告：可用空间不足 15 GiB，编译阶段可能爆盘（建议 >= 30 GiB）"
fi

# ---------- 2. 最小目录骨架（LFS 4.2）----------
step "创建目录骨架"
mkdir -pv "$LFS"/{etc,var} "$LFS"/usr/{bin,lib,sbin}
for i in bin lib sbin; do
  [ -L "$LFS/$i" ] || ln -sv "usr/$i" "$LFS/$i"
done
if [ "$(uname -m)" = x86_64 ]; then mkdir -pv "$LFS/lib64"; fi
mkdir -pv "$LFS/tools" "$LFS/boot/efi" "$LFS/sources"
chmod -v a+wt "$LFS/sources"

# ---------- 3. 同步源码到 $LFS/sources ----------
step "同步源码到 $LFS/sources（不覆盖已有）"
if [ -d "$ROOT/sources" ]; then
  cp -an "$ROOT/sources/." "$LFS/sources/"
  echo "已同步：$(find "$LFS/sources" -maxdepth 1 -type f | wc -l) 个文件"
else
  echo "警告：$ROOT/sources 不存在，跳过同步"
fi

# ---------- 4. lfs 用户（LFS 4.3）----------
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

# ---------- 5. ~lfs/.bashrc（LFS 4.4）----------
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

# ---------- 6. 汇总 ----------
step "阶段 0（目录模式）完成"
ls -la "$LFS"
echo
echo "$LFS 用量: $(df -h "$LFS" | awk 'NR==2{print $3" / "$2" ("$5")"}')"
echo "后续：su - $LFS_USER  进入构建用户；进入阶段 1（第 5 章）"
