#!/usr/bin/env bash
# 完整版專用驗證（分割表、機型、套件清單由 verify-image.sh 檢查，這裡查「和原版相比」）。
#
# 用法: scripts/verify-full.sh <完整版 sysupgrade.bin> <原版 sysupgrade.bin> <packages-full.txt> <vermagic>
set -euo pipefail
die() { echo "::error::$*" >&2; exit 1; }
[ $# -eq 4 ] || die "用法: $0 <full.bin> <base.bin> <packages-full.txt> <vermagic>"
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
for k in full base; do
  mkdir "$T/$k"
  if [ $k = full ]; then tar -xf "$1" -C "$T/$k" 2>/dev/null; else tar -xf "$2" -C "$T/$k" 2>/dev/null; fi
  find "$T/$k" -name root -type f -exec mv {} "$T/$k.root" \;
  find "$T/$k" -name kernel -type f -exec mv {} "$T/$k.kernel" \;
  [ -s "$T/$k.root" ] && [ -s "$T/$k.kernel" ] || die "$k image 內缺 root 或 kernel"
  unsquashfs -cat "$T/$k.root" lib/apk/db/installed 2>/dev/null > "$T/$k.db"
  sed -n 's/^P://p' "$T/$k.db" | sort -u > "$T/$k.pkgs"
  [ -s "$T/$k.pkgs" ] || die "讀不到 $k 的套件資料庫"
done

echo "== kernel 與原版相同 =="
cmp "$T/full.kernel" "$T/base.kernel" || die "kernel 和原版不同"
echo "OK"

echo "== kernel 套件 vermagic =="
grep -A3 '^P:kernel$' "$T/full.db" | grep '^V:' | grep -F "$4" || die "rootfs 的 kernel 套件 vermagic 不是 $4"

echo "== 原版有的套件，完整版都要有（明確排除的除外） =="
sed -nE 's/^-([^[:space:]#]+).*/\1/p' "$3" | sort -u > "$T/excl"
LOST=$(comm -23 "$T/base.pkgs" "$T/full.pkgs" | grep -vxFf "$T/excl" || true)
[ -z "$LOST" ] || die "完整版少了原版有的套件: $(echo $LOST)"
echo "OK: 原版 $(wc -l < "$T/base.pkgs") 個，完整版 $(wc -l < "$T/full.pkgs") 個"

echo "== board 腳本認得 107m，且內容與原版相同 =="
for f in etc/board.d/02_network etc/hotplug.d/ieee80211/11_fix_wifi_mac; do
  unsquashfs -cat "$T/full.root" $f > "$T/f" 2>/dev/null; unsquashfs -cat "$T/base.root" $f > "$T/b" 2>/dev/null
  grep -qF 'ruijie,rg-x60-pro-107m' "$T/f" || die "$f 沒有 107m"
  cmp "$T/f" "$T/b" || die "$f 和原版不同"
  echo "OK: /$f"
done

echo "== 主要套件版本 =="
awk -F: '/^P:/{p=$2} /^V:/{print p, $2}' "$T/full.db" \
  | grep -E '^(adguardhome|tailscale|dnsmasq-full|wpad-openssl|pbr|qosify|usteer|batctl-full) '
echo "root 大小: 原版 $(stat -c %s "$T/base.root")，完整版 $(stat -c %s "$T/full.root") bytes"
echo "verify-full: 全部通過"
