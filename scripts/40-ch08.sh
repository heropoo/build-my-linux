#!/usr/bin/env bash
# 阶段 4：LFS 13.1 第 8 章「安装基础系统软件」（80 个包 + stripping + cleanup）
# 由 LFS 13.1-systemd 书第 8 章逐页抽取命令自动生成，未改动任何包参数；
# 仅做了：跳过可选的测试套件块（make check / make test / ninja test 等）、
#         交互式/条件性块（passwd root、ABI=32、升级路径、LSB 可选、tzselect 等）。
# 用法：
#   sudo bash scripts/40-ch08.sh                 # 全流程（80 个包 + cleanup）
#   sudo bash scripts/40-ch08.sh glibc           # 只跑某步
#   FORCE=1 sudo -E bash scripts/40-ch08.sh zlib # 强制重跑
#   sudo bash scripts/40-ch08.sh stripping cleanup   # 可选：剥离调试符号后再清理
#   SNAPSHOT=1 sudo -E bash scripts/40-ch08.sh   # 结束后在宿主机打快照 snapshots/lfs-ch08.tar.xz
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
LFS="${LFS:-/mnt/lfs}"
SELF="$(basename "$0")"

# ============================================================
# 宿主机侧（root）：挂载虚拟文件系统 -> 进入 chroot -> 回收日志 -> 卸载
# ============================================================
if [ "${CHROOTED:-0}" != "1" ]; then
  [ "${EUID:-$(id -u)}" -eq 0 ] || { echo "ERROR: 请用 root 运行: sudo bash $0" >&2; exit 1; }
  [ -x "$LFS/usr/bin/gcc" ] && [ -x "$LFS/usr/bin/bash" ] || {
    echo "ERROR: 目标系统缺少 /usr/bin/gcc 或 bash（阶段 3 未完成？）" >&2; exit 1; }
  [ -e "$LFS/tools" ] && { echo "ERROR: $LFS/tools 仍存在，第 7 章 cleanup 尚未完成" >&2; exit 1; }
  [ -f "$ROOT/scripts/lib-chroot.sh" ] || { echo "ERROR: 缺少 scripts/lib-chroot.sh" >&2; exit 1; }
  . "$ROOT/scripts/lib-chroot.sh"

  PRE_MOUNTED=0
  if chroot_pre_mounted; then PRE_MOUNTED=1; fi

  mkdir -p "$LFS/scripts"
  install -m 0755 "$ROOT/scripts/$SELF" "$LFS/scripts/$SELF"

  chroot_mount

  rc=0
  echo "== 进入 chroot 执行第 8 章（80 个包） =="
  chroot_run "/scripts/$SELF" "$@" || rc=$?

  mkdir -p "$ROOT/logs"
  cp -a "$LFS"/logs/ch08-*.log "$ROOT/logs/" 2>/dev/null || true

  if [ "$rc" -ne 0 ]; then
    echo >&2
    echo "ERROR: chroot 内构建失败（退出码 $rc）。" >&2
    echo "  - 虚拟文件系统保持挂载；重跑本脚本会跳过已完成步骤（stamps: /mnt/lfs/logs/.stamps/ch08-*.done）" >&2
    echo "  - 失败步骤日志：ls -t /mnt/lfs/logs/ch08-*.log | head -3" >&2
    exit "$rc"
  fi

  if [ "$PRE_MOUNTED" -eq 0 ]; then
    echo "== 卸载虚拟文件系统 =="
    chroot_umount
    if [ "${SNAPSHOT:-0}" = "1" ] && [ -f "$LFS/logs/.stamps/ch08-cleanup.done" ]; then
      SNAP="$ROOT/snapshots/lfs-ch08-basic-system-13.1.tar.xz"
      echo "== 备份阶段 4 快照 -> $SNAP =="
      mkdir -p "$ROOT/snapshots"
      rm -f "$SNAP.part"
      tar -c -C "$LFS" . | xz -T0 -6 > "$SNAP.part"
      mv -f "$SNAP.part" "$SNAP"
      ls -lh "$SNAP"
    fi
  else
    echo "注意：进入脚本前 chroot 虚拟文件系统已挂载，结束时保留现状、不自动卸载。"
  fi

  echo
  echo "[OK] 阶段 4（第 8 章）完成。下一步：阶段 5（第 9 章系统配置、第 10 章内核、第 11 章引导）"
  exit 0
fi

# ============================================================
# chroot 内（root）
# ============================================================
export PATH=/usr/bin:/usr/sbin
export HOME=/root
umask 022
trap 'echo "ERROR: 第 $LINENO 行失败: $BASH_COMMAND" >&2' ERR

FORCE="${FORCE:-0}"
JOBS="${JOBS:-$(nproc)}"
SRC=/sources
LOGD=/logs
STAMP="$LOGD/.stamps"
mkdir -p "$LOGD" "$STAMP"

run_logged() {  # run_logged <step> <cmd...>
  local step="$1"; shift
  echo "[$(date +%H:%M:%S)] > $*"
  "$@" 2>&1 | tee -a "$LOGD/ch08-$step.log"
}

need_tar() {
  [ -f "$SRC/$1" ] || { echo "ERROR: 缺少 /sources/$1" >&2; exit 1; }
}

clean_dir() { [ -d "$1" ] && rm -rf "$1" || true; }

is_done() { [ -f "$STAMP/ch08-$1.done" ] && [ "$FORCE" != "1" ]; }

mark_done() { touch "$STAMP/ch08-$1.done"; }

# 执行一段由书上命令组成的脚本（在 $SRC/<dir> 下）
run_script() {  # run_script <step> <scriptfile>
  local step="$1" f="$2"
  run_logged "$step" bash -eo pipefail "$f"
}


# ------------------------------------------------------------
# 8.3. Man-pages-6.18  (man-pages)
# ------------------------------------------------------------
step_man_pages() {
  local name=man-pages pkg=man-pages-6.18
  echo; echo "========== 8.3. Man-pages-6.18 (man-pages) =========="
  clean_dir "$SRC/man-pages-6.18"; need_tar "man-pages-6.18.tar.xz"; tar -xf "$SRC/man-pages-6.18.tar.xz" -C "$SRC"
  (
    cd "$SRC/man-pages-6.18"
    cat > /tmp/ch08-build-man-pages.sh <<'__CH08_SCRIPT_MAN_PAGES_END__'
rm -v man3/crypt*

make -R GIT=false prefix=/usr install

__CH08_SCRIPT_MAN_PAGES_END__
    run_script "$name" /tmp/ch08-build-man-pages.sh
    rm -f /tmp/ch08-build-man-pages.sh
  )
  clean_dir "$SRC/man-pages-6.18"
  mark_done "$name"
}

# ------------------------------------------------------------
# 8.4. Iana-Etc-20260805  (iana-etc)
# ------------------------------------------------------------
step_iana_etc() {
  local name=iana-etc pkg=iana-etc-20260805
  echo; echo "========== 8.4. Iana-Etc-20260805 (iana-etc) =========="
  clean_dir "$SRC/iana-etc-20260805"; need_tar "iana-etc-20260805.tar.gz"; tar -xf "$SRC/iana-etc-20260805.tar.gz" -C "$SRC"
  (
    cd "$SRC/iana-etc-20260805"
    cat > /tmp/ch08-build-iana-etc.sh <<'__CH08_SCRIPT_IANA_ETC_END__'
cp -v services protocols /etc

__CH08_SCRIPT_IANA_ETC_END__
    run_script "$name" /tmp/ch08-build-iana-etc.sh
    rm -f /tmp/ch08-build-iana-etc.sh
  )
  clean_dir "$SRC/iana-etc-20260805"
  mark_done "$name"
}

