#!/usr/bin/env bash
# 阶段 1：LFS 13.1 第 5 章「构建临时工具链」（5.2 ~ 5.6），全部命令对照书上原文
#   Binutils pass1 -> GCC pass1 -> Linux API headers -> Glibc -> libstdc++
#
# 用法（用 root 跑，脚本自动降权为 lfs 用户执行）：
#   sudo bash scripts/10-ch05.sh                  # 按顺序跑完所有步骤（已完成的自动跳过）
#   sudo bash scripts/10-ch05.sh glibc            # 只跑某一步
#   sudo bash scripts/10-ch05.sh gcc-pass1 glibc
#   FORCE=1 sudo -E bash scripts/10-ch05.sh glibc # 忽略完成标记强制重跑某步
#
# 每一步日志：/mnt/lfs/logs/ch05-<step>.log，结束后自动拷回项目 logs/
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
LFS="${LFS:-/mnt/lfs}"
LFS_USER="${LFS_USER:-lfs}"

# ============================================================
# root 外层：把脚本放到 lfs 可读的位置、降权执行、回收日志
# ============================================================
if [ "${EUID:-$(id -u)}" -eq 0 ]; then
  [ -d "$LFS/sources" ] && [ -d "$LFS/usr" ] || {
    echo "ERROR: $LFS 尚未初始化，请先运行: sudo bash scripts/02-setup-lfs.sh" >&2; exit 1; }
  id "$LFS_USER" >/dev/null 2>&1 || {
    echo "ERROR: 用户 $LFS_USER 不存在，请先运行: sudo bash scripts/02-setup-lfs.sh" >&2; exit 1; }

  mkdir -p "$LFS/scripts" "$LFS/logs"
  install -m 0755 "$0" "$LFS/scripts/$(basename "$0")"
  chown -R "$LFS_USER:" "$LFS/scripts" "$LFS/logs"

  rc=0
  runuser -u "$LFS_USER" -- env FORCE="${FORCE:-0}" JOBS="${JOBS:-$(nproc)}" \
      bash "$LFS/scripts/$(basename "$0")" "$@" || rc=$?

  mkdir -p "$ROOT/logs"
  cp -a "$LFS"/logs/ch05-*.log "$ROOT/logs/" 2>/dev/null || true
  exit "$rc"
fi

# ============================================================
# lfs 用户：真正的构建过程
# ============================================================
[ "$(id -u)" -ne 0 ] || { echo "内部错误：应在 lfs 用户下运行" >&2; exit 1; }

export LFS=/mnt/lfs
export LFS_TGT="$(uname -m)-lfs-linux-gnu"
export LC_ALL=POSIX
export CONFIG_SITE="$LFS/usr/share/config.site"
export PATH="$LFS/tools/bin:/usr/bin:/bin"
set +h
umask 022

FORCE="${FORCE:-0}"
JOBS="${JOBS:-$(nproc)}"

SRC="$LFS/sources"
LOGD="$LFS/logs"
STAMP="$LOGD/.stamps"
mkdir -p "$LOGD" "$STAMP"

run_logged() {  # run_logged <step> <cmd...>
  local step="$1"; shift
  echo "[$(date +%H:%M:%S)] > $*"
  "$@" 2>&1 | tee -a "$LOGD/ch05-$step.log"
}

need_tar() {  # need_tar <filename in $SRC>
  [ -f "$SRC/$1" ] || { echo "ERROR: 缺少 $SRC/$1（在项目目录重跑 scripts/00-download-sources.sh）" >&2; exit 1; }
}

clean_dir() { [ -d "$1" ] && rm -rf "$1" || true; }

is_done() { [ -f "$STAMP/ch05-$1.done" ] && [ "$FORCE" != "1" ]; }

mark_done() { touch "$STAMP/ch05-$1.done"; }

# ------------------------------------------------------------
# 5.2 Binutils pass1（约 0.3 SBU）
# ------------------------------------------------------------
step_binutils_pass1() {
  local name=binutils-pass1 pkg=binutils-2.47
  echo; echo "========== 5.2 Binutils pass1 ($pkg) =========="
  need_tar "$pkg.tar.xz"
  clean_dir "$SRC/$pkg"
  tar -xf "$SRC/$pkg.tar.xz" -C "$SRC"
  (
    cd "$SRC/$pkg"
    mkdir -v build && cd build
    run_logged "$name" ../configure --prefix="$LFS/tools" \
        --with-sysroot="$LFS" \
        --target="$LFS_TGT"   \
        --disable-nls         \
        --enable-gprofng=no   \
        --disable-werror      \
        --enable-new-dtags    \
        --enable-default-hash-style=gnu
    run_logged "$name" make -j"$JOBS"
    run_logged "$name" make install
  )
  clean_dir "$SRC/$pkg"
  mark_done "$name"
}

