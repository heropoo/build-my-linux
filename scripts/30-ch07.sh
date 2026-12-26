#!/usr/bin/env bash
# 阶段 3：LFS 13.1 第 7 章「进入 chroot 并构建其余临时工具」（7.2 ~ 7.15）
#   宿主机(root)：改属主 -> 挂载虚拟文件系统 -> 进入 chroot
#   chroot 内(root)：建目录 -> 建 /etc 基础文件 -> gettext/bison/perl/zlib/mpdecimal/python/texinfo/util-linux
#                    -> 清理文档与 .la 与 /tools
#   宿主机(root)：卸载虚拟文件系统 -> 备份临时系统快照到 snapshots/
#
# 用法：
#   sudo bash scripts/30-ch07.sh                     # 全流程
#   sudo bash scripts/30-ch07.sh python              # 只跑某一步（dirs|files|gettext|bison|perl|zlib|mpdecimal|python|texinfo|util-linux|cleanup）
#   FORCE=1 sudo -E bash scripts/30-ch07.sh zlib     # 强制重跑
#   SKIP_BACKUP=1 sudo -E bash scripts/30-ch07.sh    # 不做 7.15.2 的 tar.xz 快照备份
#
# 每步日志：/mnt/lfs/logs/ch07-<step>.log，结束后拷回项目 logs/
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
LFS="${LFS:-/mnt/lfs}"
SELF="$(basename "$0")"

# ============================================================
# 宿主机侧（root）：7.2 属主、7.3 挂载、进入 chroot、收尾/备份
# ============================================================
if [ "${CHROOTED:-0}" != "1" ]; then
  [ "${EUID:-$(id -u)}" -eq 0 ] || { echo "ERROR: 请用 root 运行: sudo bash $0" >&2; exit 1; }
  [ -x "$LFS/usr/bin/gcc" ] && [ -x "$LFS/usr/bin/bash" ] || {
    echo "ERROR: 阶段 2（第 6 章）尚未完成：$LFS/usr/bin/gcc 或 bash 不存在" >&2; exit 1; }
  [ -f "$ROOT/scripts/lib-chroot.sh" ] || { echo "ERROR: 缺少 scripts/lib-chroot.sh" >&2; exit 1; }

  . "$ROOT/scripts/lib-chroot.sh"

  # 进入前记录是否已有挂载：有则结束后保留现状，不擅自卸载/备份
  PRE_MOUNTED=0
  if chroot_pre_mounted; then PRE_MOUNTED=1; fi

  mkdir -p "$LFS/scripts"
  install -m 0755 "$ROOT/scripts/$SELF" "$LFS/scripts/$SELF"
  install -m 0755 "$ROOT/scripts/lib-chroot.sh" "$LFS/scripts/lib-chroot.sh"

  echo "== 7.2 改变 $LFS 属主：lfs -> root =="
  chown --from lfs -R root:root "$LFS"/{usr,var,etc,tools}
  case "$(uname -m)" in
    x86_64) chown --from lfs -R root:root "$LFS/lib64" ;;
  esac

  echo "== 7.3 准备并挂载虚拟内核文件系统 =="
  chroot_mount

  rc=0
  echo "== 7.4 进入 chroot 执行第 7 章构建 =="
  chroot_run "/scripts/$SELF" "$@" || rc=$?

  mkdir -p "$ROOT/logs"
  cp -a "$LFS"/logs/ch07-*.log "$ROOT/logs/" 2>/dev/null || true

  if [ "$rc" -ne 0 ]; then
    echo >&2
    echo "ERROR: chroot 内构建失败（退出码 $rc）。" >&2
    echo "  - 虚拟文件系统保持挂载，便于手动排查：bash scripts/39-enter-chroot.sh 可手动进入" >&2
    echo "  - 修好后直接重跑本脚本即可（已完成步骤按 /mnt/lfs/logs/.stamps/ch07-*.done 跳过）" >&2
    echo "  - 若要看日志：ls /mnt/lfs/logs/ch07-*.log；退出 chroot 后可 bash scripts/39-umount-chroot.sh" >&2
    exit "$rc"
  fi

  if [ "$PRE_MOUNTED" -eq 0 ]; then
    echo "== 卸载虚拟内核文件系统 =="
    chroot_umount
    if [ -f "$LFS/logs/.stamps/ch07-cleanup.done" ] && [ "${SKIP_BACKUP:-0}" != "1" ]; then
      SNAP="$ROOT/snapshots/lfs-temp-tools-13.1-systemd.tar.xz"
      echo "== 7.15.2 备份临时系统 -> $SNAP（xz -T0，约 1~3 分钟） =="
      mkdir -p "$ROOT/snapshots"
      rm -f "$SNAP.part"
      tar -c -C "$LFS" . | xz -T0 -6 > "$SNAP.part"
      mv -f "$SNAP.part" "$SNAP"
      ls -lh "$SNAP"
    elif [ "${SKIP_BACKUP:-0}" = "1" ]; then
      echo "-- 已设置 SKIP_BACKUP=1，跳过 7.15.2 快照备份"
    fi
  else
    echo "注意：进入脚本前 chroot 虚拟文件系统已处于挂载状态，结束时保留现状、不自动备份。"
    echo "      如需备份：先 bash scripts/39-umount-chroot.sh，再手动打快照或重跑本脚本。"
  fi

  echo
  echo "[OK] 阶段 3（第 7 章）完成。下一步：阶段 4（第 8 章，构建正式系统 ~80 个包）"
  exit 0
