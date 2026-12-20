#!/usr/bin/env bash
# 打包 AK3 zip + Image.gz + magiskboot 重建 boot.img
set -euo pipefail

WS="${1:?workspace}"
KDIR="$WS/android-kernel"
ARTIFACT_NAME="${ARTIFACT_NAME:?}"
ROOT_TYPE="${ROOT_TYPE:?}"

MV=$(tr -d '[:space:]' < "$WS/manager_version_${ROOT_TYPE}.txt")
echo "Manager version: $MV"

cd "$WS"
rm -rf AnyKernel3
git clone -q https://github.com/EnderPhantomWing/AnyKernel3
sed -i 's/do.devicecheck=1/do.devicecheck=0/g' AnyKernel3/anykernel.sh
sed -i 's!block=/dev/block/by-name/boot;!block=auto;!g' AnyKernel3/anykernel.sh
sed -i 's/is_slot_device=0;/is_slot_device=auto;/g' AnyKernel3/anykernel.sh
cp "$KDIR/out/arch/arm64/boot/Image.gz-dtb" AnyKernel3/
rm -rf AnyKernel3/.git* AnyKernel3/README.md

ZIP_NAME="AK3-${MV}-${ARTIFACT_NAME}.zip"
(cd AnyKernel3 && zip -qr9 "../${ZIP_NAME}" .)

IMG_NAME="Image-${MV}-${ARTIFACT_NAME}.gz"
cp "$KDIR/out/arch/arm64/boot/Image.gz" "$IMG_NAME"

mkdir -p bootwork && cd bootwork
[ -x magiskboot ] || { wget -qO magiskboot "https://github.com/Uevo001/magiskboot-linux/raw/refs/heads/main/x86_64/magiskboot"; chmod +x magiskboot; }
[ -f boot-ressu-35056.img ] || wget -qO boot-ressu-35056.img "https://github.com/EnderPhantomWing/kernel_oppo_mt6833/releases/download/20260810/boot-ressu-35056.img"

./magiskboot unpack boot-ressu-35056.img
gunzip -c "../${IMG_NAME}" > kernel
./magiskboot repack boot-ressu-35056.img

FINAL_NAME="boot-${MV}-${ARTIFACT_NAME}.img"
cp new-boot.img "../${FINAL_NAME}"

cd "$WS"
ls -lh "${ZIP_NAME}" "${IMG_NAME}" "${FINAL_NAME}"