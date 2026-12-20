#!/usr/bin/env bash
# 收集调试日志（原 "收集调试日志（debug）" step 完整搬出）
set -euo pipefail

WS="$GITHUB_WORKSPACE/kernel_workspace"
LOGDIR="$WS/debug-logs-${ROOT_TYPE}"
rm -rf "$LOGDIR"
mkdir -p "$LOGDIR"

[ -f "$WS/build.log" ] && cp "$WS/build.log" "$LOGDIR/build.log" || echo "build.log 不存在"
[ -f "$WS/android-kernel/out/.config" ] && cp "$WS/android-kernel/out/.config" "$LOGDIR/out.config" || true
[ -f "$WS/android-kernel/.config" ]     && cp "$WS/android-kernel/.config"     "$LOGDIR/kernel-src.config" || true
[ -f "$WS/android-kernel/out/System.map" ] && cp "$WS/android-kernel/out/System.map" "$LOGDIR/System.map" || true

for f in "$WS"/*.txt; do
  [ -f "$f" ] && cp "$f" "$LOGDIR/" || true
done

{
  echo "===== CONFIG_KSU / CONFIG_SUSFS / CONFIG_NOMOUNT ====="
  grep -E 'CONFIG_KSU|CONFIG_KSU_SUSFS|CONFIG_KSU_MANUAL_HOOK|CONFIG_KSU_TRACEPOINT_HOOK|CONFIG_KSU_SUSFS_SUS_SU|CONFIG_NOMOUNT|CONFIG_KEYS' \
    "$WS/android-kernel/out/.config" 2>/dev/null || echo "(no match)"
  echo ""
  echo "===== ROOT_TYPE / FEATURES ====="
  env | grep -E '^(ROOT_TYPE|ARTIFACT_NAME|ENABLE_|BRANCH|BAKASU_COMMIT)=' || true
} > "$LOGDIR/ksu-susfs-config.txt" || true

{
  echo "===== Clang ====="; "$WS/clang-aosp/bin/clang" --version 2>&1 || true
  echo ""; echo "===== ld.lld ====="; "$WS/clang-aosp/bin/ld.lld" --version 2>&1 || true
  echo ""; echo "===== GCC 64 ====="; "$WS/gcc64/bin/aarch64-linux-android-ld" --version 2>&1 || true
  echo ""; echo "===== GCC 32 ====="; "$WS/gcc32/bin/arm-linux-androideabi-ld" --version 2>&1 || true
} > "$LOGDIR/toolchain-versions.txt" || true

{
  echo "===== branch ====="; git -C "$WS/android-kernel" rev-parse --abbrev-ref HEAD 2>&1 || true
  echo ""; echo "===== HEAD ====="; git -C "$WS/android-kernel" log -1 --pretty=fuller 2>&1 || true
  echo ""; echo "===== log -20 ====="; git -C "$WS/android-kernel" log --oneline -20 2>&1 || true
  echo ""; echo "===== status ====="; git -C "$WS/android-kernel" status 2>&1 || true
  echo ""; echo "===== diff --stat ====="; git -C "$WS/android-kernel" diff --stat 2>&1 || true
} > "$LOGDIR/git-info.txt" || true

{
  echo "===== drivers/kernelsu files ====="
  find "$WS/android-kernel/drivers/kernelsu" -type f 2>/dev/null | sort || true
  echo ""; echo "===== susfs files (maxdepth 3) ====="
  find "$WS/android-kernel" -maxdepth 3 -iname '*susfs*' 2>/dev/null | sort || true
  echo ""; echo "===== uid_policy.c 存在性 ====="
  for p in \
    "$WS/android-kernel/drivers/kernelsu/policy/uid_policy.c" \
    "$WS/android-kernel/KernelSU/policy/uid_policy.c" \
    "$WS/android-kernel/kernel/policy/uid_policy.c"; do
    [ -f "$p" ] && echo "FOUND: $p" || true
  done
} > "$LOGDIR/ksu-susfs-tree.txt" || true

for p in \
  "$WS/android-kernel/drivers/kernelsu/policy/uid_policy.c" \
  "$WS/android-kernel/KernelSU/policy/uid_policy.c" \
  "$WS/android-kernel/kernel/policy/uid_policy.c"; do
  if [ -f "$p" ]; then
    cp "$p" "$LOGDIR/uid_policy.c"
    head -n 60 "$p" > "$LOGDIR/uid_policy.c.head60" || true
    break
  fi
done

for f in susfs_inline_hook_patches.sh nomount-setup.sh ksu-4.14.patch susfs-4.14.patch; do
  [ -f "$WS/android-kernel/$f" ] && cp "$WS/android-kernel/$f" "$LOGDIR/" || true
  [ -f "$WS/$f" ]                 && cp "$WS/$f"                 "$LOGDIR/" || true
done

ccache -s > "$LOGDIR/ccache-stats.txt" 2>&1 || true
{ echo "===== uname -a ====="; uname -a; echo ""; echo "===== nproc ====="; nproc; echo ""; echo "===== df -h ====="; df -h || true; } > "$LOGDIR/env-info.txt" || true

if [ -f "$LOGDIR/build.log" ]; then
  grep -iE 'error:|Error [0-9]|fatal:|undefined reference|No such file' \
    "$LOGDIR/build.log" > "$LOGDIR/errors-summary.txt" 2>/dev/null || \
    echo "(no error lines found)" > "$LOGDIR/errors-summary.txt"
  echo "----- errors-summary.txt -----"
  head -n 40 "$LOGDIR/errors-summary.txt" || true
fi

cd "$WS"
ZIP_NAME="debug-logs-${ROOT_TYPE}.zip"
rm -f "$ZIP_NAME"
zip -qr9 "$ZIP_NAME" "debug-logs-${ROOT_TYPE}"
ls -lh "$ZIP_NAME"