fi

# ============================================================
# chroot 内（root）：7.5 ~ 7.15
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
  "$@" 2>&1 | tee -a "$LOGD/ch07-$step.log"
}

need_tar() {
  [ -f "$SRC/$1" ] || { echo "ERROR: 缺少 /sources/$1" >&2; exit 1; }
}

clean_dir() { [ -d "$1" ] && rm -rf "$1" || true; }

is_done() { [ -f "$STAMP/ch07-$1.done" ] && [ "$FORCE" != "1" ]; }

mark_done() { touch "$STAMP/ch07-$1.done"; }

unpack() { need_tar "$1"; tar -xf "$SRC/$1" -C "$SRC"; }

# ------------------------------------------------------------
# 7.5 Creating Directories
# ------------------------------------------------------------
step_dirs() {
  local name=dirs
  echo; echo "========== 7.5 创建目录结构 =========="
  run_logged "$name" bash -c '
    mkdir -pv /{boot,home,mnt,opt,srv}
    mkdir -pv /etc/{opt,sysconfig}
    mkdir -pv /lib/firmware
    mkdir -pv /media/{floppy,cdrom}
    mkdir -pv /usr/{,local/}{include,src}
    mkdir -pv /usr/lib/locale
    mkdir -pv /usr/local/{bin,lib,sbin}
    mkdir -pv /usr/{,local/}share/{color,dict,doc,info,locale,man}
    mkdir -pv /usr/{,local/}share/{misc,terminfo,zoneinfo}
    mkdir -pv /usr/{,local/}share/man/man{1..8}
    mkdir -pv /var/{cache,local,log,mail,opt,spool}
    mkdir -pv /var/lib/{color,misc,locate}
    ln -sfv /run /var/run
    ln -sfv /run/lock /var/lock
    install -dv -m 0750 /root
    install -dv -m 1777 /tmp /var/tmp
  '
  mark_done "$name"
}

# ------------------------------------------------------------
# 7.6 Creating Essential Files and Symlinks
# ------------------------------------------------------------
step_files() {
  local name=files
  echo; echo "========== 7.6 创建基础文件（/etc/passwd 等） =========="
  HOSTN="$(hostname 2>/dev/null || echo lfs)"
  run_logged "$name" ln -sfv /proc/self/mounts /etc/mtab

  run_logged "$name" bash -c "cat > /etc/hosts << 'EOF'
127.0.0.1  localhost $HOSTN
::1        localhost
EOF"

  run_logged "$name" bash -c 'cat > /etc/passwd << "EOF"
root:x:0:0:root:/root:/bin/bash
bin:x:1:1:bin:/dev/null:/usr/bin/false
daemon:x:6:6:Daemon User:/dev/null:/usr/bin/false
messagebus:x:18:18:D-Bus Message Daemon User:/run/dbus:/usr/bin/false
systemd-journal-gateway:x:73:73:systemd Journal Gateway:/:/usr/bin/false
systemd-journal-remote:x:74:74:systemd Journal Remote:/:/usr/bin/false
systemd-journal-upload:x:75:75:systemd Journal Upload:/:/usr/bin/false
systemd-network:x:76:76:systemd Network Management:/:/usr/bin/false
systemd-resolve:x:77:77:systemd Resolver:/:/usr/bin/false
systemd-timesync:x:78:78:systemd Time Synchronization:/:/usr/bin/false
systemd-coredump:x:79:79:systemd Core Dumper:/:/usr/bin/false
uuidd:x:80:80:UUID Generation Daemon User:/dev/null:/usr/bin/false
systemd-oom:x:81:81:systemd Out Of Memory Daemon:/:/usr/bin/false
nobody:x:65534:65534:Unprivileged User:/dev/null:/usr/bin/false
EOF'

  run_logged "$name" bash -c 'cat > /etc/group << "EOF"
root:x:0:
bin:x:1:daemon
sys:x:2:
kmem:x:3:
tape:x:4:
tty:x:5:
daemon:x:6:
floppy:x:7:
disk:x:8:
lp:x:9:
dialout:x:10:
audio:x:11:
video:x:12:
utmp:x:13:
clock:x:14:
cdrom:x:15:
adm:x:16:
messagebus:x:18:
systemd-journal:x:23:
input:x:24:
mail:x:34:
kvm:x:61:
systemd-journal-gateway:x:73:
systemd-journal-remote:x:74:
systemd-journal-upload:x:75:
systemd-network:x:76:
systemd-resolve:x:77:
systemd-timesync:x:78:
systemd-coredump:x:79:
uuidd:x:80:
systemd-oom:x:81:
wheel:x:97:
users:x:999:
nogroup:x:65534:
EOF'

  run_logged "$name" bash -c '
    grep -q "^tester:" /etc/passwd || echo "tester:x:101:101::/home/tester:/bin/bash" >> /etc/passwd
    grep -q "^tester:" /etc/group  || echo "tester:x:101:" >> /etc/group
    install -o tester -d /home/tester
  '

  run_logged "$name" bash -c '
    touch /var/log/{btmp,lastlog,faillog,wtmp}
    chgrp -v utmp /var/log/lastlog
    chmod -v 664 /var/log/lastlog
    chmod -v 600 /var/log/btmp
  '
  mark_done "$name"
}