# ------------------------------------------------------------
# 8.5. Glibc-2.44  (glibc)
# ------------------------------------------------------------
step_glibc() {
  local name=glibc pkg=glibc-2.44
  echo; echo "========== 8.5. Glibc-2.44 (glibc) =========="
  clean_dir "$SRC/glibc-2.44"; need_tar "glibc-2.44.tar.xz"; tar -xf "$SRC/glibc-2.44.tar.xz" -C "$SRC"
  (
    cd "$SRC/glibc-2.44"
    cat > /tmp/ch08-build-glibc.sh <<'__CH08_SCRIPT_GLIBC_END__'
patch -Np1 -i ../glibc-fhs-1.patch

patch -Np1 -i ../glibc-2.44-upstream_fixes-1.patch

mkdir -v build
cd       build

../configure --prefix=/usr                   \
             --disable-werror                \
             --disable-nscd                  \
             libc_cv_slibdir=/usr/lib        \
             --enable-stack-protector=strong \
             --enable-kernel=5.10

make

touch /etc/ld.so.conf

sed '/test-installation/s@$(PERL)@echo not running@' -i ../Makefile

make install

sed '/RTLDLIST=/s@/usr@@g' -i /usr/bin/ldd

localedef -i C -f UTF-8 C.UTF-8
localedef -i cs_CZ -f UTF-8 cs_CZ.UTF-8
localedef -i de_DE -f ISO-8859-1 de_DE
localedef -i de_DE@euro -f ISO-8859-15 de_DE@euro
localedef -i de_DE -f UTF-8 de_DE.UTF-8
localedef -i el_GR -f ISO-8859-7 el_GR
localedef -i en_GB -f ISO-8859-1 en_GB
localedef -i en_GB -f UTF-8 en_GB.UTF-8
localedef -i en_HK -f ISO-8859-1 en_HK
localedef -i en_PH -f ISO-8859-1 en_PH
localedef -i en_US -f ISO-8859-1 en_US
localedef -i en_US -f UTF-8 en_US.UTF-8
localedef -i es_ES -f ISO-8859-15 es_ES@euro
localedef -i es_MX -f ISO-8859-1 es_MX
localedef -i fa_IR -f UTF-8 fa_IR
localedef -i fr_FR -f ISO-8859-1 fr_FR
localedef -i fr_FR@euro -f ISO-8859-15 fr_FR@euro
localedef -i fr_FR -f UTF-8 fr_FR.UTF-8
localedef -i is_IS -f ISO-8859-1 is_IS
localedef -i is_IS -f UTF-8 is_IS.UTF-8
localedef -i it_IT -f ISO-8859-1 it_IT
localedef -i it_IT -f ISO-8859-15 it_IT@euro
localedef -i it_IT -f UTF-8 it_IT.UTF-8
localedef -i ja_JP -f EUC-JP ja_JP
localedef -i ja_JP -f UTF-8 ja_JP.UTF-8
localedef -i nl_NL@euro -f ISO-8859-15 nl_NL@euro
localedef -i ru_RU -f KOI8-R ru_RU.KOI8-R
localedef -i ru_RU -f UTF-8 ru_RU.UTF-8
localedef -i se_NO -f UTF-8 se_NO.UTF-8
localedef -i ta_IN -f UTF-8 ta_IN.UTF-8
localedef -i tr_TR -f UTF-8 tr_TR.UTF-8
localedef -i zh_CN -f GB18030 zh_CN.GB18030
localedef -i zh_HK -f BIG5-HKSCS zh_HK.BIG5-HKSCS
localedef -i zh_TW -f UTF-8 zh_TW.UTF-8

cat > /etc/nsswitch.conf << "EOF"
# Begin /etc/nsswitch.conf

passwd: files systemd
group: files systemd
shadow: files systemd

hosts: mymachines resolve [!UNAVAIL=return] files myhostname dns
networks: files

protocols: files
services: files
ethers: files
rpc: files

# End /etc/nsswitch.conf
EOF

tar -xf ../../tzdata2026c.tar.gz

ZONEINFO=/usr/share/zoneinfo
mkdir -pv $ZONEINFO/{posix,right}

for tz in etcetera southamerica northamerica europe africa antarctica  \
          asia australasia backward; do
    zic -L /dev/null   -d $ZONEINFO       ${tz}
    zic -L /dev/null   -d $ZONEINFO/posix ${tz}
    zic -L leapseconds -d $ZONEINFO/right ${tz}
done

cp -v zone.tab zone1970.tab iso3166.tab $ZONEINFO
zic -d $ZONEINFO -p America/New_York
unset ZONEINFO tz

cat > /etc/ld.so.conf << "EOF"
# Begin /etc/ld.so.conf
/usr/local/lib
/opt/lib

EOF

cat >> /etc/ld.so.conf << "EOF"
# Add an include directory
include /etc/ld.so.conf.d/*.conf

EOF
mkdir -pv /etc/ld.so.conf.d

__CH08_SCRIPT_GLIBC_END__
    run_script "$name" /tmp/ch08-build-glibc.sh
    rm -f /tmp/ch08-build-glibc.sh
  )
  clean_dir "$SRC/glibc-2.44"
  mark_done "$name"
}

# ------------------------------------------------------------
# 8.6. Zlib-1.3.2  (zlib)
# ------------------------------------------------------------
step_zlib() {
  local name=zlib pkg=zlib-1.3.2
  echo; echo "========== 8.6. Zlib-1.3.2 (zlib) =========="
  clean_dir "$SRC/zlib-1.3.2"; need_tar "zlib-1.3.2.tar.gz"; tar -xf "$SRC/zlib-1.3.2.tar.gz" -C "$SRC"
  (
    cd "$SRC/zlib-1.3.2"
    cat > /tmp/ch08-build-zlib.sh <<'__CH08_SCRIPT_ZLIB_END__'
./configure --prefix=/usr

make

make install

rm -fv /usr/lib/libz.a

__CH08_SCRIPT_ZLIB_END__
    run_script "$name" /tmp/ch08-build-zlib.sh
    rm -f /tmp/ch08-build-zlib.sh
  )
  clean_dir "$SRC/zlib-1.3.2"
  mark_done "$name"
}

# ------------------------------------------------------------
# 8.7. Bzip2-1.0.8  (bzip2)
# ------------------------------------------------------------
step_bzip2() {
  local name=bzip2 pkg=bzip2-1.0.8
  echo; echo "========== 8.7. Bzip2-1.0.8 (bzip2) =========="
  clean_dir "$SRC/bzip2-1.0.8"; need_tar "bzip2-1.0.8.tar.gz"; tar -xf "$SRC/bzip2-1.0.8.tar.gz" -C "$SRC"
  (
    cd "$SRC/bzip2-1.0.8"
    cat > /tmp/ch08-build-bzip2.sh <<'__CH08_SCRIPT_BZIP2_END__'
patch -Np1 -i ../bzip2-1.0.8-install_docs-1.patch

sed -i 's@\(ln -s -f \)$(PREFIX)/bin/@\1@' Makefile

sed -i "s@(PREFIX)/man@(PREFIX)/share/man@g" Makefile

make -f Makefile-libbz2_so
make clean

make

make PREFIX=/usr install

cp -av libbz2.so.* /usr/lib
ln -sfv libbz2.so.1.0.8 /usr/lib/libbz2.so

ln -sfv libbz2.so.1.0.8 /usr/lib/libbz2.so.1

cp -v bzip2-shared /usr/bin/bzip2
for i in /usr/bin/{bzcat,bunzip2}; do
  ln -sfv bzip2 $i
done

rm -fv /usr/lib/libbz2.a

__CH08_SCRIPT_BZIP2_END__
    run_script "$name" /tmp/ch08-build-bzip2.sh
    rm -f /tmp/ch08-build-bzip2.sh
  )
  clean_dir "$SRC/bzip2-1.0.8"
  mark_done "$name"
}

# ------------------------------------------------------------
# 8.8. Xz-5.8.3  (xz)
# ------------------------------------------------------------
step_xz() {
  local name=xz pkg=xz-5.8.3
  echo; echo "========== 8.8. Xz-5.8.3 (xz) =========="
  clean_dir "$SRC/xz-5.8.3"; need_tar "xz-5.8.3.tar.xz"; tar -xf "$SRC/xz-5.8.3.tar.xz" -C "$SRC"
  (
    cd "$SRC/xz-5.8.3"
    cat > /tmp/ch08-build-xz.sh <<'__CH08_SCRIPT_XZ_END__'
./configure --prefix=/usr    \
            --disable-static \
            --docdir=/usr/share/doc/xz-5.8.3

make

make install

__CH08_SCRIPT_XZ_END__
    run_script "$name" /tmp/ch08-build-xz.sh
    rm -f /tmp/ch08-build-xz.sh
  )
  clean_dir "$SRC/xz-5.8.3"
  mark_done "$name"
}

# ------------------------------------------------------------
# 8.9. Lz4-1.10.0  (lz4)
# ------------------------------------------------------------
step_lz4() {
  local name=lz4 pkg=lz4-1.10.0
  echo; echo "========== 8.9. Lz4-1.10.0 (lz4) =========="
  clean_dir "$SRC/lz4-1.10.0"; need_tar "lz4-1.10.0.tar.gz"; tar -xf "$SRC/lz4-1.10.0.tar.gz" -C "$SRC"
  (
    cd "$SRC/lz4-1.10.0"
    cat > /tmp/ch08-build-lz4.sh <<'__CH08_SCRIPT_LZ4_END__'
make BUILD_STATIC=no PREFIX=/usr

make BUILD_STATIC=no PREFIX=/usr install

__CH08_SCRIPT_LZ4_END__
    run_script "$name" /tmp/ch08-build-lz4.sh
    rm -f /tmp/ch08-build-lz4.sh
  )
  clean_dir "$SRC/lz4-1.10.0"
  mark_done "$name"
}

# ------------------------------------------------------------
# 8.10. Zstd-1.5.7  (zstd)
# ------------------------------------------------------------
step_zstd() {
  local name=zstd pkg=zstd-1.5.7
  echo; echo "========== 8.10. Zstd-1.5.7 (zstd) =========="
  clean_dir "$SRC/zstd-1.5.7"; need_tar "zstd-1.5.7.tar.gz"; tar -xf "$SRC/zstd-1.5.7.tar.gz" -C "$SRC"
  (
    cd "$SRC/zstd-1.5.7"
    cat > /tmp/ch08-build-zstd.sh <<'__CH08_SCRIPT_ZSTD_END__'
make prefix=/usr

make prefix=/usr install

rm -v /usr/lib/libzstd.a

__CH08_SCRIPT_ZSTD_END__
    run_script "$name" /tmp/ch08-build-zstd.sh
    rm -f /tmp/ch08-build-zstd.sh
  )
  clean_dir "$SRC/zstd-1.5.7"
  mark_done "$name"
}

# ------------------------------------------------------------
# 8.11. File-5.48  (file)
# ------------------------------------------------------------
step_file() {
  local name=file pkg=file-5.48
  echo; echo "========== 8.11. File-5.48 (file) =========="
  clean_dir "$SRC/file-5.48"; need_tar "file-5.48.tar.gz"; tar -xf "$SRC/file-5.48.tar.gz" -C "$SRC"
  (
    cd "$SRC/file-5.48"
    cat > /tmp/ch08-build-file.sh <<'__CH08_SCRIPT_FILE_END__'
./configure --prefix=/usr

make

make install

__CH08_SCRIPT_FILE_END__
    run_script "$name" /tmp/ch08-build-file.sh
    rm -f /tmp/ch08-build-file.sh
  )
  clean_dir "$SRC/file-5.48"
  mark_done "$name"
}

# ------------------------------------------------------------
# 8.12. Readline-8.3  (readline)
# ------------------------------------------------------------
step_readline() {
  local name=readline pkg=readline-8.3
  echo; echo "========== 8.12. Readline-8.3 (readline) =========="
  clean_dir "$SRC/readline-8.3"; need_tar "readline-8.3.tar.gz"; tar -xf "$SRC/readline-8.3.tar.gz" -C "$SRC"
  (
    cd "$SRC/readline-8.3"
    cat > /tmp/ch08-build-readline.sh <<'__CH08_SCRIPT_READLINE_END__'
sed -i '/MV.*old/d' Makefile.in
sed -i '/{OLDSUFF}/c:' support/shlib-install

sed -i 's/-Wl,-rpath,[^ ]*//' support/shobj-conf

sed -e '270a\
     else\
       chars_avail = 1;'      \
    -e '288i\   result = -1;' \
    -i.orig input.c

./configure --prefix=/usr    \
            --disable-static \
            --with-curses    \
            --docdir=/usr/share/doc/readline-8.3

make SHLIB_LIBS="-lncursesw"

make install

install -v -m644 doc/*.{ps,pdf,html,dvi} /usr/share/doc/readline-8.3

__CH08_SCRIPT_READLINE_END__
    run_script "$name" /tmp/ch08-build-readline.sh
    rm -f /tmp/ch08-build-readline.sh
  )
  clean_dir "$SRC/readline-8.3"
  mark_done "$name"
}

# ------------------------------------------------------------
# 8.13. Pcre2-10.47  (pcre2)
# ------------------------------------------------------------
step_pcre2() {
  local name=pcre2 pkg=pcre2-10.47
  echo; echo "========== 8.13. Pcre2-10.47 (pcre2) =========="
  clean_dir "$SRC/pcre2-10.47"; need_tar "pcre2-10.47.tar.bz2"; tar -xf "$SRC/pcre2-10.47.tar.bz2" -C "$SRC"
  (
    cd "$SRC/pcre2-10.47"
    cat > /tmp/ch08-build-pcre2.sh <<'__CH08_SCRIPT_PCRE2_END__'
./configure --prefix=/usr                       \
            --docdir=/usr/share/doc/pcre2-10.47 \
            --enable-unicode                    \
            --enable-jit                        \
            --enable-pcre2-16                   \
            --enable-pcre2-32                   \
            --enable-pcre2grep-libz             \
            --enable-pcre2grep-libbz2           \
            --enable-pcre2test-libreadline      \
            --disable-static

make

make install

__CH08_SCRIPT_PCRE2_END__
    run_script "$name" /tmp/ch08-build-pcre2.sh
    rm -f /tmp/ch08-build-pcre2.sh
  )
  clean_dir "$SRC/pcre2-10.47"
  mark_done "$name"
}

# ------------------------------------------------------------
# 8.14. M4-1.4.21  (m4)
# ------------------------------------------------------------
step_m4() {
  local name=m4 pkg=m4-1.4.21
  echo; echo "========== 8.14. M4-1.4.21 (m4) =========="
  clean_dir "$SRC/m4-1.4.21"; need_tar "m4-1.4.21.tar.xz"; tar -xf "$SRC/m4-1.4.21.tar.xz" -C "$SRC"
  (
    cd "$SRC/m4-1.4.21"
    cat > /tmp/ch08-build-m4.sh <<'__CH08_SCRIPT_M4_END__'
./configure --prefix=/usr

make

make install

__CH08_SCRIPT_M4_END__
    run_script "$name" /tmp/ch08-build-m4.sh
    rm -f /tmp/ch08-build-m4.sh
  )
  clean_dir "$SRC/m4-1.4.21"
  mark_done "$name"
}

# ------------------------------------------------------------
# 8.15. Bc-7.0.3  (bc)
# ------------------------------------------------------------
step_bc() {
  local name=bc pkg=bc-7.0.3
  echo; echo "========== 8.15. Bc-7.0.3 (bc) =========="
  clean_dir "$SRC/bc-7.0.3"; need_tar "bc-7.0.3.tar.xz"; tar -xf "$SRC/bc-7.0.3.tar.xz" -C "$SRC"
  (
    cd "$SRC/bc-7.0.3"
    cat > /tmp/ch08-build-bc.sh <<'__CH08_SCRIPT_BC_END__'
CC='gcc -std=c99' ./configure --prefix=/usr -G -O3 -r

make

make install

__CH08_SCRIPT_BC_END__
    run_script "$name" /tmp/ch08-build-bc.sh
    rm -f /tmp/ch08-build-bc.sh
  )
  clean_dir "$SRC/bc-7.0.3"
  mark_done "$name"
}

# ------------------------------------------------------------
# 8.16. Flex-2.6.4  (flex)
# ------------------------------------------------------------
step_flex() {
  local name=flex pkg=flex-2.6.4
  echo; echo "========== 8.16. Flex-2.6.4 (flex) =========="
  clean_dir "$SRC/flex-2.6.4"; need_tar "flex-2.6.4.tar.gz"; tar -xf "$SRC/flex-2.6.4.tar.gz" -C "$SRC"
  (
    cd "$SRC/flex-2.6.4"
    cat > /tmp/ch08-build-flex.sh <<'__CH08_SCRIPT_FLEX_END__'
./configure --prefix=/usr    \
            --disable-static \
            --docdir=/usr/share/doc/flex-2.6.4

make

make install

ln -sv flex   /usr/bin/lex
ln -sv flex.1 /usr/share/man/man1/lex.1

__CH08_SCRIPT_FLEX_END__
    run_script "$name" /tmp/ch08-build-flex.sh
    rm -f /tmp/ch08-build-flex.sh
  )
  clean_dir "$SRC/flex-2.6.4"
  mark_done "$name"
}

# ------------------------------------------------------------
# 8.17. Tcl-8.6.18  (tcl)
# ------------------------------------------------------------
step_tcl() {
  local name=tcl pkg=tcl8.6.18
  echo; echo "========== 8.17. Tcl-8.6.18 (tcl) =========="
  clean_dir "$SRC/tcl8.6.18"; need_tar "tcl8.6.18-src.tar.gz"; tar -xf "$SRC/tcl8.6.18-src.tar.gz" -C "$SRC"
  (
    cd "$SRC/tcl8.6.18"
    cat > /tmp/ch08-build-tcl.sh <<'__CH08_SCRIPT_TCL_END__'
SRCDIR=$(pwd)
cd unix
./configure --prefix=/usr           \
            --mandir=/usr/share/man \
            --disable-rpath

make

sed -e "s|$SRCDIR/unix|/usr/lib|" \
    -e "s|$SRCDIR|/usr/include|"  \
    -i tclConfig.sh

sed -e "s|$SRCDIR/unix/pkgs/tdbc1.1.13|/usr/lib/tdbc1.1.13|" \
    -e "s|$SRCDIR/pkgs/tdbc1.1.13/generic|/usr/include|"     \
    -e "s|$SRCDIR/pkgs/tdbc1.1.13/library|/usr/lib/tcl8.6|"  \
    -e "s|$SRCDIR/pkgs/tdbc1.1.13|/usr/include|"             \
    -i pkgs/tdbc1.1.13/tdbcConfig.sh

sed -e "s|$SRCDIR/unix/pkgs/itcl4.3.7|/usr/lib/itcl4.3.7|" \
    -e "s|$SRCDIR/pkgs/itcl4.3.7/generic|/usr/include|"    \
    -e "s|$SRCDIR/pkgs/itcl4.3.7|/usr/include|"            \
    -i pkgs/itcl4.3.7/itclConfig.sh

unset SRCDIR

make install 
chmod 644 /usr/lib/libtclstub8.6.a

chmod -v u+w /usr/lib/libtcl8.6.so

make install-private-headers

ln -sfv tclsh8.6 /usr/bin/tclsh

mv -v /usr/share/man/man3/{Thread,Tcl_Thread}.3

cd ..
tar -xf ../tcl8.6.18-html.tar.gz --strip-components=1
mkdir -v -p /usr/share/doc/tcl-8.6.18
cp -v -r  ./html/* /usr/share/doc/tcl-8.6.18

__CH08_SCRIPT_TCL_END__
    run_script "$name" /tmp/ch08-build-tcl.sh
    rm -f /tmp/ch08-build-tcl.sh
  )
  clean_dir "$SRC/tcl8.6.18"
  mark_done "$name"
}

# ------------------------------------------------------------
# 8.18. Expect-5.45.4  (expect)
# ------------------------------------------------------------
step_expect() {
  local name=expect pkg=expect5.45.4
  echo; echo "========== 8.18. Expect-5.45.4 (expect) =========="
  clean_dir "$SRC/expect5.45.4"; need_tar "expect5.45.4.tar.gz"; tar -xf "$SRC/expect5.45.4.tar.gz" -C "$SRC"
  (
    cd "$SRC/expect5.45.4"
    cat > /tmp/ch08-build-expect.sh <<'__CH08_SCRIPT_EXPECT_END__'
patch -Np1 -i ../expect-5.45.4-gcc15-1.patch

./configure --prefix=/usr           \
            --with-tcl=/usr/lib     \
            --enable-shared         \
            --disable-rpath         \
            --mandir=/usr/share/man \
            --with-tclinclude=/usr/include

make

make install
ln -svf expect5.45.4/libexpect5.45.4.so /usr/lib

__CH08_SCRIPT_EXPECT_END__
    run_script "$name" /tmp/ch08-build-expect.sh
    rm -f /tmp/ch08-build-expect.sh
  )
  clean_dir "$SRC/expect5.45.4"
  mark_done "$name"
}

# ------------------------------------------------------------
# 8.19. DejaGNU-1.6.3  (dejagnu)
# ------------------------------------------------------------
step_dejagnu() {
  local name=dejagnu pkg=dejagnu-1.6.3
  echo; echo "========== 8.19. DejaGNU-1.6.3 (dejagnu) =========="
  clean_dir "$SRC/dejagnu-1.6.3"; need_tar "dejagnu-1.6.3.tar.gz"; tar -xf "$SRC/dejagnu-1.6.3.tar.gz" -C "$SRC"
  (
    cd "$SRC/dejagnu-1.6.3"
    cat > /tmp/ch08-build-dejagnu.sh <<'__CH08_SCRIPT_DEJAGNU_END__'
mkdir -v build
cd       build

../configure --prefix=/usr
makeinfo --html --no-split -o doc/dejagnu.html ../doc/dejagnu.texi
makeinfo --plaintext       -o doc/dejagnu.txt  ../doc/dejagnu.texi

make install
install -v -dm755  /usr/share/doc/dejagnu-1.6.3
install -v -m644   doc/dejagnu.{html,txt} /usr/share/doc/dejagnu-1.6.3

__CH08_SCRIPT_DEJAGNU_END__
    run_script "$name" /tmp/ch08-build-dejagnu.sh
    rm -f /tmp/ch08-build-dejagnu.sh
  )
  clean_dir "$SRC/dejagnu-1.6.3"
  mark_done "$name"
}

# ------------------------------------------------------------
# 8.20. Ninja-1.13.2  (ninja)
# ------------------------------------------------------------
step_ninja() {
  local name=ninja pkg=ninja-1.13.2
  echo; echo "========== 8.20. Ninja-1.13.2 (ninja) =========="
  clean_dir "$SRC/ninja-1.13.2"; need_tar "ninja-1.13.2.tar.gz"; tar -xf "$SRC/ninja-1.13.2.tar.gz" -C "$SRC"
  (
    cd "$SRC/ninja-1.13.2"
    cat > /tmp/ch08-build-ninja.sh <<'__CH08_SCRIPT_NINJA_END__'
sed -i '/int Guess/a \
  int   j = 0;\
  char* jobs = getenv( "NINJAJOBS" );\
  if ( jobs != NULL ) j = atoi( jobs );\
  if ( j > 0 ) return j;\
' src/ninja.cc

python3 configure.py --bootstrap --verbose

install -vm755 ninja /usr/bin/
install -vDm644 misc/bash-completion /usr/share/bash-completion/completions/ninja
install -vDm644 misc/zsh-completion  /usr/share/zsh/site-functions/_ninja

__CH08_SCRIPT_NINJA_END__
    run_script "$name" /tmp/ch08-build-ninja.sh
    rm -f /tmp/ch08-build-ninja.sh
  )
  clean_dir "$SRC/ninja-1.13.2"
  mark_done "$name"
}

# ------------------------------------------------------------
# 8.21. Pkgconf-3.0.5  (pkgconf)
# ------------------------------------------------------------
step_pkgconf() {
  local name=pkgconf pkg=pkgconf-3.0.5
  echo; echo "========== 8.21. Pkgconf-3.0.5 (pkgconf) =========="
  clean_dir "$SRC/pkgconf-3.0.5"; need_tar "pkgconf-3.0.5.tar.xz"; tar -xf "$SRC/pkgconf-3.0.5.tar.xz" -C "$SRC"
  (
    cd "$SRC/pkgconf-3.0.5"
    cat > /tmp/ch08-build-pkgconf.sh <<'__CH08_SCRIPT_PKGCONF_END__'
tar -xf ../meson-1.12.0.tar.gz

mkdir build
cd    build

python3 ../meson-1.12.0/meson.py setup --prefix=/usr --buildtype=release ..

ninja

ninja install
mv /usr/share/doc/pkgconf{,-3.0.5}

ln -sv pkgconf   /usr/bin/pkg-config
ln -sv pkgconf.1 /usr/share/man/man1/pkg-config.1

__CH08_SCRIPT_PKGCONF_END__
    run_script "$name" /tmp/ch08-build-pkgconf.sh
    rm -f /tmp/ch08-build-pkgconf.sh
  )
  clean_dir "$SRC/pkgconf-3.0.5"
  mark_done "$name"
}

# ------------------------------------------------------------
# 8.22. Binutils-2.47  (binutils)
# ------------------------------------------------------------
step_binutils() {
  local name=binutils pkg=binutils-2.47
  echo; echo "========== 8.22. Binutils-2.47 (binutils) =========="
  clean_dir "$SRC/binutils-2.47"; need_tar "binutils-2.47.tar.xz"; tar -xf "$SRC/binutils-2.47.tar.xz" -C "$SRC"
  (
    cd "$SRC/binutils-2.47"
    cat > /tmp/ch08-build-binutils.sh <<'__CH08_SCRIPT_BINUTILS_END__'
mkdir -v build
cd       build

../configure --prefix=/usr       \
             --sysconfdir=/etc   \
             --enable-ld=default \
             --enable-plugins    \
             --enable-shared     \
             --disable-werror    \
             --enable-64-bit-bfd \
             --enable-new-dtags  \
             --with-system-zlib  \
             --with-lib-path=/usr/lib \
             --enable-default-hash-style=gnu

make tooldir=/usr

make tooldir=/usr install

rm -rfv /usr/lib/lib{bfd,ctf,ctf-nobfd,gprofng,opcodes,sframe}.a \
        /usr/share/doc/gprofng/

__CH08_SCRIPT_BINUTILS_END__
    run_script "$name" /tmp/ch08-build-binutils.sh
    rm -f /tmp/ch08-build-binutils.sh
  )
  clean_dir "$SRC/binutils-2.47"
  mark_done "$name"
}

# ------------------------------------------------------------
# 8.23. GMP-6.3.0  (gmp)
# ------------------------------------------------------------
step_gmp() {
  local name=gmp pkg=gmp-6.3.0
  echo; echo "========== 8.23. GMP-6.3.0 (gmp) =========="
  clean_dir "$SRC/gmp-6.3.0"; need_tar "gmp-6.3.0.tar.xz"; tar -xf "$SRC/gmp-6.3.0.tar.xz" -C "$SRC"
  (
    cd "$SRC/gmp-6.3.0"
    cat > /tmp/ch08-build-gmp.sh <<'__CH08_SCRIPT_GMP_END__'
sed -i '/long long t1;/,+1s/()/(...)/' configure

./configure --prefix=/usr    \
            --enable-cxx     \
            --disable-static \
            --docdir=/usr/share/doc/gmp-6.3.0

make
make html

make install
make install-html

__CH08_SCRIPT_GMP_END__
    run_script "$name" /tmp/ch08-build-gmp.sh
    rm -f /tmp/ch08-build-gmp.sh
  )
  clean_dir "$SRC/gmp-6.3.0"
  mark_done "$name"
}

# ------------------------------------------------------------
# 8.24. MPFR-4.2.2  (mpfr)
# ------------------------------------------------------------
step_mpfr() {
  local name=mpfr pkg=mpfr-4.2.2
  echo; echo "========== 8.24. MPFR-4.2.2 (mpfr) =========="
  clean_dir "$SRC/mpfr-4.2.2"; need_tar "mpfr-4.2.2.tar.xz"; tar -xf "$SRC/mpfr-4.2.2.tar.xz" -C "$SRC"
  (
    cd "$SRC/mpfr-4.2.2"
    cat > /tmp/ch08-build-mpfr.sh <<'__CH08_SCRIPT_MPFR_END__'
./configure --prefix=/usr        \
            --disable-static     \
            --enable-thread-safe \
            --docdir=/usr/share/doc/mpfr-4.2.2

make
make html

make install
make install-html

__CH08_SCRIPT_MPFR_END__
    run_script "$name" /tmp/ch08-build-mpfr.sh
    rm -f /tmp/ch08-build-mpfr.sh
  )
  clean_dir "$SRC/mpfr-4.2.2"
  mark_done "$name"
}

# ------------------------------------------------------------
# 8.25. MPC-1.4.1  (mpc)
# ------------------------------------------------------------
step_mpc() {
  local name=mpc pkg=mpc-1.4.1
  echo; echo "========== 8.25. MPC-1.4.1 (mpc) =========="
  clean_dir "$SRC/mpc-1.4.1"; need_tar "mpc-1.4.1.tar.xz"; tar -xf "$SRC/mpc-1.4.1.tar.xz" -C "$SRC"
  (
    cd "$SRC/mpc-1.4.1"
    cat > /tmp/ch08-build-mpc.sh <<'__CH08_SCRIPT_MPC_END__'
./configure --prefix=/usr    \
            --disable-static \
            --docdir=/usr/share/doc/mpc-1.4.1

make
make html

make install
make install-html

__CH08_SCRIPT_MPC_END__
    run_script "$name" /tmp/ch08-build-mpc.sh
    rm -f /tmp/ch08-build-mpc.sh
  )
  clean_dir "$SRC/mpc-1.4.1"
  mark_done "$name"
}

# ------------------------------------------------------------
# 8.26. Attr-2.6.0  (attr)
# ------------------------------------------------------------
step_attr() {
  local name=attr pkg=attr-2.6.0
  echo; echo "========== 8.26. Attr-2.6.0 (attr) =========="
  clean_dir "$SRC/attr-2.6.0"; need_tar "attr-2.6.0.tar.gz"; tar -xf "$SRC/attr-2.6.0.tar.gz" -C "$SRC"
  (
    cd "$SRC/attr-2.6.0"
    cat > /tmp/ch08-build-attr.sh <<'__CH08_SCRIPT_ATTR_END__'
./configure --prefix=/usr     \
            --disable-static  \
            --sysconfdir=/etc \
            --docdir=/usr/share/doc/attr-2.6.0

make

make install

__CH08_SCRIPT_ATTR_END__
    run_script "$name" /tmp/ch08-build-attr.sh
    rm -f /tmp/ch08-build-attr.sh
  )
  clean_dir "$SRC/attr-2.6.0"
  mark_done "$name"
}

# ------------------------------------------------------------
# 8.27. Acl-2.4.0  (acl)
# ------------------------------------------------------------
step_acl() {
  local name=acl pkg=acl-2.4.0
  echo; echo "========== 8.27. Acl-2.4.0 (acl) =========="
  clean_dir "$SRC/acl-2.4.0"; need_tar "acl-2.4.0.tar.xz"; tar -xf "$SRC/acl-2.4.0.tar.xz" -C "$SRC"
  (
    cd "$SRC/acl-2.4.0"
    cat > /tmp/ch08-build-acl.sh <<'__CH08_SCRIPT_ACL_END__'
./configure --prefix=/usr    \
            --disable-static \
            --docdir=/usr/share/doc/acl-2.4.0

make

make install

__CH08_SCRIPT_ACL_END__
    run_script "$name" /tmp/ch08-build-acl.sh
    rm -f /tmp/ch08-build-acl.sh
  )
  clean_dir "$SRC/acl-2.4.0"
  mark_done "$name"
}

# ------------------------------------------------------------
# 8.28. Libcap-2.78  (libcap)
# ------------------------------------------------------------
step_libcap() {
  local name=libcap pkg=libcap-2.78
  echo; echo "========== 8.28. Libcap-2.78 (libcap) =========="
  clean_dir "$SRC/libcap-2.78"; need_tar "libcap-2.78.tar.xz"; tar -xf "$SRC/libcap-2.78.tar.xz" -C "$SRC"
  (
    cd "$SRC/libcap-2.78"
    cat > /tmp/ch08-build-libcap.sh <<'__CH08_SCRIPT_LIBCAP_END__'
sed -i '/install -m.*STA/d' libcap/Makefile

make prefix=/usr lib=lib

make prefix=/usr lib=lib install

__CH08_SCRIPT_LIBCAP_END__
    run_script "$name" /tmp/ch08-build-libcap.sh
    rm -f /tmp/ch08-build-libcap.sh
  )
  clean_dir "$SRC/libcap-2.78"
  mark_done "$name"
}

# ------------------------------------------------------------
# 8.29. Libxcrypt-4.5.2  (libxcrypt)
# ------------------------------------------------------------
step_libxcrypt() {
  local name=libxcrypt pkg=libxcrypt-4.5.2
  echo; echo "========== 8.29. Libxcrypt-4.5.2 (libxcrypt) =========="
  clean_dir "$SRC/libxcrypt-4.5.2"; need_tar "libxcrypt-4.5.2.tar.xz"; tar -xf "$SRC/libxcrypt-4.5.2.tar.xz" -C "$SRC"
  (
    cd "$SRC/libxcrypt-4.5.2"
    cat > /tmp/ch08-build-libxcrypt.sh <<'__CH08_SCRIPT_LIBXCRYPT_END__'
sed -i '/strchr/s/const//' lib/crypt-{sm3,gost}-yescrypt.c

./configure --prefix=/usr                \
            --enable-hashes=strong,glibc \
            --enable-obsolete-api=no     \
            --disable-static             \
            --disable-failure-tokens

make

make install

make distclean
./configure --prefix=/usr                \
            --enable-hashes=strong,glibc \
            --enable-obsolete-api=glibc  \
            --disable-static             \
            --disable-failure-tokens
make
cp -av --remove-destination .libs/libcrypt.so.1* /usr/lib

__CH08_SCRIPT_LIBXCRYPT_END__
    run_script "$name" /tmp/ch08-build-libxcrypt.sh
    rm -f /tmp/ch08-build-libxcrypt.sh
  )
  clean_dir "$SRC/libxcrypt-4.5.2"
  mark_done "$name"
}

# ------------------------------------------------------------
# 8.30. Shadow-4.20.2  (shadow)
# ------------------------------------------------------------
step_shadow() {
  local name=shadow pkg=shadow-4.20.2
  echo; echo "========== 8.30. Shadow-4.20.2 (shadow) =========="
  clean_dir "$SRC/shadow-4.20.2"; need_tar "shadow-4.20.2.tar.xz"; tar -xf "$SRC/shadow-4.20.2.tar.xz" -C "$SRC"
  (
    cd "$SRC/shadow-4.20.2"
    cat > /tmp/ch08-build-shadow.sh <<'__CH08_SCRIPT_SHADOW_END__'
find man -name Makefile.in -exec sed -i 's/getspnam\.3 / /' {} \;
find man -name Makefile.in -exec sed -i 's/passwd\.5 / /'   {} \;

sed -e 's:#ENCRYPT_METHOD SHA512:ENCRYPT_METHOD YESCRYPT:' \
    -e 's:/var/spool/mail:/var/mail:'                      \
    -e '/PATH=/{s@/sbin:@@;s@/bin:@@}'                     \
    -i etc/login.defs

touch /usr/bin/passwd
./configure --sysconfdir=/etc   \
            --disable-static    \
            --with-{b,yes}crypt \
            --without-libbsd    \
            --disable-logind    \
            --with-group-name-max-length=32

make

make exec_prefix=/usr install
make -C man install-man

pwconv

grpconv

mkdir -p /etc/default
useradd -D --gid 999

sed -i '/MAIL/s/yes/no/' /etc/default/useradd

touch /etc/sub{u,g}id

# 原书为交互式 `passwd root`；此处非交互设置 root 密码为 root（进入系统后请立即 passwd 修改）
echo 'root:root' | chpasswd

__CH08_SCRIPT_SHADOW_END__
    run_script "$name" /tmp/ch08-build-shadow.sh
    rm -f /tmp/ch08-build-shadow.sh
  )
  clean_dir "$SRC/shadow-4.20.2"
  mark_done "$name"
}

# ------------------------------------------------------------
# 8.31. Gawk-5.4.1  (gawk)
# ------------------------------------------------------------
step_gawk() {
  local name=gawk pkg=gawk-5.4.1
  echo; echo "========== 8.31. Gawk-5.4.1 (gawk) =========="
  clean_dir "$SRC/gawk-5.4.1"; need_tar "gawk-5.4.1.tar.xz"; tar -xf "$SRC/gawk-5.4.1.tar.xz" -C "$SRC"
  (
    cd "$SRC/gawk-5.4.1"
    cat > /tmp/ch08-build-gawk.sh <<'__CH08_SCRIPT_GAWK_END__'
sed -i 's/extras//' Makefile.in

./configure --prefix=/usr

make

rm -f /usr/bin/gawk-5.4.1
make install

ln -sv gawk.1 /usr/share/man/man1/awk.1

install -vDm644 doc/{awkforai.txt,*.{eps,pdf,jpg}} -t /usr/share/doc/gawk-5.4.1

__CH08_SCRIPT_GAWK_END__
    run_script "$name" /tmp/ch08-build-gawk.sh
    rm -f /tmp/ch08-build-gawk.sh
  )
  clean_dir "$SRC/gawk-5.4.1"
  mark_done "$name"
}

# ------------------------------------------------------------
# 8.32. GCC-16.2.0  (gcc)
# ------------------------------------------------------------
step_gcc() {
  local name=gcc pkg=gcc-16.2.0
  echo; echo "========== 8.32. GCC-16.2.0 (gcc) =========="
  clean_dir "$SRC/gcc-16.2.0"; need_tar "gcc-16.2.0.tar.xz"; tar -xf "$SRC/gcc-16.2.0.tar.xz" -C "$SRC"
  (
    cd "$SRC/gcc-16.2.0"
    cat > /tmp/ch08-build-gcc.sh <<'__CH08_SCRIPT_GCC_END__'
case $(uname -m) in
  x86_64)
    sed -e '/m64=/s/lib64/lib/' \
        -i.orig gcc/config/i386/t-linux64
  ;;
esac

mkdir -v build
cd       build

../configure --prefix=/usr            \
             LD=ld                    \
             --enable-languages=c,c++ \
             --enable-default-pie     \
             --enable-default-ssp     \
             --enable-host-pie        \
             --enable-targets=all     \
             --disable-multilib       \
             --disable-bootstrap      \
             --disable-fixincludes    \
             --with-system-zlib

make

ulimit -s -H unlimited

make install

for d in $(gcc -print-file-name=include){,-fixed}; do
  if [ -e "$d" ]; then chown -v -R root:root "$d"; else echo "跳过不存在的 $d"; fi
done

ln -svr /usr/bin/cpp /usr/lib

ln -sv gcc.1 /usr/share/man/man1/cc.1

ln -sfvr $(gcc -print-prog-name=liblto_plugin.so) /usr/lib/bfd-plugins/

echo 'int main(){}' | cc -x c - -v -Wl,--verbose &> dummy.log
readelf -l a.out | grep ': /lib'

grep -E -o '/usr/lib.*/S?crt[1in].*succeeded' dummy.log

grep -B4 '^ /usr/include' dummy.log

grep 'SEARCH.*/usr/lib' dummy.log |sed 's|; |\n|g'

grep "/lib.*/libc.so.6 " dummy.log

grep found dummy.log

rm -v a.out dummy.log

mkdir -pv /usr/share/gdb/auto-load/usr/lib
mv -v /usr/lib/*gdb.py /usr/share/gdb/auto-load/usr/lib

__CH08_SCRIPT_GCC_END__
    run_script "$name" /tmp/ch08-build-gcc.sh
    rm -f /tmp/ch08-build-gcc.sh
  )
  clean_dir "$SRC/gcc-16.2.0"
  mark_done "$name"
}

# ------------------------------------------------------------
# 8.33. Ncurses-6.6  (ncurses)
# ------------------------------------------------------------
step_ncurses() {
  local name=ncurses pkg=ncurses-6.6
  echo; echo "========== 8.33. Ncurses-6.6 (ncurses) =========="
  clean_dir "$SRC/ncurses-6.6"; need_tar "ncurses-6.6.tar.gz"; tar -xf "$SRC/ncurses-6.6.tar.gz" -C "$SRC"
  (
    cd "$SRC/ncurses-6.6"
    cat > /tmp/ch08-build-ncurses.sh <<'__CH08_SCRIPT_NCURSES_END__'
./configure --prefix=/usr           \
            --mandir=/usr/share/man \
            --with-shared           \
            --without-debug         \
            --without-normal        \
            --with-cxx-shared       \
            --enable-pc-files       \
            --with-pkg-config-libdir=/usr/lib/pkgconfig

make

make DESTDIR=$PWD/dest install
sed -e 's/^#if.*XOPEN.*$/#if 1/' \
    -i dest/usr/include/curses.h
cp --remove-destination -av dest/* /

for lib in ncurses form panel menu ; do
    ln -sfv lib${lib}w.so /usr/lib/lib${lib}.so
    ln -sfv ${lib}w.pc    /usr/lib/pkgconfig/${lib}.pc
done

ln -sfv libncursesw.so /usr/lib/libcurses.so

cp -v -R doc -T /usr/share/doc/ncurses-6.6

__CH08_SCRIPT_NCURSES_END__
    run_script "$name" /tmp/ch08-build-ncurses.sh
    rm -f /tmp/ch08-build-ncurses.sh
  )
  clean_dir "$SRC/ncurses-6.6"
  mark_done "$name"
}

# ------------------------------------------------------------
# 8.34. Sed-4.10  (sed)
# ------------------------------------------------------------
step_sed() {
  local name=sed pkg=sed-4.10
  echo; echo "========== 8.34. Sed-4.10 (sed) =========="
  clean_dir "$SRC/sed-4.10"; need_tar "sed-4.10.tar.xz"; tar -xf "$SRC/sed-4.10.tar.xz" -C "$SRC"
  (
    cd "$SRC/sed-4.10"
    cat > /tmp/ch08-build-sed.sh <<'__CH08_SCRIPT_SED_END__'
./configure --prefix=/usr

make
make html

make install
install -vDm644 doc/sed.html -t /usr/share/doc/sed-4.10

__CH08_SCRIPT_SED_END__
    run_script "$name" /tmp/ch08-build-sed.sh
    rm -f /tmp/ch08-build-sed.sh
  )
  clean_dir "$SRC/sed-4.10"
  mark_done "$name"
}

# ------------------------------------------------------------
# 8.35. Psmisc-23.7  (psmisc)
# ------------------------------------------------------------
step_psmisc() {
  local name=psmisc pkg=psmisc-23.7
  echo; echo "========== 8.35. Psmisc-23.7 (psmisc) =========="
  clean_dir "$SRC/psmisc-23.7"; need_tar "psmisc-23.7.tar.xz"; tar -xf "$SRC/psmisc-23.7.tar.xz" -C "$SRC"
  (
    cd "$SRC/psmisc-23.7"
    cat > /tmp/ch08-build-psmisc.sh <<'__CH08_SCRIPT_PSMISC_END__'
./configure --prefix=/usr

make

make install

__CH08_SCRIPT_PSMISC_END__
    run_script "$name" /tmp/ch08-build-psmisc.sh
    rm -f /tmp/ch08-build-psmisc.sh
  )
  clean_dir "$SRC/psmisc-23.7"
  mark_done "$name"
}

# ------------------------------------------------------------
# 8.36. Gettext-1.0  (gettext)
# ------------------------------------------------------------
step_gettext() {
  local name=gettext pkg=gettext-1.0
  echo; echo "========== 8.36. Gettext-1.0 (gettext) =========="
  clean_dir "$SRC/gettext-1.0"; need_tar "gettext-1.0.tar.xz"; tar -xf "$SRC/gettext-1.0.tar.xz" -C "$SRC"
  (
    cd "$SRC/gettext-1.0"
    cat > /tmp/ch08-build-gettext.sh <<'__CH08_SCRIPT_GETTEXT_END__'
./configure --prefix=/usr    \
            --disable-static \
            --docdir=/usr/share/doc/gettext-1.0

make

make install
chmod -v 0755 /usr/lib/preloadable_libintl.so

__CH08_SCRIPT_GETTEXT_END__
    run_script "$name" /tmp/ch08-build-gettext.sh
    rm -f /tmp/ch08-build-gettext.sh
  )
  clean_dir "$SRC/gettext-1.0"
  mark_done "$name"
}

# ------------------------------------------------------------
# 8.37. Bison-3.8.2  (bison)
# ------------------------------------------------------------
step_bison() {
  local name=bison pkg=bison-3.8.2
  echo; echo "========== 8.37. Bison-3.8.2 (bison) =========="
  clean_dir "$SRC/bison-3.8.2"; need_tar "bison-3.8.2.tar.xz"; tar -xf "$SRC/bison-3.8.2.tar.xz" -C "$SRC"
  (
    cd "$SRC/bison-3.8.2"
    cat > /tmp/ch08-build-bison.sh <<'__CH08_SCRIPT_BISON_END__'
./configure --prefix=/usr --docdir=/usr/share/doc/bison-3.8.2

make

make install

__CH08_SCRIPT_BISON_END__
    run_script "$name" /tmp/ch08-build-bison.sh
    rm -f /tmp/ch08-build-bison.sh
  )
  clean_dir "$SRC/bison-3.8.2"
  mark_done "$name"
}

# ------------------------------------------------------------
# 8.38. Grep-3.12  (grep)
# ------------------------------------------------------------
step_grep() {
  local name=grep pkg=grep-3.12
  echo; echo "========== 8.38. Grep-3.12 (grep) =========="
  clean_dir "$SRC/grep-3.12"; need_tar "grep-3.12.tar.xz"; tar -xf "$SRC/grep-3.12.tar.xz" -C "$SRC"
  (
    cd "$SRC/grep-3.12"
    cat > /tmp/ch08-build-grep.sh <<'__CH08_SCRIPT_GREP_END__'
sed -i "s/echo/#echo/" src/egrep.sh

./configure --prefix=/usr

make

make install

__CH08_SCRIPT_GREP_END__
    run_script "$name" /tmp/ch08-build-grep.sh
    rm -f /tmp/ch08-build-grep.sh
  )
  clean_dir "$SRC/grep-3.12"
  mark_done "$name"
}

# ------------------------------------------------------------
# 8.39. Bash-5.3  (bash)
# ------------------------------------------------------------
step_bash() {
  local name=bash pkg=bash-5.3
  echo; echo "========== 8.39. Bash-5.3 (bash) =========="
  clean_dir "$SRC/bash-5.3"; need_tar "bash-5.3.tar.gz"; tar -xf "$SRC/bash-5.3.tar.gz" -C "$SRC"
  (
    cd "$SRC/bash-5.3"
    cat > /tmp/ch08-build-bash.sh <<'__CH08_SCRIPT_BASH_END__'
./configure --prefix=/usr             \
            --without-bash-malloc     \
            --with-installed-readline \
            --docdir=/usr/share/doc/bash-5.3

make

make install

__CH08_SCRIPT_BASH_END__
    run_script "$name" /tmp/ch08-build-bash.sh
    rm -f /tmp/ch08-build-bash.sh
  )
  clean_dir "$SRC/bash-5.3"
  mark_done "$name"
}

# ------------------------------------------------------------
# 8.40. Libtool-2.6.2  (libtool)
# ------------------------------------------------------------
step_libtool() {
  local name=libtool pkg=libtool-2.6.2
  echo; echo "========== 8.40. Libtool-2.6.2 (libtool) =========="
  clean_dir "$SRC/libtool-2.6.2"; need_tar "libtool-2.6.2.tar.xz"; tar -xf "$SRC/libtool-2.6.2.tar.xz" -C "$SRC"
  (
    cd "$SRC/libtool-2.6.2"
    cat > /tmp/ch08-build-libtool.sh <<'__CH08_SCRIPT_LIBTOOL_END__'
./configure --prefix=/usr

make

make install

rm -fv /usr/lib/libltdl.a

__CH08_SCRIPT_LIBTOOL_END__
    run_script "$name" /tmp/ch08-build-libtool.sh
    rm -f /tmp/ch08-build-libtool.sh
  )
  clean_dir "$SRC/libtool-2.6.2"
  mark_done "$name"
}

# ------------------------------------------------------------
# 8.41. GDBM-1.26  (gdbm)
# ------------------------------------------------------------
step_gdbm() {
  local name=gdbm pkg=gdbm-1.26
  echo; echo "========== 8.41. GDBM-1.26 (gdbm) =========="
  clean_dir "$SRC/gdbm-1.26"; need_tar "gdbm-1.26.tar.gz"; tar -xf "$SRC/gdbm-1.26.tar.gz" -C "$SRC"
  (
    cd "$SRC/gdbm-1.26"
    cat > /tmp/ch08-build-gdbm.sh <<'__CH08_SCRIPT_GDBM_END__'
./configure --prefix=/usr    \
            --disable-static \
            --enable-libgdbm-compat

make

make install

__CH08_SCRIPT_GDBM_END__
    run_script "$name" /tmp/ch08-build-gdbm.sh
    rm -f /tmp/ch08-build-gdbm.sh
  )
  clean_dir "$SRC/gdbm-1.26"
  mark_done "$name"
}

# ------------------------------------------------------------
# 8.42. Gperf-3.3  (gperf)
# ------------------------------------------------------------
step_gperf() {
  local name=gperf pkg=gperf-3.3
  echo; echo "========== 8.42. Gperf-3.3 (gperf) =========="
  clean_dir "$SRC/gperf-3.3"; need_tar "gperf-3.3.tar.gz"; tar -xf "$SRC/gperf-3.3.tar.gz" -C "$SRC"
  (
    cd "$SRC/gperf-3.3"
    cat > /tmp/ch08-build-gperf.sh <<'__CH08_SCRIPT_GPERF_END__'
./configure --prefix=/usr --docdir=/usr/share/doc/gperf-3.3

make

make install

__CH08_SCRIPT_GPERF_END__
    run_script "$name" /tmp/ch08-build-gperf.sh
    rm -f /tmp/ch08-build-gperf.sh
  )
  clean_dir "$SRC/gperf-3.3"
  mark_done "$name"
}

# ------------------------------------------------------------
# 8.43. Expat-2.8.3  (expat)
# ------------------------------------------------------------
step_expat() {
  local name=expat pkg=expat-2.8.3
  echo; echo "========== 8.43. Expat-2.8.3 (expat) =========="
  clean_dir "$SRC/expat-2.8.3"; need_tar "expat-2.8.3.tar.xz"; tar -xf "$SRC/expat-2.8.3.tar.xz" -C "$SRC"
  (
    cd "$SRC/expat-2.8.3"
    cat > /tmp/ch08-build-expat.sh <<'__CH08_SCRIPT_EXPAT_END__'
./configure --prefix=/usr    \
            --disable-static \
            --docdir=/usr/share/doc/expat-2.8.3

make

make install

install -v -m644 doc/*.{html,css} /usr/share/doc/expat-2.8.3

__CH08_SCRIPT_EXPAT_END__
    run_script "$name" /tmp/ch08-build-expat.sh
    rm -f /tmp/ch08-build-expat.sh
  )
  clean_dir "$SRC/expat-2.8.3"
  mark_done "$name"
}

# ------------------------------------------------------------
# 8.44. Inetutils-2.8  (inetutils)
# ------------------------------------------------------------
step_inetutils() {
  local name=inetutils pkg=inetutils-2.8
  echo; echo "========== 8.44. Inetutils-2.8 (inetutils) =========="
  clean_dir "$SRC/inetutils-2.8"; need_tar "inetutils-2.8.tar.gz"; tar -xf "$SRC/inetutils-2.8.tar.gz" -C "$SRC"
  (
    cd "$SRC/inetutils-2.8"
    cat > /tmp/ch08-build-inetutils.sh <<'__CH08_SCRIPT_INETUTILS_END__'
sed -i 's/def HAVE_TERMCAP_TGETENT/ 1/' telnet/telnet.c

./configure --prefix=/usr        \
            --bindir=/usr/bin    \
            --localstatedir=/var \
            --disable-logger     \
            --disable-whois      \
            --disable-rcp        \
            --disable-rexec      \
            --disable-rlogin     \
            --disable-rsh        \
            --disable-servers

make

make install

mv -v /usr/{,s}bin/ifconfig

__CH08_SCRIPT_INETUTILS_END__
    run_script "$name" /tmp/ch08-build-inetutils.sh
    rm -f /tmp/ch08-build-inetutils.sh
  )
  clean_dir "$SRC/inetutils-2.8"
  mark_done "$name"
}

# ------------------------------------------------------------
# 8.45. Less-704  (less)
# ------------------------------------------------------------
step_less() {
  local name=less pkg=less-704
  echo; echo "========== 8.45. Less-704 (less) =========="
  clean_dir "$SRC/less-704"; need_tar "less-704.tar.gz"; tar -xf "$SRC/less-704.tar.gz" -C "$SRC"
  (
    cd "$SRC/less-704"
    cat > /tmp/ch08-build-less.sh <<'__CH08_SCRIPT_LESS_END__'
./configure --prefix=/usr --sysconfdir=/etc

make

make install

__CH08_SCRIPT_LESS_END__
    run_script "$name" /tmp/ch08-build-less.sh
    rm -f /tmp/ch08-build-less.sh
  )
  clean_dir "$SRC/less-704"
  mark_done "$name"
}

# ------------------------------------------------------------
# 8.46. Perl-5.44.0  (perl)
# ------------------------------------------------------------
step_perl() {
  local name=perl pkg=perl-5.44.0
  echo; echo "========== 8.46. Perl-5.44.0 (perl) =========="
  clean_dir "$SRC/perl-5.44.0"; need_tar "perl-5.44.0.tar.xz"; tar -xf "$SRC/perl-5.44.0.tar.xz" -C "$SRC"
  (
    cd "$SRC/perl-5.44.0"
    cat > /tmp/ch08-build-perl.sh <<'__CH08_SCRIPT_PERL_END__'
export BUILD_ZLIB=False
export BUILD_BZIP2=0

sh Configure -des                                          \
             -D prefix=/usr                                \
             -D vendorprefix=/usr                          \
             -D privlib=/usr/lib/perl5/5.44/core_perl      \
             -D archlib=/usr/lib/perl5/5.44/core_perl      \
             -D sitelib=/usr/lib/perl5/5.44/site_perl      \
             -D sitearch=/usr/lib/perl5/5.44/site_perl     \
             -D vendorlib=/usr/lib/perl5/5.44/vendor_perl  \
             -D vendorarch=/usr/lib/perl5/5.44/vendor_perl \
             -D man1dir=/usr/share/man/man1                \
             -D man3dir=/usr/share/man/man3                \
             -D pager="/usr/bin/less -isR"                 \
             -D useshrplib                                 \
             -D usethreads

make

make install
unset BUILD_ZLIB BUILD_BZIP2

__CH08_SCRIPT_PERL_END__
    run_script "$name" /tmp/ch08-build-perl.sh
    rm -f /tmp/ch08-build-perl.sh
  )
  clean_dir "$SRC/perl-5.44.0"
  mark_done "$name"
}

# ------------------------------------------------------------
# 8.47. Autoconf-2.73  (autoconf)
# ------------------------------------------------------------
step_autoconf() {
  local name=autoconf pkg=autoconf-2.73
  echo; echo "========== 8.47. Autoconf-2.73 (autoconf) =========="
  clean_dir "$SRC/autoconf-2.73"; need_tar "autoconf-2.73.tar.xz"; tar -xf "$SRC/autoconf-2.73.tar.xz" -C "$SRC"
  (
    cd "$SRC/autoconf-2.73"
    cat > /tmp/ch08-build-autoconf.sh <<'__CH08_SCRIPT_AUTOCONF_END__'
./configure --prefix=/usr

make

make install

__CH08_SCRIPT_AUTOCONF_END__
    run_script "$name" /tmp/ch08-build-autoconf.sh
    rm -f /tmp/ch08-build-autoconf.sh
  )
  clean_dir "$SRC/autoconf-2.73"
  mark_done "$name"
}

# ------------------------------------------------------------
# 8.48. Automake-1.18.1  (automake)
# ------------------------------------------------------------
step_automake() {
  local name=automake pkg=automake-1.18.1
  echo; echo "========== 8.48. Automake-1.18.1 (automake) =========="
  clean_dir "$SRC/automake-1.18.1"; need_tar "automake-1.18.1.tar.xz"; tar -xf "$SRC/automake-1.18.1.tar.xz" -C "$SRC"
  (
    cd "$SRC/automake-1.18.1"
    cat > /tmp/ch08-build-automake.sh <<'__CH08_SCRIPT_AUTOMAKE_END__'
./configure --prefix=/usr --docdir=/usr/share/doc/automake-1.18.1

make

make install

__CH08_SCRIPT_AUTOMAKE_END__
    run_script "$name" /tmp/ch08-build-automake.sh
    rm -f /tmp/ch08-build-automake.sh
  )
  clean_dir "$SRC/automake-1.18.1"
  mark_done "$name"
}

# ------------------------------------------------------------
# 8.49. OpenSSL-4.0.1  (openssl)
# ------------------------------------------------------------
step_openssl() {
  local name=openssl pkg=openssl-4.0.1
  echo; echo "========== 8.49. OpenSSL-4.0.1 (openssl) =========="
  clean_dir "$SRC/openssl-4.0.1"; need_tar "openssl-4.0.1.tar.gz"; tar -xf "$SRC/openssl-4.0.1.tar.gz" -C "$SRC"
  (
    cd "$SRC/openssl-4.0.1"
    cat > /tmp/ch08-build-openssl.sh <<'__CH08_SCRIPT_OPENSSL_END__'
./config --prefix=/usr         \
         --openssldir=/etc/ssl \
         --libdir=lib          \
         shared                \
         zlib-dynamic

make

make INSTALL_LIBS= MANSUFFIX=ssl install

mv -v /usr/share/doc/openssl /usr/share/doc/openssl-4.0.1

cp -vfr doc/* /usr/share/doc/openssl-4.0.1

__CH08_SCRIPT_OPENSSL_END__
    run_script "$name" /tmp/ch08-build-openssl.sh
    rm -f /tmp/ch08-build-openssl.sh
  )
  clean_dir "$SRC/openssl-4.0.1"
  mark_done "$name"
}

# ------------------------------------------------------------
# libelf  (libelf)
# ------------------------------------------------------------
step_libelf() {
  local name=libelf pkg=elfutils-0.195
  echo; echo "========== libelf (libelf) =========="
  clean_dir "$SRC/elfutils-0.195"; need_tar "elfutils-0.195.tar.bz2"; tar -xf "$SRC/elfutils-0.195.tar.bz2" -C "$SRC"
  (
    cd "$SRC/elfutils-0.195"
    cat > /tmp/ch08-build-libelf.sh <<'__CH08_SCRIPT_LIBELF_END__'
./configure --prefix=/usr        \
            --disable-debuginfod \
            --enable-libdebuginfod=dummy

make -C lib
make -C libelf

make -C libelf install
install -vm644 config/libelf.pc /usr/lib/pkgconfig
rm /usr/lib/libelf.a

__CH08_SCRIPT_LIBELF_END__
    run_script "$name" /tmp/ch08-build-libelf.sh
    rm -f /tmp/ch08-build-libelf.sh
  )
  clean_dir "$SRC/elfutils-0.195"
  mark_done "$name"
}

# ------------------------------------------------------------
# 8.51. Libffi-3.8.0  (libffi)
# ------------------------------------------------------------
step_libffi() {
  local name=libffi pkg=libffi-3.8.0
  echo; echo "========== 8.51. Libffi-3.8.0 (libffi) =========="
  clean_dir "$SRC/libffi-3.8.0"; need_tar "libffi-3.8.0.tar.gz"; tar -xf "$SRC/libffi-3.8.0.tar.gz" -C "$SRC"
  (
    cd "$SRC/libffi-3.8.0"
    cat > /tmp/ch08-build-libffi.sh <<'__CH08_SCRIPT_LIBFFI_END__'
./configure --prefix=/usr    \
            --disable-static \
            --with-gcc-arch=native

make

make install

__CH08_SCRIPT_LIBFFI_END__
    run_script "$name" /tmp/ch08-build-libffi.sh
    rm -f /tmp/ch08-build-libffi.sh
  )
  clean_dir "$SRC/libffi-3.8.0"
  mark_done "$name"
}

# ------------------------------------------------------------
# 8.52. Sqlite-3530400  (sqlite)
# ------------------------------------------------------------
step_sqlite() {
  local name=sqlite pkg=sqlite-autoconf-3530400
  echo; echo "========== 8.52. Sqlite-3530400 (sqlite) =========="
  clean_dir "$SRC/sqlite-autoconf-3530400"; need_tar "sqlite-autoconf-3530400.tar.gz"; tar -xf "$SRC/sqlite-autoconf-3530400.tar.gz" -C "$SRC"
  (
    cd "$SRC/sqlite-autoconf-3530400"
    cat > /tmp/ch08-build-sqlite.sh <<'__CH08_SCRIPT_SQLITE_END__'
python3 -m zipfile -e ../sqlite-doc-3530400.zip .

./configure --prefix=/usr     \
            --disable-static  \
            --enable-fts{4,5} \
            CPPFLAGS="-D SQLITE_ENABLE_COLUMN_METADATA=1 \
                      -D SQLITE_ENABLE_UNLOCK_NOTIFY=1   \
                      -D SQLITE_ENABLE_DBSTAT_VTAB=1     \
                      -D SQLITE_SECURE_DELETE=1"

make LDFLAGS.rpath=""

make install

cp -v -R sqlite-doc-3530400 -T /usr/share/doc/sqlite-3.53.4

__CH08_SCRIPT_SQLITE_END__
    run_script "$name" /tmp/ch08-build-sqlite.sh
    rm -f /tmp/ch08-build-sqlite.sh
  )
  clean_dir "$SRC/sqlite-autoconf-3530400"
  mark_done "$name"
}

# ------------------------------------------------------------
# 8.53. mpdecimal-4.0.1  (mpdecimal)
# ------------------------------------------------------------
step_mpdecimal() {
  local name=mpdecimal pkg=mpdecimal-4.0.1
  echo; echo "========== 8.53. mpdecimal-4.0.1 (mpdecimal) =========="
  clean_dir "$SRC/mpdecimal-4.0.1"; need_tar "mpdecimal-4.0.1.tar.gz"; tar -xf "$SRC/mpdecimal-4.0.1.tar.gz" -C "$SRC"
  (
    cd "$SRC/mpdecimal-4.0.1"
    cat > /tmp/ch08-build-mpdecimal.sh <<'__CH08_SCRIPT_MPDECIMAL_END__'
./configure --prefix=/usr    \
            --disable-static \
            --docdir=/usr/share/doc/mpdecimal-4.0.1

make

make install

__CH08_SCRIPT_MPDECIMAL_END__
    run_script "$name" /tmp/ch08-build-mpdecimal.sh
    rm -f /tmp/ch08-build-mpdecimal.sh
  )
  clean_dir "$SRC/mpdecimal-4.0.1"
  mark_done "$name"
}

# ------------------------------------------------------------
# 8.54. Python-3.14.7  (python)
# ------------------------------------------------------------
step_python() {
  local name=python pkg=Python-3.14.7
  echo; echo "========== 8.54. Python-3.14.7 (python) =========="
  clean_dir "$SRC/Python-3.14.7"; need_tar "Python-3.14.7.tar.xz"; tar -xf "$SRC/Python-3.14.7.tar.xz" -C "$SRC"
  (
    cd "$SRC/Python-3.14.7"
    cat > /tmp/ch08-build-python.sh <<'__CH08_SCRIPT_PYTHON_END__'
patch -Np1 -i ../Python-3.14.7-openssl_4-1.patch

./configure --prefix=/usr          \
            --enable-shared        \
            --with-system-expat    \
            --enable-optimizations \
            --without-static-libpython

make

make install

cat > /etc/pip.conf << EOF
[global]
root-user-action = ignore
disable-pip-version-check = true
EOF

install -v -dm755 /usr/share/doc/python-3.14.7/html

tar --strip-components=1  \
    --no-same-owner       \
    --no-same-permissions \
    -C /usr/share/doc/python-3.14.7/html \
    -xvf ../python-3.14.7-docs-html.tar.bz2

__CH08_SCRIPT_PYTHON_END__
    run_script "$name" /tmp/ch08-build-python.sh
    rm -f /tmp/ch08-build-python.sh
  )
  clean_dir "$SRC/Python-3.14.7"
  mark_done "$name"
}

# ------------------------------------------------------------
# 8.55. Flit-Core-4.0.2  (flit-core)
# ------------------------------------------------------------
step_flit_core() {
  local name=flit-core pkg=flit_core-4.0.2
  echo; echo "========== 8.55. Flit-Core-4.0.2 (flit-core) =========="
  clean_dir "$SRC/flit_core-4.0.2"; need_tar "flit_core-4.0.2.tar.gz"; tar -xf "$SRC/flit_core-4.0.2.tar.gz" -C "$SRC"
  (
    cd "$SRC/flit_core-4.0.2"
    cat > /tmp/ch08-build-flit-core.sh <<'__CH08_SCRIPT_FLIT_CORE_END__'
pip3 wheel -w dist --no-cache-dir --no-build-isolation --no-deps $PWD

pip3 install --no-index --find-links dist flit_core

__CH08_SCRIPT_FLIT_CORE_END__
    run_script "$name" /tmp/ch08-build-flit-core.sh
    rm -f /tmp/ch08-build-flit-core.sh
  )
  clean_dir "$SRC/flit_core-4.0.2"
  mark_done "$name"
}

# ------------------------------------------------------------
# 8.56. Packaging-26.3  (packaging)
# ------------------------------------------------------------
step_packaging() {
  local name=packaging pkg=packaging-26.3
  echo; echo "========== 8.56. Packaging-26.3 (packaging) =========="
  clean_dir "$SRC/packaging-26.3"; need_tar "packaging-26.3.tar.gz"; tar -xf "$SRC/packaging-26.3.tar.gz" -C "$SRC"
  (
    cd "$SRC/packaging-26.3"
    cat > /tmp/ch08-build-packaging.sh <<'__CH08_SCRIPT_PACKAGING_END__'
pip3 wheel -w dist --no-cache-dir --no-build-isolation --no-deps $PWD

pip3 install --no-index --find-links dist packaging

__CH08_SCRIPT_PACKAGING_END__
    run_script "$name" /tmp/ch08-build-packaging.sh
    rm -f /tmp/ch08-build-packaging.sh
  )
  clean_dir "$SRC/packaging-26.3"
  mark_done "$name"
}

# ------------------------------------------------------------
# 8.57. Wheel-0.48.0  (wheel)
# ------------------------------------------------------------
step_wheel() {
  local name=wheel pkg=wheel-0.48.0
  echo; echo "========== 8.57. Wheel-0.48.0 (wheel) =========="
  clean_dir "$SRC/wheel-0.48.0"; need_tar "wheel-0.48.0.tar.gz"; tar -xf "$SRC/wheel-0.48.0.tar.gz" -C "$SRC"
  (
    cd "$SRC/wheel-0.48.0"
    cat > /tmp/ch08-build-wheel.sh <<'__CH08_SCRIPT_WHEEL_END__'
pip3 wheel -w dist --no-cache-dir --no-build-isolation --no-deps $PWD

pip3 install --no-index --find-links dist wheel

__CH08_SCRIPT_WHEEL_END__
    run_script "$name" /tmp/ch08-build-wheel.sh
    rm -f /tmp/ch08-build-wheel.sh
  )
  clean_dir "$SRC/wheel-0.48.0"
  mark_done "$name"
}

# ------------------------------------------------------------
# 8.58. Setuptools-84.0.0  (setuptools)
# ------------------------------------------------------------
step_setuptools() {
  local name=setuptools pkg=setuptools-84.0.0
  echo; echo "========== 8.58. Setuptools-84.0.0 (setuptools) =========="
  clean_dir "$SRC/setuptools-84.0.0"; need_tar "setuptools-84.0.0.tar.gz"; tar -xf "$SRC/setuptools-84.0.0.tar.gz" -C "$SRC"
  (
    cd "$SRC/setuptools-84.0.0"
    cat > /tmp/ch08-build-setuptools.sh <<'__CH08_SCRIPT_SETUPTOOLS_END__'
pip3 wheel -w dist --no-cache-dir --no-build-isolation --no-deps $PWD

pip3 install --no-index --find-links dist setuptools

__CH08_SCRIPT_SETUPTOOLS_END__
    run_script "$name" /tmp/ch08-build-setuptools.sh
    rm -f /tmp/ch08-build-setuptools.sh
  )
  clean_dir "$SRC/setuptools-84.0.0"
  mark_done "$name"
}

# ------------------------------------------------------------
# 8.59. Meson-1.12.0  (meson)
# ------------------------------------------------------------
step_meson() {
  local name=meson pkg=meson-1.12.0
  echo; echo "========== 8.59. Meson-1.12.0 (meson) =========="
  clean_dir "$SRC/meson-1.12.0"; need_tar "meson-1.12.0.tar.gz"; tar -xf "$SRC/meson-1.12.0.tar.gz" -C "$SRC"
  (
    cd "$SRC/meson-1.12.0"
    cat > /tmp/ch08-build-meson.sh <<'__CH08_SCRIPT_MESON_END__'
pip3 wheel -w dist --no-cache-dir --no-build-isolation --no-deps $PWD

pip3 install --no-index --find-links dist meson
install -vDm644 data/shell-completions/bash/meson /usr/share/bash-completion/completions/meson
install -vDm644 data/shell-completions/zsh/_meson /usr/share/zsh/site-functions/_meson

__CH08_SCRIPT_MESON_END__
    run_script "$name" /tmp/ch08-build-meson.sh
    rm -f /tmp/ch08-build-meson.sh
  )
  clean_dir "$SRC/meson-1.12.0"
  mark_done "$name"
}

# ------------------------------------------------------------
# 8.60. Kmod-34.2  (kmod)
# ------------------------------------------------------------
step_kmod() {
  local name=kmod pkg=kmod-34.2
  echo; echo "========== 8.60. Kmod-34.2 (kmod) =========="
  clean_dir "$SRC/kmod-34.2"; need_tar "kmod-34.2.tar.xz"; tar -xf "$SRC/kmod-34.2.tar.xz" -C "$SRC"
  (
    cd "$SRC/kmod-34.2"
    cat > /tmp/ch08-build-kmod.sh <<'__CH08_SCRIPT_KMOD_END__'
mkdir -p build
cd       build

meson setup --prefix=/usr ..    \
            --buildtype=release \
            -D manpages=false

ninja

ninja install

__CH08_SCRIPT_KMOD_END__
    run_script "$name" /tmp/ch08-build-kmod.sh
    rm -f /tmp/ch08-build-kmod.sh
  )
  clean_dir "$SRC/kmod-34.2"
  mark_done "$name"
}

# ------------------------------------------------------------
# 8.61. Coreutils-9.11  (coreutils)
# ------------------------------------------------------------
step_coreutils() {
  local name=coreutils pkg=coreutils-9.11
  echo; echo "========== 8.61. Coreutils-9.11 (coreutils) =========="
  clean_dir "$SRC/coreutils-9.11"; need_tar "coreutils-9.11.tar.xz"; tar -xf "$SRC/coreutils-9.11.tar.xz" -C "$SRC"
  (
    cd "$SRC/coreutils-9.11"
    cat > /tmp/ch08-build-coreutils.sh <<'__CH08_SCRIPT_COREUTILS_END__'
patch -Np1 -i ../coreutils-9.11-i18n-1.patch

autoreconf -fv
automake -af
FORCE_UNSAFE_CONFIGURE=1 ./configure \
            --prefix=/usr

make

make install

mv -v /usr/bin/chroot /usr/sbin
mv -v /usr/share/man/man1/chroot.1 /usr/share/man/man8/chroot.8
sed -i 's/"1"/"8"/' /usr/share/man/man8/chroot.8

__CH08_SCRIPT_COREUTILS_END__
    run_script "$name" /tmp/ch08-build-coreutils.sh
    rm -f /tmp/ch08-build-coreutils.sh
  )
  clean_dir "$SRC/coreutils-9.11"
  mark_done "$name"
}

# ------------------------------------------------------------
# 8.62. Diffutils-3.12  (diffutils)
# ------------------------------------------------------------
step_diffutils() {
  local name=diffutils pkg=diffutils-3.12
  echo; echo "========== 8.62. Diffutils-3.12 (diffutils) =========="
  clean_dir "$SRC/diffutils-3.12"; need_tar "diffutils-3.12.tar.xz"; tar -xf "$SRC/diffutils-3.12.tar.xz" -C "$SRC"
  (
    cd "$SRC/diffutils-3.12"
    cat > /tmp/ch08-build-diffutils.sh <<'__CH08_SCRIPT_DIFFUTILS_END__'
./configure --prefix=/usr

make

make install

__CH08_SCRIPT_DIFFUTILS_END__
    run_script "$name" /tmp/ch08-build-diffutils.sh
    rm -f /tmp/ch08-build-diffutils.sh
  )
  clean_dir "$SRC/diffutils-3.12"
  mark_done "$name"
}

# ------------------------------------------------------------
# 8.63. Findutils-4.11.0  (findutils)
# ------------------------------------------------------------
step_findutils() {
  local name=findutils pkg=findutils-4.11.0
  echo; echo "========== 8.63. Findutils-4.11.0 (findutils) =========="
  clean_dir "$SRC/findutils-4.11.0"; need_tar "findutils-4.11.0.tar.xz"; tar -xf "$SRC/findutils-4.11.0.tar.xz" -C "$SRC"
  (
    cd "$SRC/findutils-4.11.0"
    cat > /tmp/ch08-build-findutils.sh <<'__CH08_SCRIPT_FINDUTILS_END__'
./configure --prefix=/usr --localstatedir=/var/lib/locate

make

make install

__CH08_SCRIPT_FINDUTILS_END__
    run_script "$name" /tmp/ch08-build-findutils.sh
    rm -f /tmp/ch08-build-findutils.sh
  )
  clean_dir "$SRC/findutils-4.11.0"
  mark_done "$name"
}

# ------------------------------------------------------------
# 8.64. Groff-1.24.1  (groff)
# ------------------------------------------------------------
step_groff() {
  local name=groff pkg=groff-1.24.1
  echo; echo "========== 8.64. Groff-1.24.1 (groff) =========="
  clean_dir "$SRC/groff-1.24.1"; need_tar "groff-1.24.1.tar.gz"; tar -xf "$SRC/groff-1.24.1.tar.gz" -C "$SRC"
  (
    cd "$SRC/groff-1.24.1"
    cat > /tmp/ch08-build-groff.sh <<'__CH08_SCRIPT_GROFF_END__'
PAGE=A4 ./configure --prefix=/usr

make -j1

make install

__CH08_SCRIPT_GROFF_END__
    run_script "$name" /tmp/ch08-build-groff.sh
    rm -f /tmp/ch08-build-groff.sh
  )
  clean_dir "$SRC/groff-1.24.1"
  mark_done "$name"
}

# ------------------------------------------------------------
# 8.65. GRUB-2.14  (grub)
# ------------------------------------------------------------
step_grub() {
  local name=grub pkg=grub-2.14
  echo; echo "========== 8.65. GRUB-2.14 (grub) =========="
  clean_dir "$SRC/grub-2.14"; need_tar "grub-2.14.tar.xz"; tar -xf "$SRC/grub-2.14.tar.xz" -C "$SRC"
  (
    cd "$SRC/grub-2.14"
    cat > /tmp/ch08-build-grub.sh <<'__CH08_SCRIPT_GRUB_END__'
unset {C,CPP,CXX,LD}FLAGS

sed 's/--image-base/--nonexist-linker-option/' -i configure

./configure --prefix=/usr     \
            --sysconfdir=/etc \
            --disable-efiemu  \
            --disable-werror

make

make install

make clean

./configure --prefix=/usr       \
            --sysconfdir=/etc   \
            --target=x86_64     \
            --with-platform=efi \
            --disable-efiemu    \
            --disable-werror

make

make install

__CH08_SCRIPT_GRUB_END__
    run_script "$name" /tmp/ch08-build-grub.sh
    rm -f /tmp/ch08-build-grub.sh
  )
  clean_dir "$SRC/grub-2.14"
  mark_done "$name"
}

# ------------------------------------------------------------
# 8.66. Gzip-1.14  (gzip)
# ------------------------------------------------------------
step_gzip() {
  local name=gzip pkg=gzip-1.14
  echo; echo "========== 8.66. Gzip-1.14 (gzip) =========="
  clean_dir "$SRC/gzip-1.14"; need_tar "gzip-1.14.tar.xz"; tar -xf "$SRC/gzip-1.14.tar.xz" -C "$SRC"
  (
    cd "$SRC/gzip-1.14"
    cat > /tmp/ch08-build-gzip.sh <<'__CH08_SCRIPT_GZIP_END__'
./configure --prefix=/usr

make

make install

__CH08_SCRIPT_GZIP_END__
    run_script "$name" /tmp/ch08-build-gzip.sh
    rm -f /tmp/ch08-build-gzip.sh
  )
  clean_dir "$SRC/gzip-1.14"
  mark_done "$name"
}

# ------------------------------------------------------------
# 8.67. IPRoute2-7.1.0  (iproute2)
# ------------------------------------------------------------
step_iproute2() {
  local name=iproute2 pkg=iproute2-7.1.0
  echo; echo "========== 8.67. IPRoute2-7.1.0 (iproute2) =========="
  clean_dir "$SRC/iproute2-7.1.0"; need_tar "iproute2-7.1.0.tar.xz"; tar -xf "$SRC/iproute2-7.1.0.tar.xz" -C "$SRC"
  (
    cd "$SRC/iproute2-7.1.0"
    cat > /tmp/ch08-build-iproute2.sh <<'__CH08_SCRIPT_IPROUTE2_END__'
sed -i /ARPD/d Makefile
rm -fv man/man8/arpd.8

make NETNS_RUN_DIR=/run/netns

make SBINDIR=/usr/sbin install

install -vDm644 COPYING README* -t /usr/share/doc/iproute2-7.1.0

__CH08_SCRIPT_IPROUTE2_END__
    run_script "$name" /tmp/ch08-build-iproute2.sh
    rm -f /tmp/ch08-build-iproute2.sh
  )
  clean_dir "$SRC/iproute2-7.1.0"
  mark_done "$name"
}

# ------------------------------------------------------------
# 8.68. Kbd-2.10.0  (kbd)
# ------------------------------------------------------------
step_kbd() {
  local name=kbd pkg=kbd-2.10.0
  echo; echo "========== 8.68. Kbd-2.10.0 (kbd) =========="
  clean_dir "$SRC/kbd-2.10.0"; need_tar "kbd-2.10.0.tar.xz"; tar -xf "$SRC/kbd-2.10.0.tar.xz" -C "$SRC"
  (
    cd "$SRC/kbd-2.10.0"
    cat > /tmp/ch08-build-kbd.sh <<'__CH08_SCRIPT_KBD_END__'
patch -Np1 -i ../kbd-2.10.0-backspace-1.patch

sed -i '/RESIZECONS_PROGS=/s/yes/no/' configure
sed -i 's/resizecons.8 //' docs/man/man8/Makefile.in

./configure --prefix=/usr --disable-vlock

make

make install

cp -R -v docs/doc -T /usr/share/doc/kbd-2.10.0

__CH08_SCRIPT_KBD_END__
    run_script "$name" /tmp/ch08-build-kbd.sh
    rm -f /tmp/ch08-build-kbd.sh
  )
  clean_dir "$SRC/kbd-2.10.0"
  mark_done "$name"
}

# ------------------------------------------------------------
# 8.69. Libpipeline-1.5.8  (libpipeline)
# ------------------------------------------------------------
step_libpipeline() {
  local name=libpipeline pkg=libpipeline-1.5.8
  echo; echo "========== 8.69. Libpipeline-1.5.8 (libpipeline) =========="
  clean_dir "$SRC/libpipeline-1.5.8"; need_tar "libpipeline-1.5.8.tar.gz"; tar -xf "$SRC/libpipeline-1.5.8.tar.gz" -C "$SRC"
  (
    cd "$SRC/libpipeline-1.5.8"
    cat > /tmp/ch08-build-libpipeline.sh <<'__CH08_SCRIPT_LIBPIPELINE_END__'
./configure --prefix=/usr

make

make install

__CH08_SCRIPT_LIBPIPELINE_END__
    run_script "$name" /tmp/ch08-build-libpipeline.sh
    rm -f /tmp/ch08-build-libpipeline.sh
  )
  clean_dir "$SRC/libpipeline-1.5.8"
  mark_done "$name"
}

# ------------------------------------------------------------
# 8.70. Make-4.4.1  (make)
# ------------------------------------------------------------
step_make() {
  local name=make pkg=make-4.4.1
  echo; echo "========== 8.70. Make-4.4.1 (make) =========="
  clean_dir "$SRC/make-4.4.1"; need_tar "make-4.4.1.tar.gz"; tar -xf "$SRC/make-4.4.1.tar.gz" -C "$SRC"
  (
    cd "$SRC/make-4.4.1"
    cat > /tmp/ch08-build-make.sh <<'__CH08_SCRIPT_MAKE_END__'
./configure --prefix=/usr

make

make install

__CH08_SCRIPT_MAKE_END__
    run_script "$name" /tmp/ch08-build-make.sh
    rm -f /tmp/ch08-build-make.sh
  )
  clean_dir "$SRC/make-4.4.1"
  mark_done "$name"
}

# ------------------------------------------------------------
# 8.71. Patch-2.8  (patch)
# ------------------------------------------------------------
step_patch() {
  local name=patch pkg=patch-2.8
  echo; echo "========== 8.71. Patch-2.8 (patch) =========="
  clean_dir "$SRC/patch-2.8"; need_tar "patch-2.8.tar.xz"; tar -xf "$SRC/patch-2.8.tar.xz" -C "$SRC"
  (
    cd "$SRC/patch-2.8"
    cat > /tmp/ch08-build-patch.sh <<'__CH08_SCRIPT_PATCH_END__'
./configure --prefix=/usr

make

make install

__CH08_SCRIPT_PATCH_END__
    run_script "$name" /tmp/ch08-build-patch.sh
    rm -f /tmp/ch08-build-patch.sh
  )
  clean_dir "$SRC/patch-2.8"
  mark_done "$name"
}

# ------------------------------------------------------------
# 8.72. Tar-1.35  (tar)
# ------------------------------------------------------------
step_tar() {
  local name=tar pkg=tar-1.35
  echo; echo "========== 8.72. Tar-1.35 (tar) =========="
  clean_dir "$SRC/tar-1.35"; need_tar "tar-1.35.tar.xz"; tar -xf "$SRC/tar-1.35.tar.xz" -C "$SRC"
  (
    cd "$SRC/tar-1.35"
    cat > /tmp/ch08-build-tar.sh <<'__CH08_SCRIPT_TAR_END__'
patch -Np1 -i ../tar-1.35-acl_fix-1.patch

FORCE_UNSAFE_CONFIGURE=1  \
./configure --prefix=/usr

make

make install
make -C doc install-html docdir=/usr/share/doc/tar-1.35

__CH08_SCRIPT_TAR_END__
    run_script "$name" /tmp/ch08-build-tar.sh
    rm -f /tmp/ch08-build-tar.sh
  )
  clean_dir "$SRC/tar-1.35"
  mark_done "$name"
}

# ------------------------------------------------------------
# 8.73. Texinfo-7.3  (texinfo)
# ------------------------------------------------------------
step_texinfo() {
  local name=texinfo pkg=texinfo-7.3
  echo; echo "========== 8.73. Texinfo-7.3 (texinfo) =========="
  clean_dir "$SRC/texinfo-7.3"; need_tar "texinfo-7.3.tar.xz"; tar -xf "$SRC/texinfo-7.3.tar.xz" -C "$SRC"
  (
    cd "$SRC/texinfo-7.3"
    cat > /tmp/ch08-build-texinfo.sh <<'__CH08_SCRIPT_TEXINFO_END__'
./configure --prefix=/usr

make

make install

make TEXMF=/usr/share/texmf install-tex

pushd /usr/share/info
  rm -v dir
  for f in *
    do install-info $f dir 2>/dev/null || true
  done
popd

__CH08_SCRIPT_TEXINFO_END__
    run_script "$name" /tmp/ch08-build-texinfo.sh
    rm -f /tmp/ch08-build-texinfo.sh
  )
  clean_dir "$SRC/texinfo-7.3"
  mark_done "$name"
}

# ------------------------------------------------------------
# 8.74. Vim-9.2.1025  (vim)
# ------------------------------------------------------------
step_vim() {
  local name=vim pkg=vim-9.2.1025
  echo; echo "========== 8.74. Vim-9.2.1025 (vim) =========="
  clean_dir "$SRC/vim-9.2.1025"; need_tar "vim-9.2.1025.tar.gz"; tar -xf "$SRC/vim-9.2.1025.tar.gz" -C "$SRC"
  (
    cd "$SRC/vim-9.2.1025"
    cat > /tmp/ch08-build-vim.sh <<'__CH08_SCRIPT_VIM_END__'
echo '#define SYS_VIMRC_FILE "/etc/vimrc"' >> src/feature.h

./configure --prefix=/usr

make

make install

ln -sv vim /usr/bin/vi
for L in  /usr/share/man/{,*/}man1/vim.1; do
    ln -sv vim.1 $(dirname $L)/vi.1
done

ln -sv ../vim/vim92/doc /usr/share/doc/vim-9.2.1025

cat > /etc/vimrc << "EOF"
" Begin /etc/vimrc

" Ensure defaults are set before customizing settings, not after
source $VIMRUNTIME/defaults.vim
let skip_defaults_vim=1

set nocompatible
set backspace=2
set mouse=
syntax on
if (&term == "xterm") || (&term == "putty")
  set background=dark
endif

" End /etc/vimrc
EOF

__CH08_SCRIPT_VIM_END__
    run_script "$name" /tmp/ch08-build-vim.sh
    rm -f /tmp/ch08-build-vim.sh
  )
  clean_dir "$SRC/vim-9.2.1025"
  mark_done "$name"
}

