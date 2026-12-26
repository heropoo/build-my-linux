#!/usr/bin/env bash
# 阶段 0：安装缺失的宿主依赖（Arch Linux）。需要 root。
# 用法：sudo bash scripts/01-install-deps.sh
set -euo pipefail

[ "${EUID:-$(id -u)}" -eq 0 ] || { echo "请用 root 运行: sudo bash $0"; exit 1; }

if ! command -v pacman >/dev/null 2>&1; then
  echo "未找到 pacman，本脚本只适用于 Arch Linux；其它发行版请按 LFS 第 2.2 节自行安装。" >&2
  exit 1
fi

# --needed 会跳过已安装的包；一并列出，方便换一台新 Arch 机器时直接跑
PKGS=(
  # LFS 第 2.2 节宿主工具链要求
  base-devel bison flex gawk texinfo patch m4 bzip2 xz zstd wget curl git
  # 阶段 0 额外需要
  bc            # 内核 Kbuild 计算版本号
  mtools        # mcopy：往 FAT32 EFI 分区写文件 / 装 GRUB EFI
  dosfstools    # mkfs.vfat：格式化 EFI 分区
  # 造盘、引导与虚拟机
  parted e2fsprogs util-linux xorriso libisoburn grub qemu-base qemu-desktop edk2-ovmf
)

echo "==> pacman -S --needed ${PKGS[*]}"
pacman -S --needed --noconfirm "${PKGS[@]}"

echo
echo "==> 校验关键命令"
for c in bc mcopy mkfs.vfat grub-install grub-mkrescue xorriso qemu-system-x86_64 losetup parted; do
  printf "  %-22s %s\n" "$c" "$(command -v "$c" || echo '缺失!')"
done
echo
echo "==> UEFI 固件（QEMU 用）："
ls /usr/share/edk2/x64/OVMF_CODE.4m.fd /usr/share/edk2/x64/OVMF_VARS.4m.fd 2>/dev/null || echo "  未找到 OVMF，请确认 edk2-ovmf 已安装"
echo
echo "完成。下一步：sudo bash scripts/02-create-disk.sh"