# ------------------------------------------------------------
# 7.7 Gettext（只装 3 个程序）
# ------------------------------------------------------------
step_gettext() {
  local name=gettext pkg=gettext-1.0
  echo; echo "========== 7.7 Gettext ($pkg) =========="
  clean_dir "$SRC/$pkg"; unpack "$pkg.tar.xz"
  (
    cd "$SRC/$pkg"
    run_logged "$name" ./configure --disable-shared
    run_logged "$name" make -j"$JOBS"
    run_logged "$name" cp -v gettext-tools/src/{msgfmt,msgmerge,xgettext} /usr/bin
  )
  clean_dir "$SRC/$pkg"
  mark_done "$name"
}

# ------------------------------------------------------------
# 7.8 Bison
# ------------------------------------------------------------
step_bison() {
  local name=bison pkg=bison-3.8.2
  echo; echo "========== 7.8 Bison ($pkg) =========="
  clean_dir "$SRC/$pkg"; unpack "$pkg.tar.xz"
  (
    cd "$SRC/$pkg"
    run_logged "$name" ./configure --prefix=/usr \
        --docdir=/usr/share/doc/bison-3.8.2
    run_logged "$name" make -j"$JOBS"
    run_logged "$name" make install
  )
  clean_dir "$SRC/$pkg"
  mark_done "$name"
}

# ------------------------------------------------------------
# 7.9 Perl
# ------------------------------------------------------------
step_perl() {
  local name=perl pkg=perl-5.44.0
  echo; echo "========== 7.9 Perl ($pkg) =========="
  clean_dir "$SRC/$pkg"; unpack "$pkg.tar.xz"
  (
    cd "$SRC/$pkg"
    run_logged "$name" sh Configure -des \
        -D prefix=/usr                               \
        -D vendorprefix=/usr                         \
        -D useshrplib                                \
        -D privlib=/usr/lib/perl5/5.44/core_perl     \
        -D archlib=/usr/lib/perl5/5.44/core_perl     \
        -D sitelib=/usr/lib/perl5/5.44/site_perl     \
        -D sitearch=/usr/lib/perl5/5.44/site_perl    \
        -D vendorlib=/usr/lib/perl5/5.44/vendor_perl \
        -D vendorarch=/usr/lib/perl5/5.44/vendor_perl
    run_logged "$name" make -j"$JOBS"
    run_logged "$name" make install
  )
  clean_dir "$SRC/$pkg"
  mark_done "$name"
}

# ------------------------------------------------------------
# 7.10 Zlib
# ------------------------------------------------------------
step_zlib() {
  local name=zlib pkg=zlib-1.3.2
  echo; echo "========== 7.10 Zlib ($pkg) =========="
  clean_dir "$SRC/$pkg"; unpack "$pkg.tar.gz"
  (
    cd "$SRC/$pkg"
    run_logged "$name" ./configure --prefix=/usr
    run_logged "$name" make -j"$JOBS"
    run_logged "$name" make install
    rm -fv /usr/lib/libz.a
  )
  clean_dir "$SRC/$pkg"
  mark_done "$name"
}

# ------------------------------------------------------------
# 7.11 mpdecimal
# ------------------------------------------------------------
step_mpdecimal() {
  local name=mpdecimal pkg=mpdecimal-4.0.1
  echo; echo "========== 7.11 mpdecimal ($pkg) =========="
  clean_dir "$SRC/$pkg"; unpack "$pkg.tar.gz"
  (
    cd "$SRC/$pkg"
    run_logged "$name" ./configure --prefix=/usr \
        --disable-static \
        --docdir=/usr/share/doc/mpdecimal-4.0.1
    run_logged "$name" make -j"$JOBS"
    run_logged "$name" make install
  )
  clean_dir "$SRC/$pkg"
  mark_done "$name"
}