# ------------------------------------------------------------
# 8.75. MarkupSafe-3.0.3  (markupsafe)
# ------------------------------------------------------------
step_markupsafe() {
  local name=markupsafe pkg=markupsafe-3.0.3
  echo; echo "========== 8.75. MarkupSafe-3.0.3 (markupsafe) =========="
  clean_dir "$SRC/markupsafe-3.0.3"; need_tar "markupsafe-3.0.3.tar.gz"; tar -xf "$SRC/markupsafe-3.0.3.tar.gz" -C "$SRC"
  (
    cd "$SRC/markupsafe-3.0.3"
    cat > /tmp/ch08-build-markupsafe.sh <<'__CH08_SCRIPT_MARKUPSAFE_END__'
pip3 wheel -w dist --no-cache-dir --no-build-isolation --no-deps $PWD

pip3 install --no-index --find-links dist Markupsafe

__CH08_SCRIPT_MARKUPSAFE_END__
    run_script "$name" /tmp/ch08-build-markupsafe.sh
    rm -f /tmp/ch08-build-markupsafe.sh
  )
  clean_dir "$SRC/markupsafe-3.0.3"
  mark_done "$name"
}

# ------------------------------------------------------------
# 8.76. Jinja2-3.1.6  (jinja2)
# ------------------------------------------------------------
step_jinja2() {
  local name=jinja2 pkg=jinja2-3.1.6
  echo; echo "========== 8.76. Jinja2-3.1.6 (jinja2) =========="
  clean_dir "$SRC/jinja2-3.1.6"; need_tar "jinja2-3.1.6.tar.gz"; tar -xf "$SRC/jinja2-3.1.6.tar.gz" -C "$SRC"
  (
    cd "$SRC/jinja2-3.1.6"
    cat > /tmp/ch08-build-jinja2.sh <<'__CH08_SCRIPT_JINJA2_END__'
pip3 wheel -w dist --no-cache-dir --no-build-isolation --no-deps $PWD

pip3 install --no-index --find-links dist Jinja2

__CH08_SCRIPT_JINJA2_END__
    run_script "$name" /tmp/ch08-build-jinja2.sh
    rm -f /tmp/ch08-build-jinja2.sh
  )
  clean_dir "$SRC/jinja2-3.1.6"
  mark_done "$name"
}

