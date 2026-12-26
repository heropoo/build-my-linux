#!/usr/bin/env bash
# 阶段 2：LFS 13.1 第 6 章「交叉编译临时工具」（6.2 ~ 6.18），全部命令对照书上原文
#   m4 -> ncurses -> bash -> coreutils -> diffutils -> file -> findutils -> gawk
#   -> grep -> gzip -> make -> patch -> sed -> tar -> xz -> binutils-pass2 -> gcc-pass2
#
# 用法（用 root 跑，脚本自动降权为 lfs 用户执行）：
#   sudo bash scripts/20-ch06.sh                  # 按顺序跑完所有步骤（已完成的自动跳过）
#   sudo bash scripts/20-ch06.sh gcc-pass2        # 只跑某一步
#   FORCE=1 sudo -E bash scripts/20-ch06.sh xz    # 忽略完成标记强制重跑
#
# 每一步日志：/mnt/lfs/logs/ch06-<step>.log，结束后自动拷回项目 logs/
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
LFS="${LFS:-/mnt/lfs}"
LFS_USER="${LFS_USER:-lfs}"

# ============================================================
# root 外层：把脚本放到 lfs 可读的位置、降权执行、回收日志
# ============================================================
if [ "${EUID:-$(id -u)}" -eq 0 ]; then
  ls "$LFS"/tools/bin/*-gcc >/dev/null 2>&1 || {
    echo "ERROR: 未发现阶段 1 的交叉 GCC，请先运行: sudo bash scripts/10-ch05.sh" >&2; exit 1; }
  id "$LFS_USER" >/dev/null 2>&1 || {
    echo "ERROR: 用户 $LFS_USER 不存在，请先运行: sudo bash scripts/02-setup-lfs.sh" >&2; exit 1; }

  mkdir -p "$LFS/scripts" "$LFS/logs"
  install -m 0755 "$0" "$LFS/scripts/$(basename "$0")"
  chown -R "$LFS_USER:" "$LFS/scripts" "$LFS/logs"

  rc=0
  runuser -u "$LFS_USER" -- env FORCE="${FORCE:-0}" JOBS="${JOBS:-$(nproc)}" \
      bash "$LFS/scripts/$(basename "$0")" "$@" || rc=$?

  mkdir -p "$ROOT/logs"
  cp -a "$LFS"/logs/ch06-*.log "$ROOT/logs/" 2>/dev/null || true
  exit "$rc"
fi

# ============================================================
# lfs 用户：真正的构建过程（环境同书上 4.4 节）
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
  "$@" 2>&1 | tee -a "$LOGD/ch06-$step.log"
}

need_tar() {  # need_tar <filename in $SRC>
  [ -f "$SRC/$1" ] || { echo "ERROR: 缺少 $SRC/$1（在项目目录重跑 scripts/00-download-sources.sh）" >&2; exit 1; }
}

clean_dir() { [ -d "$1" ] && rm -rf "$1" || true; }

is_done() { [ -f "$STAMP/ch06-$1.done" ] && [ "$FORCE" != "1" ]; }

mark_done() { touch "$STAMP/ch06-$1.done"; }

unpack() {  # unpack <tarball>
  need_tar "$1"
  tar -xf "$SRC/$1" -C "$SRC"
}

# ------------------------------------------------------------
# 6.2 M4
# ------------------------------------------------------------
step_m4() {
  local name=m4 pkg=m4-1.4.21
  echo; echo "========== 6.2 M4 ($pkg) =========="
  mkdir -pv "$LFS/usr/share"
  cat > "$LFS/usr/share/config.site" <<'EOF'
ac_cv_func_posix_spawn_file_actions_addchdir=yes
ac_cv_func_posix_spawn_file_actions_addfchdir=yes
EOF
  clean_dir "$SRC/$pkg"; unpack "$pkg.tar.xz"
  (
    cd "$SRC/$pkg"
    run_logged "$name" ./configure --prefix=/usr \
        --host="$LFS_TGT" \
        --build="$(build-aux/config.guess)"
    run_logged "$name" make -j"$JOBS"
    run_logged "$name" make DESTDIR="$LFS" install
  )
  clean_dir "$SRC/$pkg"
  mark_done "$name"
}

# ------------------------------------------------------------
# 6.3 Ncurses（含先给宿主编一个 tic 放进 $LFS/tools/bin）
# ------------------------------------------------------------
step_ncurses() {
  local name=ncurses pkg=ncurses-6.6
  echo; echo "========== 6.3 Ncurses ($pkg) =========="
  clean_dir "$SRC/$pkg"; unpack "$pkg.tar.gz"
  (
    cd "$SRC/$pkg"
    mkdir -v build && pushd build
      run_logged "$name" ../configure --prefix="$LFS/tools" AWK=gawk
      run_logged "$name" make -C include
      run_logged "$name" make -C progs tic
      run_logged "$name" install progs/tic "$LFS/tools/bin"
    popd

    run_logged "$name" ./configure --prefix=/usr                \
        --host="$LFS_TGT"              \
        --build="$(./config.guess)"    \
        --mandir=/usr/share/man        \
        --with-manpage-format=normal   \
        --with-shared                  \
        --without-normal               \
        --with-cxx-shared              \
        --without-debug                \
        --without-ada                  \
        --disable-stripping            \
        AWK=gawk
    run_logged "$name" make -j"$JOBS"
    run_logged "$name" make DESTDIR="$LFS" install
    ln -sfv libncursesw.so "$LFS/usr/lib/libncurses.so"
    sed -e 's/^#if.*XOPEN.*$/#if 1/' -i "$LFS/usr/include/curses.h"
  )
  clean_dir "$SRC/$pkg"
  mark_done "$name"
}

# ------------------------------------------------------------
# 6.4 Bash
# ------------------------------------------------------------
step_bash() {
  local name=bash pkg=bash-5.3
  echo; echo "========== 6.4 Bash ($pkg) =========="
  clean_dir "$SRC/$pkg"; unpack "$pkg.tar.gz"
  (
    cd "$SRC/$pkg"
    run_logged "$name" ./configure --prefix=/usr                      \
        --build="$(sh support/config.guess)" \
        --host="$LFS_TGT"                    \
        --without-bash-malloc              \
        --docdir=/usr/share/doc/bash-5.3
    run_logged "$name" make -j"$JOBS"
    run_logged "$name" make DESTDIR="$LFS" install
    ln -sfv bash "$LFS/bin/sh"
  )
  clean_dir "$SRC/$pkg"
  mark_done "$name"
}

# ------------------------------------------------------------
# 6.5 Coreutils
# ------------------------------------------------------------
step_coreutils() {
  local name=coreutils pkg=coreutils-9.11
  echo; echo "========== 6.5 Coreutils ($pkg) =========="
  clean_dir "$SRC/$pkg"; unpack "$pkg.tar.xz"
  (
    cd "$SRC/$pkg"
    run_logged "$name" ./configure --prefix=/usr                     \
        --host="$LFS_TGT"                   \
        --build="$(build-aux/config.guess)" \
        --enable-install-program=hostname
    run_logged "$name" make -j"$JOBS"
    run_logged "$name" make DESTDIR="$LFS" install
    mv -v "$LFS/usr/bin/chroot" "$LFS/usr/sbin"
    mkdir -pv "$LFS/usr/share/man/man8"
    mv -v "$LFS/usr/share/man/man1/chroot.1" "$LFS/usr/share/man/man8/chroot.8"
    sed -i 's/"1"/"8"/' "$LFS/usr/share/man/man8/chroot.8"
  )
  clean_dir "$SRC/$pkg"
  mark_done "$name"
}

# ------------------------------------------------------------
# 6.6 Diffutils
# ------------------------------------------------------------
step_diffutils() {
  local name=diffutils pkg=diffutils-3.12
  echo; echo "========== 6.6 Diffutils ($pkg) =========="
  clean_dir "$SRC/$pkg"; unpack "$pkg.tar.xz"
  (
    cd "$SRC/$pkg"
    run_logged "$name" ./configure --prefix=/usr   \
        --host="$LFS_TGT" \
        gl_cv_func_strcasecmp_works=yes \
        --build="$(./build-aux/config.guess)"
    run_logged "$name" make -j"$JOBS"
    run_logged "$name" make DESTDIR="$LFS" install
  )
  clean_dir "$SRC/$pkg"
  mark_done "$name"
}

# ------------------------------------------------------------
# 6.7 File（先为宿主编一份 file 供交叉编译时生成 magic 签名）
# ------------------------------------------------------------
step_file() {
  local name=file pkg=file-5.48
  echo; echo "========== 6.7 File ($pkg) =========="
  clean_dir "$SRC/$pkg"; unpack "$pkg.tar.gz"
  (
    cd "$SRC/$pkg"
    mkdir -v build && pushd build
      run_logged "$name" ../configure --disable-bzlib      \
          --disable-libseccomp \
          --disable-xzlib      \
          --disable-zlib
      run_logged "$name" make -j"$JOBS"
    popd
    run_logged "$name" ./configure --prefix=/usr --host="$LFS_TGT" --build="$(./config.guess)"
    run_logged "$name" make -j"$JOBS" FILE_COMPILE="$(pwd)/build/src/file"
    run_logged "$name" make DESTDIR="$LFS" install
    rm -v "$LFS/usr/lib/libmagic.la"
  )
  clean_dir "$SRC/$pkg"
  mark_done "$name"
}

# ------------------------------------------------------------
# 6.8 Findutils
# ------------------------------------------------------------
step_findutils() {
  local name=findutils pkg=findutils-4.11.0
  echo; echo "========== 6.8 Findutils ($pkg) =========="
  clean_dir "$SRC/$pkg"; unpack "$pkg.tar.xz"
  (
    cd "$SRC/$pkg"
    run_logged "$name" ./configure --prefix=/usr                   \
        --localstatedir=/var/lib/locate \
        --host="$LFS_TGT"                 \
        --build="$(build-aux/config.guess)"
    run_logged "$name" make -j"$JOBS"
    run_logged "$name" make DESTDIR="$LFS" install
  )
  clean_dir "$SRC/$pkg"
  mark_done "$name"
}

# ------------------------------------------------------------
# 6.9 Gawk
# ------------------------------------------------------------
step_gawk() {
  local name=gawk pkg=gawk-5.4.1
  echo; echo "========== 6.9 Gawk ($pkg) =========="
  clean_dir "$SRC/$pkg"; unpack "$pkg.tar.xz"
  (
    cd "$SRC/$pkg"
    sed -i 's/extras//' Makefile.in
    run_logged "$name" ./configure --prefix=/usr   \
        --host="$LFS_TGT" \
        --build="$(build-aux/config.guess)"
    run_logged "$name" make -j"$JOBS"
    run_logged "$name" make DESTDIR="$LFS" install
  )
  clean_dir "$SRC/$pkg"
  mark_done "$name"
}

# ------------------------------------------------------------
# 6.10 Grep
# ------------------------------------------------------------
step_grep() {
  local name=grep pkg=grep-3.12
  echo; echo "========== 6.10 Grep ($pkg) =========="
  clean_dir "$SRC/$pkg"; unpack "$pkg.tar.xz"
  (
    cd "$SRC/$pkg"
    run_logged "$name" ./configure --prefix=/usr   \
        --host="$LFS_TGT" \
        --build="$(./build-aux/config.guess)"
    run_logged "$name" make -j"$JOBS"
    run_logged "$name" make DESTDIR="$LFS" install
  )
  clean_dir "$SRC/$pkg"
  mark_done "$name"
}

# ------------------------------------------------------------
# 6.11 Gzip
# ------------------------------------------------------------
step_gzip() {
  local name=gzip pkg=gzip-1.14
  echo; echo "========== 6.11 Gzip ($pkg) =========="
  clean_dir "$SRC/$pkg"; unpack "$pkg.tar.xz"
  (
    cd "$SRC/$pkg"
    run_logged "$name" ./configure --prefix=/usr --host="$LFS_TGT"
    run_logged "$name" make -j"$JOBS"
    run_logged "$name" make DESTDIR="$LFS" install
  )
  clean_dir "$SRC/$pkg"
  mark_done "$name"
}

# ------------------------------------------------------------
# 6.12 Make
# ------------------------------------------------------------
step_make() {
  local name=make pkg=make-4.4.1
  echo; echo "========== 6.12 Make ($pkg) =========="
  clean_dir "$SRC/$pkg"; unpack "$pkg.tar.gz"
  (
    cd "$SRC/$pkg"
    run_logged "$name" ./configure --prefix=/usr   \
        --host="$LFS_TGT" \
        --build="$(build-aux/config.guess)"
    run_logged "$name" make -j"$JOBS"
    run_logged "$name" make DESTDIR="$LFS" install
  )
  clean_dir "$SRC/$pkg"
  mark_done "$name"
}

# ------------------------------------------------------------
# 6.13 Patch
# ------------------------------------------------------------
step_patch() {
  local name=patch pkg=patch-2.8
  echo; echo "========== 6.13 Patch ($pkg) =========="
  clean_dir "$SRC/$pkg"; unpack "$pkg.tar.xz"
  (
    cd "$SRC/$pkg"
    run_logged "$name" ./configure --prefix=/usr   \
        --host="$LFS_TGT" \
        --build="$(build-aux/config.guess)"
    run_logged "$name" make -j"$JOBS"
    run_logged "$name" make DESTDIR="$LFS" install
  )
  clean_dir "$SRC/$pkg"
  mark_done "$name"
}

# ------------------------------------------------------------
# 6.14 Sed
# ------------------------------------------------------------
step_sed() {
  local name=sed pkg=sed-4.10
  echo; echo "========== 6.14 Sed ($pkg) =========="
  clean_dir "$SRC/$pkg"; unpack "$pkg.tar.xz"
  (
    cd "$SRC/$pkg"
    run_logged "$name" ./configure --prefix=/usr   \
        --host="$LFS_TGT" \
        --build="$(./build-aux/config.guess)"
    run_logged "$name" make -j"$JOBS"
    run_logged "$name" make DESTDIR="$LFS" install
  )
  clean_dir "$SRC/$pkg"
  mark_done "$name"
}

# ------------------------------------------------------------
# 6.15 Tar
# ------------------------------------------------------------
step_tar() {
  local name=tar pkg=tar-1.35
  echo; echo "========== 6.15 Tar ($pkg) =========="
  clean_dir "$SRC/$pkg"; unpack "$pkg.tar.xz"
  (
    cd "$SRC/$pkg"
    run_logged "$name" ./configure --prefix=/usr   \
        --host="$LFS_TGT" \
        --build="$(build-aux/config.guess)"
    run_logged "$name" make -j"$JOBS"
    run_logged "$name" make DESTDIR="$LFS" install
  )
  clean_dir "$SRC/$pkg"
  mark_done "$name"
}

# ------------------------------------------------------------
# 6.16 Xz
# ------------------------------------------------------------
step_xz() {
  local name=xz pkg=xz-5.8.3
  echo; echo "========== 6.16 Xz ($pkg) =========="
  clean_dir "$SRC/$pkg"; unpack "$pkg.tar.xz"
  (
    cd "$SRC/$pkg"
    run_logged "$name" ./configure --prefix=/usr                     \
        --host="$LFS_TGT"                   \
        --build="$(build-aux/config.guess)" \
        --disable-static                  \
        --docdir=/usr/share/doc/xz-5.8.3
    run_logged "$name" make -j"$JOBS"
    run_logged "$name" make DESTDIR="$LFS" install
    rm -v "$LFS/usr/lib/liblzma.la"
  )
  clean_dir "$SRC/$pkg"
  mark_done "$name"
}

# ------------------------------------------------------------
# 6.17 Binutils pass2
# ------------------------------------------------------------
step_binutils_pass2() {
  local name=binutils-pass2 pkg=binutils-2.47
  echo; echo "========== 6.17 Binutils pass2 ($pkg) =========="
  clean_dir "$SRC/$pkg"; unpack "$pkg.tar.xz"
  (
    cd "$SRC/$pkg"
    sed '6031s/$add_dir//' -i ltmain.sh
    mkdir -v build && cd build
    run_logged "$name" ../configure                   \
        --prefix=/usr              \
        --build="$(../config.guess)" \
        --host="$LFS_TGT"            \
        --disable-nls              \
        --enable-shared            \
        --enable-gprofng=no        \
        --disable-werror           \
        --enable-64-bit-bfd        \
        --enable-new-dtags         \
        --enable-default-hash-style=gnu
    run_logged "$name" make -j"$JOBS"
    run_logged "$name" make DESTDIR="$LFS" install
    rm -v "$LFS"/usr/lib/lib{bfd,ctf,ctf-nobfd,opcodes,sframe}.{a,la}
  )
  clean_dir "$SRC/$pkg"
  mark_done "$name"
}

# ------------------------------------------------------------
# 6.18 GCC pass2
# ------------------------------------------------------------
step_gcc_pass2() {
  local name=gcc-pass2 pkg=gcc-16.2.0
  echo; echo "========== 6.18 GCC pass2 ($pkg) =========="
  for t in mpfr-4.2.2.tar.xz gmp-6.3.0.tar.xz mpc-1.4.1.tar.xz; do need_tar "$t"; done
  clean_dir "$SRC/$pkg"; unpack "$pkg.tar.xz"
  (
    cd "$SRC/$pkg"
    tar -xf "$SRC/mpfr-4.2.2.tar.xz" && mv -v mpfr-4.2.2 mpfr
    tar -xf "$SRC/gmp-6.3.0.tar.xz"  && mv -v gmp-6.3.0 gmp
    tar -xf "$SRC/mpc-1.4.1.tar.xz"  && mv -v mpc-1.4.1 mpc

    case "$(uname -m)" in
      x86_64)
        sed -e '/m64=/s/lib64/lib/' \
            -i.orig gcc/config/i386/t-linux64
      ;;
    esac

    mkdir -v build && cd build
    run_logged "$name" ../configure                   \
        --build="$(../config.guess)" \
        --host="$LFS_TGT"            \
        --target="$LFS_TGT"          \
        --prefix=/usr              \
        --with-build-sysroot="$LFS"  \
        --enable-default-pie       \
        --enable-default-ssp       \
        --disable-fixincludes      \
        --disable-nls              \
        --disable-multilib         \
        --disable-libatomic        \
        --disable-libgomp          \
        --disable-libquadmath      \
        --disable-libsanitizer     \
        --disable-libssp           \
        --disable-libvtv           \
        --enable-languages=c,c++   \
        CXX_FOR_TARGET="$LFS_TGT-gcc -nostdinc++" \
        LDFLAGS_FOR_TARGET="-L$PWD/$LFS_TGT/libgcc" \
        target_configargs=gcc_cv_target_thread_file=posix
    run_logged "$name" make -j"$JOBS"
    run_logged "$name" make DESTDIR="$LFS" install
    ln -sfv gcc "$LFS/usr/bin/cc"
  )
  clean_dir "$SRC/$pkg"
  mark_done "$name"
}

# ============================================================
# 入口
# ============================================================
ALL_STEPS=(m4 ncurses bash coreutils diffutils file findutils gawk grep gzip \
           make patch sed tar xz binutils-pass2 gcc-pass2)
if [ "$#" -eq 0 ]; then
  steps=("${ALL_STEPS[@]}")
else
  steps=("$@")
fi
for s in "${steps[@]}"; do
  case "$s" in
    m4|ncurses|bash|coreutils|diffutils|file|findutils|gawk|grep|gzip|make|patch|sed|tar|xz|binutils-pass2|gcc-pass2) ;;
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
if [ -x "$LFS/usr/bin/gcc" ] && [ -x "$LFS/usr/bin/bash" ]; then
  echo
  echo "== 阶段 2 产物 =="
  ls -l "$LFS/usr/bin/cc" "$LFS/usr/bin/sh" "$LFS/usr/lib/libncurses.so" 2>&1 | sed 's/^/  /'
  "$LFS/tools/bin/$LFS_TGT-gcc" --version | head -n1 | sed 's/^/  /'
  ls "$LFS/usr/bin" | grep -E '^(gcc|cc|ld|bash|sh|make|sed|tar|xz|grep|gawk|m4|patch|file|find)$' | tr '\n' ' ' | sed 's/^/  /'; echo
  echo
  echo "下一步：阶段 3（第 7 章，准备 chroot 并构建剩余临时工具）"
fi