# ------------------------------------------------------------
# 7.12 Python
# ------------------------------------------------------------
step_python() {
  local name=python pkg=Python-3.14.7
  echo; echo "========== 7.12 Python ($pkg) =========="
  clean_dir "$SRC/$pkg"; unpack "$pkg.tar.xz"
  (
    cd "$SRC/$pkg"
    run_logged "$name" ./configure --prefix=/usr \
        --enable-shared     \
        --without-ensurepip \
        --without-static-libpython
    run_logged "$name" make -j"$JOBS"
    run_logged "$name" make install
  )
  clean_dir "$SRC/$pkg"
  mark_done "$name"
}

# ------------------------------------------------------------
# 7.13 Texinfo
# ------------------------------------------------------------
step_texinfo() {
  local name=texinfo pkg=texinfo-7.3
  echo; echo "========== 7.13 Texinfo ($pkg) =========="
  clean_dir "$SRC/$pkg"; unpack "$pkg.tar.xz"
  (
    cd "$SRC/$pkg"
    run_logged "$name" ./configure --prefix=/usr
    run_logged "$name" make -j"$JOBS"
    run_logged "$name" make install
  )
  clean_dir "$SRC/$pkg"
  mark_done "$name"
}

# ------------------------------------------------------------
# 7.14 Util-linux
# ------------------------------------------------------------
step_util_linux() {
  local name=util-linux pkg=util-linux-2.42.2
  echo; echo "========== 7.14 Util-linux ($pkg) =========="
  clean_dir "$SRC/$pkg"; unpack "$pkg.tar.xz"
  (
    cd "$SRC/$pkg"
    mkdir -pv /var/lib/hwclock
    run_logged "$name" ./configure --libdir=/usr/lib     \
        --runstatedir=/run    \
        --disable-chfn-chsh   \
        --disable-login       \
        --disable-nologin     \
        --disable-su          \
        --disable-setpriv     \
        --disable-runuser     \
        --disable-pylibmount  \
        --disable-static      \
        --disable-liblastlog2 \
        --without-python      \
        ADJTIME_PATH=/var/lib/hwclock/adjtime \
        --docdir=/usr/share/doc/util-linux-2.42.2
    run_logged "$name" make -j"$JOBS"
    run_logged "$name" make install
  )
  clean_dir "$SRC/$pkg"
  mark_done "$name"
}

# ------------------------------------------------------------
# 7.15.1 清理：文档 / .la / /tools
# ------------------------------------------------------------
step_cleanup() {
  local name=cleanup
  echo; echo "========== 7.15.1 清理（文档、*.la、/tools） =========="
  run_logged "$name" bash -c '
    rm -rf /usr/share/{info,man,doc}/*
    for d in /usr/lib /usr/libexec; do
      [ -d "$d" ] && find "$d" -name "*.la" -delete
    done
    rm -rf /tools
  '
  mark_done "$name"
  echo
  echo "== 阶段 3 产物检查 =="
  for c in gcc cc ld bash sh make sed tar xz gawk m4 patch file find perl python3 bison msgfmt msgmerge xgettext texinfo makeinfo; do
    printf "  %-10s " "$c"
    if command -v "$c" >/dev/null 2>&1; then command -v "$c"; else echo "(缺)"; fi
  done
  echo "  根下无 /tools: $([ -e /tools ] && echo '仍存在(异常)' || echo OK)"
}

# ============================================================
# 入口
# ============================================================
ALL_STEPS=(dirs files gettext bison perl zlib mpdecimal python texinfo util-linux cleanup)
if [ "$#" -eq 0 ]; then
  steps=("${ALL_STEPS[@]}")
else
  steps=("$@")
fi
for s in "${steps[@]}"; do
  case "$s" in
    dirs|files|gettext|bison|perl|zlib|mpdecimal|python|texinfo|util-linux|cleanup) ;;
    *) echo "ERROR: 未知步骤 '$s'，可选：${ALL_STEPS[*]}" >&2; exit 2 ;;
  esac
done

echo "CHROOT: PATH=$PATH  JOBS=$JOBS  FORCE=$FORCE"
for s in "${steps[@]}"; do
  if is_done "$s"; then
    echo "-- 跳过 $s（已完成；要重跑用 FORCE=1）"
    continue
  fi
  t0=$SECONDS
  "step_${s//-/_}"
  echo "-- $s 完成，用时 $((SECONDS - t0)) 秒"
done
