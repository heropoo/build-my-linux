#!/usr/bin/env bash
# 下载 LFS 13.1-systemd 全套源码与补丁到 sources/，并做 md5 校验。不需要 root。
# 幂等：按 md5 判断，已完整的跳过；缺失/损坏/半截的删除后重下；可反复执行直到全部通过。
# 用法：bash scripts/00-download-sources.sh [并行数，默认 4]
set -euo pipefail

JOBS="${1:-4}"
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SRC="$ROOT/sources"
LOG="$ROOT/logs"
BOOK="https://www.linuxfromscratch.org/lfs/view/13.1-systemd"

mkdir -p "$SRC" "$LOG"
cd "$SRC"

[ -s wget-list ] || curl -fsSLO "$BOOK/wget-list"
[ -s md5sums ]  || curl -fsSLO "$BOOK/md5sums"

# 文件名 -> URL 映射
declare -A url_of=()
while IFS= read -r url; do
  [ -n "$url" ] && url_of["${url##*/}"]="$url"
done < wget-list

# 挑出需要下载的：不存在、为空、或 md5 不通过
todo=()
while read -r sum f; do
  [ -n "$f" ] || continue
  if [ -s "$f" ] && echo "$sum  $f" | md5sum -c - >/dev/null 2>&1; then
    continue
  fi
  rm -f "$f"
  if [ -n "${url_of[$f]:-}" ]; then
    todo+=("${url_of[$f]}")
  else
    echo "警告：$f 不在 wget-list 里，无法下载" >&2
  fi
done < md5sums

echo "[*] 清单 $(wc -l < md5sums) 个文件，待下载 ${#todo[@]} 个，并行度 $JOBS"
if [ "${#todo[@]}" -eq 0 ]; then
  echo "[OK] 全部文件已存在且 md5 通过，无需下载"
  exit 0
fi

echo "[*] 下载中，日志：$LOG/download.log"
printf '%s\n' "${todo[@]}" | tr '\n' '\0' \
  | xargs -0 -n1 -P "$JOBS" \
      wget -c --tries=5 --timeout=40 --read-timeout=90 --no-verbose 2>&1 \
  | tee -a "$LOG/download.log" || true

echo "[*] 校验 md5 ..."
if LC_ALL=C md5sum -c md5sums > "$LOG/md5-check.log" 2>&1; then
  echo "[OK] $(wc -l < md5sums) 个文件 md5 全部通过"
else
  echo "[!!] 仍有文件未通过（多半是网络问题，直接重跑本脚本即可续传）："
  grep -v ': OK$' "$LOG/md5-check.log" || true
  exit 1
fi