# ------------------------------------------------------------
# 8.77. Systemd-261.2  (systemd)
# ------------------------------------------------------------
step_systemd() {
  local name=systemd pkg=systemd-261.2
  echo; echo "========== 8.77. Systemd-261.2 (systemd) =========="
  clean_dir "$SRC/systemd-261.2"; need_tar "systemd-261.2.tar.gz"; tar -xf "$SRC/systemd-261.2.tar.gz" -C "$SRC"
  (
    cd "$SRC/systemd-261.2"
    cat > /tmp/ch08-build-systemd.sh <<'__CH08_SCRIPT_SYSTEMD_END__'
sed -e 's/GROUP="render"/GROUP="video"/' \
    -e 's/GROUP="sgx", //'               \
    -i rules.d/50-udev-default.rules.in

mkdir -p build
cd       build

meson setup ..                \
      --prefix=/usr           \
      --buildtype=release     \
      -D default-dnssec=no    \
      -D firstboot=false      \
      -D install-tests=false  \
      -D ldconfig=false       \
      -D sysusers=false       \
      -D rpmmacrosdir=no      \
      -D homed=disabled       \
      -D man=disabled         \
      -D mode=release         \
      -D pamconfdir=no        \
      -D dev-kvm-mode=0660    \
      -D nobody-group=nogroup \
      -D sysupdate=disabled   \
      -D ukify=disabled       \
      -D docdir=/usr/share/doc/systemd-261.2

ninja

echo 'NAME="Linux From Scratch"' > /etc/os-release
ninja install

tar -xf ../../systemd-man-pages-261.2.tar.xz \
    --no-same-owner --strip-components=1     \
    -C /usr/share/man

systemd-machine-id-setup

systemctl preset-all

__CH08_SCRIPT_SYSTEMD_END__
    run_script "$name" /tmp/ch08-build-systemd.sh
    rm -f /tmp/ch08-build-systemd.sh
  )
  clean_dir "$SRC/systemd-261.2"
  mark_done "$name"
}

