#!/usr/bin/env bash
# 构建环境变量（来自 LFS 13.1 第 4.4 节），用 source 方式加载：
#   source scripts/00-env.sh
# 只在构建 shell 里设置，绝不写入宿主全局环境。

export LFS="${LFS:-/mnt/lfs}"
export LFS_TGT="$(uname -m)-lfs-linux-gnu"
export LC_ALL=POSIX
export CONFIG_SITE="$LFS/usr/share/config.site"

# 临时工具链阶段：$LFS/tools/bin 在最前，避免误用宿主工具链
export PATH="$LFS/tools/bin:/usr/bin:/bin"
if [ ! -L /bin ]; then
  export PATH="/bin:$PATH"
fi

set +h
umask 022

echo "LFS=$LFS"
echo "LFS_TGT=$LFS_TGT"
echo "PATH=$PATH"