# ------------------------------------------------------------
# 5.3 GCC pass1（约 3.6 SBU）
# ------------------------------------------------------------
step_gcc_pass1() {
  local name=gcc-pass1 pkg=gcc-16.2.0
  echo; echo "========== 5.3 GCC pass1 ($pkg) =========="
  for t in "$pkg.tar.xz" mpfr-4.2.2.tar.xz gmp-6.3.0.tar.xz mpc-1.4.1.tar.xz; do need_tar "$t"; done
  clean_dir "$SRC/$pkg"
  tar -xf "$SRC/$pkg.tar.xz" -C "$SRC"
  (
    cd "$SRC/$pkg"
    tar -xf "$SRC/mpfr-4.2.2.tar.xz" && mv -v mpfr-4.2.2 mpfr
    tar -xf "$SRC/gmp-6.3.0.tar.xz"  && mv -v gmp-6.3.0 gmp
    tar -xf "$SRC/mpc-1.4.1.tar.xz"  && mv -v mpc-1.4.1 mpc

    case "$(uname -m)" in
      x86_64)
        sed -e '/m64=/s/lib64/lib/' -i.orig gcc/config/i386/t-linux64
        ;;
    esac

    mkdir -v build && cd build
    run_logged "$name" ../configure \
        --target="$LFS_TGT"         \
        --prefix="$LFS/tools"       \
        --with-glibc-version=2.44   \
        --with-sysroot="$LFS"       \
        --with-newlib               \
        --without-headers           \
        --enable-default-pie        \
        --enable-default-ssp        \
        --disable-fixincludes       \
        --disable-nls               \
        --disable-shared            \
        --disable-multilib          \
        --disable-threads           \
        --disable-libatomic         \
        --disable-libgomp           \
        --disable-libquadmath       \
        --disable-libssp            \
        --disable-libvtv            \
        --disable-libstdcxx         \
        --enable-languages=c,c++
    run_logged "$name" make -j"$JOBS"
    run_logged "$name" make install
  )
  # 把 GCC 自带的 limits.h 三个片段拼成目标 include 目录下的 limits.h
  local incdir
  incdir="$("$LFS_TGT-gcc" -print-file-name=include)"
  cat "$SRC/$pkg/gcc/"{limitx,glimits,limity}.h > "$incdir/limits.h"
  echo "已写入 $incdir/limits.h"

  clean_dir "$SRC/$pkg"
  mark_done "$name"
}

# ------------------------------------------------------------
# 5.4 Linux API headers（约 0.1 SBU）
# ------------------------------------------------------------
step_linux_headers() {
  local name=linux-headers pkg=linux-7.1.8
  echo; echo "========== 5.4 Linux API headers ($pkg) =========="
  need_tar "$pkg.tar.xz"
  clean_dir "$SRC/$pkg"
  tar -xf "$SRC/$pkg.tar.xz" -C "$SRC"
  (
    cd "$SRC/$pkg"
    run_logged "$name" make mrproper
    run_logged "$name" make headers
    find usr/include -type f ! -name '*.h' -delete
    run_logged "$name" cp -rv usr/include "$LFS/usr"
  )
  clean_dir "$SRC/$pkg"
  mark_done "$name"
}