# ------------------------------------------------------------
# 8.78. D-Bus-1.16.2  (dbus)
# ------------------------------------------------------------
step_dbus() {
  local name=dbus pkg=dbus-1.16.2
  echo; echo "========== 8.78. D-Bus-1.16.2 (dbus) =========="
  clean_dir "$SRC/dbus-1.16.2"; need_tar "dbus-1.16.2.tar.xz"; tar -xf "$SRC/dbus-1.16.2.tar.xz" -C "$SRC"
  (
    cd "$SRC/dbus-1.16.2"
    cat > /tmp/ch08-build-dbus.sh <<'__CH08_SCRIPT_DBUS_END__'
mkdir build
cd    build

meson setup --prefix=/usr --buildtype=release --wrap-mode=nofallback ..

ninja

ninja install

ln -sfv /etc/machine-id /var/lib/dbus

__CH08_SCRIPT_DBUS_END__
    run_script "$name" /tmp/ch08-build-dbus.sh
    rm -f /tmp/ch08-build-dbus.sh
  )
  clean_dir "$SRC/dbus-1.16.2"
  mark_done "$name"
}

# ------------------------------------------------------------
# 8.79. Man-DB-2.13.1  (man-db)
# ------------------------------------------------------------
step_man_db() {
  local name=man-db pkg=man-db-2.13.1
  echo; echo "========== 8.79. Man-DB-2.13.1 (man-db) =========="
  clean_dir "$SRC/man-db-2.13.1"; need_tar "man-db-2.13.1.tar.xz"; tar -xf "$SRC/man-db-2.13.1.tar.xz" -C "$SRC"
  (
    cd "$SRC/man-db-2.13.1"
    cat > /tmp/ch08-build-man-db.sh <<'__CH08_SCRIPT_MAN_DB_END__'
./configure --prefix=/usr                         \
            --docdir=/usr/share/doc/man-db-2.13.1 \
            --sysconfdir=/etc                     \
            --disable-setuid                      \
            --enable-cache-owner=bin              \
            --with-browser=/usr/bin/lynx          \
            --with-vgrind=/usr/bin/vgrind         \
            --with-grap=/usr/bin/grap

make

make install

__CH08_SCRIPT_MAN_DB_END__
    run_script "$name" /tmp/ch08-build-man-db.sh
    rm -f /tmp/ch08-build-man-db.sh
  )
  clean_dir "$SRC/man-db-2.13.1"
  mark_done "$name"
}

