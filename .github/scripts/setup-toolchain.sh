#!/usr/bin/env bash
# 下载并校验 GCC + Clang 工具链
set -euo pipefail

WS="${1:?workspace dir}"
cd "$WS"

if [ ! -d clang-aosp ]; then
  git clone -q --depth=1 -b 10.0 \
    https://github.com/crdroidandroid/android_prebuilts_clang_host_linux-x86_clang-6443078 \
    clang-aosp
fi

fetch() {
  local dst="$1" url="$2"
  [ -d "$dst" ] && return 0
  mkdir -p "$dst"
  wget -q -O /tmp/toolchain.tar.gz "$url"
  tar -C "$dst" -zxf /tmp/toolchain.tar.gz
}
fetch gcc64 "https://android.googlesource.com/platform/prebuilts/gcc/linux-x86/aarch64/aarch64-linux-android-4.9/+archive/refs/tags/android-12.1.0_r27.tar.gz"
fetch gcc32 "https://android.googlesource.com/platform/prebuilts/gcc/linux-x86/arm/arm-linux-androideabi-4.9/+archive/refs/tags/android-12.1.0_r27.tar.gz"

export PATH="$WS/clang-aosp/bin:$WS/gcc64/bin:$WS/gcc32/bin:$PATH"

echo "===== 硬校验 ====="
for cmd in clang ld.lld ccache aarch64-linux-android-ld arm-linux-androideabi-ld; do
  command -v "$cmd" >/dev/null || { echo "ERROR: $cmd 不在 PATH"; exit 1; }
done
clang --version | head -n1
ld.lld --version | head -n1
aarch64-linux-android-ld --version | head -n1
arm-linux-androideabi-ld --version | head -n1
ccache --version | head -n1