# ------------------------------------------------------------
# 5.5 Glibc（约 1.3 SBU）+ 5.5.3 工具链自检
# ------------------------------------------------------------
step_glibc() {
  local name=glibc pkg=glibc-2.44
  echo; echo "========== 5.5 Glibc ($pkg) =========="
  need_tar "$pkg.tar.xz"
  need_tar glibc-fhs-1.patch
  need_tar glibc-2.44-upstream_fixes-1.patch
  clean_dir "$SRC/$pkg"
  tar -xf "$SRC/$pkg.tar.xz" -C "$SRC"
  (
    cd "$SRC/$pkg"
    case "$(uname -m)" in
      x86_64)
        ln -sfv ../lib/ld-linux-x86-64.so.2 "$LFS/lib64"
        ln -sfv ../lib/ld-linux-x86-64.so.2 "$LFS/lib64/ld-lsb-x86-64.so.3"
        ;;
    esac
    run_logged "$name" patch -Np1 -i "$SRC/glibc-fhs-1.patch"
    run_logged "$name" patch -Np1 -i "$SRC/glibc-2.44-upstream_fixes-1.patch"

    mkdir -v build && cd build
    echo "rootsbindir=/usr/sbin" > configparms
    run_logged "$name" ../configure \
        --prefix=/usr                      \
        --host="$LFS_TGT"                  \
        --build="$(../scripts/config.guess)" \
        --disable-nscd                     \
        libc_cv_slibdir=/usr/lib           \
        --enable-kernel=5.10
    run_logged "$name" make -j"$JOBS"
    run_logged "$name" make DESTDIR="$LFS" install
    sed '/RTLDLIST=/s@/usr@@g' -i "$LFS/usr/bin/ldd"

    echo "[$(date +%H:%M:%S)] > 5.5.3 工具链自检"
    echo 'int main(){}' | "$LFS_TGT-gcc" -x c - -v -Wl,--verbose &> dummy.log
    local ok=1
    "$LFS_TGT-readelf" -l a.out | grep -q ': /lib64/ld-linux-x86-64.so.2' \
      || { echo "FAIL: 动态链接器路径不是 /lib64/ld-linux-x86-64.so.2"; "$LFS_TGT-readelf" -l a.out | grep ': /lib' || true; ok=0; }
    local crt
    crt="$(grep -E -o "$LFS/lib.*/S?crt[1in].*succeeded" dummy.log | wc -l)"
    [ "$crt" -eq 3 ] || { echo "FAIL: crt 启动文件命中 $crt 个（应为 3）"; ok=0; }
    grep -q "^ $LFS/usr/include" dummy.log \
      || { echo "FAIL: 头文件搜索路径未包含 $LFS/usr/include"; ok=0; }
    local bad
    bad="$(grep 'SEARCH.*/usr/lib' dummy.log | grep -v '=' | wc -l || true)"
    [ "$bad" -eq 0 ] || { echo "FAIL: 链接搜索路径混入非 '=' 开头的宿主路径"; ok=0; }
    grep -q "attempt to open $LFS/usr/lib/libc.so.6 succeeded" dummy.log \
      || { echo "FAIL: 未链接到 $LFS/usr/lib/libc.so.6"; ok=0; }
    grep -q "found ld-linux-x86-64.so.2 at $LFS/usr/lib/ld-linux-x86-64.so.2" dummy.log \
      || { echo "FAIL: 未在 $LFS/usr/lib 找到 ld-linux-x86-64.so.2"; ok=0; }
    rm -v a.out dummy.log
    [ "$ok" -eq 1 ] || { echo "ERROR: 工具链自检未通过，修复后单跑: sudo bash scripts/10-ch05.sh glibc" >&2; exit 1; }
    echo "OK: 5.5.3 工具链自检全部通过"
  )
  clean_dir "$SRC/$pkg"
  mark_done "$name"
}

# ------------------------------------------------------------
# 5.6 libstdc++（约 0.4 SBU）：重新解压一份干净的 GCC 源码
# ------------------------------------------------------------
step_libstdcxx() {
  local name=libstdcxx pkg=gcc-16.2.0
  echo; echo "========== 5.6 libstdc++（来自 $pkg）=========="
  need_tar "$pkg.tar.xz"
  clean_dir "$SRC/$pkg"
  tar -xf "$SRC/$pkg.tar.xz" -C "$SRC"
  (
    cd "$SRC/$pkg"
    mkdir -v build && cd build
    run_logged "$name" ../libstdc++-v3/configure \
        --host="$LFS_TGT"            \
        --build="$(../config.guess)" \
        --prefix=/usr                \
        CXX="$LFS_TGT-gcc"           \
        --disable-multilib           \
        --disable-nls                \
        --disable-libstdcxx-pch      \
        --with-gxx-include-dir="/tools/$LFS_TGT/include/c++/16.2.0"
    run_logged "$name" make -j"$JOBS"
    run_logged "$name" make DESTDIR="$LFS" install
    rm -v "$LFS"/usr/lib/lib{stdc++{,exp,fs},supc++}.la
  )
  clean_dir "$SRC/$pkg"
  mark_done "$name"
}

# ============================================================
# 入口
# ============================================================
ALL_STEPS=(binutils-pass1 gcc-pass1 linux-headers glibc libstdcxx)
if [ "$#" -eq 0 ]; then
  steps=("${ALL_STEPS[@]}")
else
  steps=("$@")
fi
for s in "${steps[@]}"; do
  case "$s" in
    binutils-pass1|gcc-pass1|linux-headers|glibc|libstdcxx) ;;
    *) echo "ERROR: 未知步骤 '$s'，可选：${ALL_STEPS[*]}" >&2; exit 2 ;;
  esac
done

echo "LFS=$LFS  TGT=$LFS_TGT  JOBS=$JOBS  FORCE=$FORCE"

for s in "${steps[@]}"; do
  if is_done "$s"; then
    echo "-- 跳过 $s（已完成；要重跑用 FORCE=1）"
    continue
  fi
  t0=$SECONDS
  "step_${s//-/_}"
  echo "-- $s 完成，用时 $((SECONDS - t0)) 秒"
done

# ---------- 收尾自检 ----------
if [ -x "$LFS/tools/bin/$LFS_TGT-gcc" ]; then
  echo
  echo "== 阶段 1 产物 =="
  "$LFS/tools/bin/$LFS_TGT-gcc" --version | head -n1
  "$LFS/tools/bin/$LFS_TGT-ld" --version | head -n1
  ls -l "$LFS/lib64/ld-linux-x86-64.so.2" "$LFS/usr/lib/libc.so.6" 2>&1 | sed 's/^/  /'
  echo
  echo "下一步：阶段 2（第 6 章，chroot 内构建交叉工具链）"
fi