# ------------------------------------------------------------
# 8.80. Procps-ng-4.0.7  (procps-ng)
# ------------------------------------------------------------
step_procps_ng() {
  local name=procps-ng pkg=procps-ng-4.0.7
  echo; echo "========== 8.80. Procps-ng-4.0.7 (procps-ng) =========="
  clean_dir "$SRC/procps-ng-4.0.7"; need_tar "procps-ng-4.0.7.tar.xz"; tar -xf "$SRC/procps-ng-4.0.7.tar.xz" -C "$SRC"
  (
    cd "$SRC/procps-ng-4.0.7"
    cat > /tmp/ch08-build-procps-ng.sh <<'__CH08_SCRIPT_PROCPS_NG_END__'
./configure --prefix=/usr                           \
            --docdir=/usr/share/doc/procps-ng-4.0.7 \
            --disable-static                        \
            --disable-kill                          \
            --enable-watch8bit                      \
            --with-systemd

make

make install

__CH08_SCRIPT_PROCPS_NG_END__
    run_script "$name" /tmp/ch08-build-procps-ng.sh
    rm -f /tmp/ch08-build-procps-ng.sh
  )
  clean_dir "$SRC/procps-ng-4.0.7"
  mark_done "$name"
}

# ------------------------------------------------------------
# 8.81. Util-linux-2.42.2  (util-linux)
# ------------------------------------------------------------
step_util_linux() {
  local name=util-linux pkg=util-linux-2.42.2
  echo; echo "========== 8.81. Util-linux-2.42.2 (util-linux) =========="
  clean_dir "$SRC/util-linux-2.42.2"; need_tar "util-linux-2.42.2.tar.xz"; tar -xf "$SRC/util-linux-2.42.2.tar.xz" -C "$SRC"
  (
    cd "$SRC/util-linux-2.42.2"
    cat > /tmp/ch08-build-util-linux.sh <<'__CH08_SCRIPT_UTIL_LINUX_END__'
./configure --bindir=/usr/bin     \
            --libdir=/usr/lib     \
            --runstatedir=/run    \
            --sbindir=/usr/sbin   \
            --disable-chfn-chsh   \
            --disable-login       \
            --disable-nologin     \
            --disable-su          \
            --disable-setpriv     \
            --disable-runuser     \
            --disable-pylibmount  \
            --disable-liblastlog2 \
            --disable-static      \
            --without-python      \
            ADJTIME_PATH=/var/lib/hwclock/adjtime \
            --docdir=/usr/share/doc/util-linux-2.42.2

make

make install

__CH08_SCRIPT_UTIL_LINUX_END__
    run_script "$name" /tmp/ch08-build-util-linux.sh
    rm -f /tmp/ch08-build-util-linux.sh
  )
  clean_dir "$SRC/util-linux-2.42.2"
  mark_done "$name"
}

