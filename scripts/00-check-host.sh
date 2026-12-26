#!/usr/bin/env bash
# 宿主机自检：按 LFS 13.1-systemd 第 2.2 节最低版本要求逐项检查，外加阶段 0 额外需要的工具。
# 用法：bash scripts/00-check-host.sh        （不需要 root）

export LC_ALL=C
PATH=/usr/bin:/bin

fails=0

ver_check() {
  if ! type -p "$2" >/dev/null 2>&1; then
    echo "ERROR: 找不到 $2 ($1)"; fails=$((fails + 1)); return
  fi
  v="$($2 --version 2>&1 | grep -E -o '[0-9]+(\.[0-9]+)+[a-z]*' | head -n1)"
  if [ -z "$v" ] || ! printf '%s\n' "$3" "$v" | sort --version-sort -c >/dev/null 2>&1; then
    echo "ERROR: $1 版本过低（需要 >= $3，当前 $v）"; fails=$((fails + 1)); return
  fi
  printf "OK:    %-10s %s (>= %s)\n" "$1" "$v" "$3"
}

ver_kernel() {
  kver="$(uname -r | grep -E -o '^[0-9]+(\.[0-9]+)+')"
  if printf '%s\n' "$1" "$kver" | sort --version-sort -c >/dev/null 2>&1; then
    printf "OK:    %-10s %s (>= %s)\n" "Kernel" "$kver" "$1"
  else
    echo "ERROR: 内核版本过低（需要 >= $1，当前 $kver）"; fails=$((fails + 1))
  fi
}

echo "== 工具链最低版本 =="
ver_check Coreutils  sort     8.1
ver_check Bash       bash     3.2
ver_check Binutils   ld       2.13.1
ver_check Bison      bison    2.7
ver_check Diffutils  diff     2.8.1
ver_check Findutils  find     4.2.31
ver_check Gawk       gawk     4.0.1
ver_check GCC        gcc      5.4
ver_check "GCC(C++)" g++      5.4
ver_check Grep       grep     2.5.1a
ver_check Gzip       gzip     1.3.12
ver_check M4         m4       1.4.10
ver_check Make       make     4.0
ver_check Patch      patch    2.5.4
ver_check Perl       perl     5.8.8
ver_check Python     python3  3.4
ver_check Sed        sed      4.1.5
ver_check Tar        tar      1.22
ver_check Texinfo    texi2any 5.0
ver_check Xz         xz       5.0.0
ver_kernel 5.10

echo "== 别名检查 =="
alias_check() {
  if "$1" --version 2>&1 | grep -qi "$2"; then
    printf "OK:    %-4s is %s\n" "$1" "$2"
  else
    echo "ERROR: $1 不是 $2"; fails=$((fails + 1))
  fi
}
alias_check awk GNU
alias_check yacc Bison
alias_check sh Bash

echo "== 编译测试 =="
if printf 'int main(void){return 0;}' | g++ -x c++ - -o /tmp/.lfs-cc-test 2>/dev/null; then
  echo "OK:    g++ 可编译"
else
  echo "ERROR: g++ 编译失败"; fails=$((fails + 1))
fi
rm -f /tmp/.lfs-cc-test

echo "== 资源 =="
echo "CPU:   $(nproc) 核  内存: $(free -g 2>/dev/null | awk '/^Mem:/{print $2" GiB"}')"
echo "磁盘(/home): $(df -h /home 2>/dev/null | awk 'NR==2{print $4" 可用"}')"

echo "== 版本上限提醒（LFS 13.1 书上只测过 gcc <= 16.2.0 / binutils <= 2.47）=="
gcc_v="$(gcc -dumpfullversion 2>/dev/null)"
ld_v="$(ld --version 2>/dev/null | grep -E -o '[0-9]+(\.[0-9]+)+' | head -n1)"
echo "当前 gcc=$gcc_v binutils=$ld_v"
if printf '%s\n' "16.2.0" "$gcc_v" | sort --version-sort -C >/dev/null 2>&1 && [ "$gcc_v" != "16.2.0" ]; then
  echo "WARN: 宿主 gcc 高于书上测试的 16.2.0，pass1 有未测试风险；若失败可降级 gcc 或改用最新开发版书。"
fi
if printf '%s\n' "2.47" "$ld_v" | sort --version-sort -C >/dev/null 2>&1 && [ "$ld_v" != "2.47" ]; then
  echo "WARN: 宿主 binutils 高于书上测试的 2.47。"
fi

echo "== 阶段 0 额外依赖（Arch 包名）=="
for p in bc mtools dosfstools xorriso libisoburn grub qemu-base edk2-ovmf parted e2fsprogs util-linux wget; do
  if pacman -Q "$p" >/dev/null 2>&1; then
    printf "OK:    %s 已装\n" "$p"
  else
    printf "MISS:  %s 未装  -> sudo pacman -S --needed %s\n" "$p" "$p"; fails=$((fails + 1))
  fi
done

echo
if [ "$fails" -eq 0 ]; then
  echo "结论：全部通过，可以进入阶段 0。"
else
  echo "结论：有 $fails 项未通过，先解决再继续。"
fi
exit "$([ "$fails" -eq 0 ] && echo 0 || echo 1)"
