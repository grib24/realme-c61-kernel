#!/bin/bash
set -e
cd "$KERNEL_DIR"

DEFCONFIG=ums9230_gki_defconfig
[ -f "arch/arm64/configs/$DEFCONFIG" ] || { echo "Нет $DEFCONFIG"; ls arch/arm64/configs/; exit 1; }

FRAGMENT=$(ls arch/arm64/configs/sprd_gki_sharkl6_debug.fragment 2>/dev/null || \
           ls arch/arm64/configs/sprd_gki_sharkl6.fragment 2>/dev/null || true)
[ -n "$FRAGMENT" ] || { echo "Нет фрагмента sharkl6"; ls arch/arm64/configs/ | grep -i sprd; exit 1; }

echo "=== merge: $DEFCONFIG + $FRAGMENT ==="
MERGE=$(find scripts -name merge_config.sh | head -1)
bash "$MERGE" -m "arch/arm64/configs/$DEFCONFIG" "$FRAGMENT"

if [ "${NO_SUSFS:-0}" != "1" ]; then
    cat >> .config <<EOF
CONFIG_KSU=y
CONFIG_KSU_SUSFS=y
CONFIG_KSU_SUSFS_SUS_PATH=y
CONFIG_KSU_SUSFS_SUS_MOUNT=y
CONFIG_KSU_SUSFS_SUS_KSTAT=y
EOF
else
    echo "CONFIG_KSU=y" >> .config
fi

make olddefconfig
make -j$(nproc) Image
make -j$(nproc) dtbs
make -j$(nproc) modules || true

ls -lh arch/arm64/boot/Image