# ------------------------------------------------------------
# 8.82. E2fsprogs-1.47.4  (e2fsprogs)
# ------------------------------------------------------------
step_e2fsprogs() {
  local name=e2fsprogs pkg=e2fsprogs-1.47.4
  echo; echo "========== 8.82. E2fsprogs-1.47.4 (e2fsprogs) =========="
  clean_dir "$SRC/e2fsprogs-1.47.4"; need_tar "e2fsprogs-1.47.4.tar.gz"; tar -xf "$SRC/e2fsprogs-1.47.4.tar.gz" -C "$SRC"
  (
    cd "$SRC/e2fsprogs-1.47.4"
    cat > /tmp/ch08-build-e2fsprogs.sh <<'__CH08_SCRIPT_E2FSPROGS_END__'
mkdir -v build
cd       build

../configure --prefix=/usr       \
             --sysconfdir=/etc   \
             --enable-elf-shlibs \
             --disable-libblkid  \
             --disable-libuuid   \
             --disable-uuidd     \
             --disable-fsck

make

make install

rm -fv /usr/lib/{libcom_err,libe2p,libext2fs,libss}.a

gunzip -v /usr/share/info/libext2fs.info.gz
install-info --dir-file=/usr/share/info/dir /usr/share/info/libext2fs.info

makeinfo -o      doc/com_err.info ../lib/et/com_err.texinfo
install -v -m644 doc/com_err.info /usr/share/info
install-info --dir-file=/usr/share/info/dir /usr/share/info/com_err.info

sed 's/metadata_csum_seed,//' -i /etc/mke2fs.conf

__CH08_SCRIPT_E2FSPROGS_END__
    run_script "$name" /tmp/ch08-build-e2fsprogs.sh
    rm -f /tmp/ch08-build-e2fsprogs.sh
  )
  clean_dir "$SRC/e2fsprogs-1.47.4"
  mark_done "$name"
}

# ------------------------------------------------------------
# 8.84 Stripping（可选，默认不跑：sudo bash scripts/40-ch08.sh stripping）
# ------------------------------------------------------------
step_stripping() {
  local name=stripping
  echo; echo "========== 8.84 Stripping（可选，剥离调试符号） =========="
  cat > /tmp/ch08-build-stripping.sh <<'__CH08_SCRIPT_STRIPPING_END__'
save_usrlib="$(cd /usr/lib; ls ld-linux*[^g])
             libc.so.6
             libthread_db.so.1
             libquadmath.so.0.0.0
             libstdc++.so.6.0.36
             libitm.so.1.0.0
             libatomic.so.1.2.0"

cd /usr/lib

for LIB in $save_usrlib; do
    objcopy --only-keep-debug --compress-debug-sections=zstd $LIB $LIB.dbg
    cp $LIB /tmp/$LIB
    strip --strip-unneeded /tmp/$LIB
    objcopy --add-gnu-debuglink=$LIB.dbg /tmp/$LIB
    install -vm755 /tmp/$LIB /usr/lib
    rm /tmp/$LIB
done

online_usrbin="bash find strip"
online_usrlib="libbfd-2.47.20260726.so
               libsframe.so.3.0.0
               libhistory.so.8.3
               libncursesw.so.6.6
               libm.so.6
               libreadline.so.8.3
               libz.so.1.3.2
               libzstd.so.1.5.7
               $(cd /usr/lib; find libnss*.so* -type f)"

for BIN in $online_usrbin; do
    cp /usr/bin/$BIN /tmp/$BIN
    strip --strip-unneeded /tmp/$BIN
    install -vm755 /tmp/$BIN /usr/bin
    rm /tmp/$BIN
done

for LIB in $online_usrlib; do
    cp /usr/lib/$LIB /tmp/$LIB
    strip --strip-unneeded /tmp/$LIB
    install -vm755 /tmp/$LIB /usr/lib
    rm /tmp/$LIB
done

for i in $(find /usr/lib -type f -name \*.so* ! -name \*dbg) \
         $(find /usr/lib -type f -name \*.a)                 \
         $(find /usr/{bin,sbin,libexec} -type f); do
    case "$online_usrbin $online_usrlib $save_usrlib" in
        *$(basename $i)* )
            ;;
        * ) strip --strip-unneeded $i
            ;;
    esac
done

unset BIN LIB save_usrlib online_usrbin online_usrlib

__CH08_SCRIPT_STRIPPING_END__
  ( cd / && run_script "$name" /tmp/ch08-build-stripping.sh )
  rm -f /tmp/ch08-build-stripping.sh
  mark_done "$name"
}

# ------------------------------------------------------------
# 8.85 Cleaning Up
# ------------------------------------------------------------
step_cleanup() {
  local name=cleanup
  echo; echo "========== 8.85 Cleaning Up =========="
  cat > /tmp/ch08-build-cleanup.sh <<'__CH08_SCRIPT_CLEANUP_END__'
rm -rf /tmp/{*,.*}

find /usr/lib /usr/libexec -name \*.la -delete

find /usr -depth -name $(uname -m)-lfs-linux-gnu\* | xargs rm -rf

userdel -r tester

__CH08_SCRIPT_CLEANUP_END__
  ( cd / && run_script "$name" /tmp/ch08-build-cleanup.sh )
  rm -f /tmp/ch08-build-cleanup.sh
  mark_done "$name"
  echo; echo "== 阶段 4 产物 =="
  for c in gcc cc ld bash sh make perl python3 systemctl vim tar xz shadow passwd mount openssl sshd inetd; do
    printf "  %-10s " "$c"; command -v "$c" >/dev/null 2>&1 && command -v "$c" || echo "(未装或按书禁用)"
  done
  ls -ld /tools 2>/dev/null && echo "  警告: /tools 仍存在" || echo "  /tools 已清理"
}

# ============================================================
# 入口
# ============================================================
ALL_STEPS=(man-pages iana-etc glibc zlib bzip2 xz lz4 zstd file readline pcre2 m4 bc flex tcl expect dejagnu ninja pkgconf binutils gmp mpfr mpc attr acl libcap libxcrypt shadow gawk gcc ncurses sed psmisc gettext bison grep bash libtool gdbm gperf expat inetutils less perl autoconf automake openssl libelf libffi sqlite mpdecimal python flit-core packaging wheel setuptools meson kmod coreutils diffutils findutils groff grub gzip iproute2 kbd libpipeline make patch tar texinfo vim markupsafe jinja2 systemd dbus man-db procps-ng util-linux e2fsprogs cleanup)
OPTIONAL_STEPS=(stripping)
if [ "$#" -eq 0 ]; then
  steps=("${ALL_STEPS[@]}")
else
  steps=("$@")
fi
for s in "${steps[@]}"; do
  case "$s" in
    man-pages|iana-etc|glibc|zlib|bzip2|xz|lz4|zstd|file|readline|pcre2|m4|bc|flex|tcl|expect|dejagnu|ninja|pkgconf|binutils|gmp|mpfr|mpc|attr|acl|libcap|libxcrypt|shadow|gawk|gcc|ncurses|sed|psmisc|gettext|bison|grep|bash|libtool|gdbm|gperf|expat|inetutils|less|perl|autoconf|automake|openssl|libelf|libffi|sqlite|mpdecimal|python|flit-core|packaging|wheel|setuptools|meson|kmod|coreutils|diffutils|findutils|groff|grub|gzip|iproute2|kbd|libpipeline|make|patch|tar|texinfo|vim|markupsafe|jinja2|systemd|dbus|man-db|procps-ng|util-linux|e2fsprogs|cleanup|stripping) ;;
    *) echo "ERROR: 未知步骤 '$s'（可选：${ALL_STEPS[*]} stripping）" >&2; exit 2 ;;
  esac
done

echo "CHROOT: PATH=$PATH  JOBS=$JOBS  FORCE=$FORCE  共 ${#steps[@]} 步"
for s in "${steps[@]}"; do
  if is_done "$s"; then
    echo "-- 跳过 $s（已完成；要重跑用 FORCE=1）"
    continue
  fi
  t0=$SECONDS
  "step_${s//-/_}"
  echo "-- $s 完成，用时 $((SECONDS - t0)) 秒"
done
