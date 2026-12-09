#!/bin/bash
set -e
cd "$KERNEL_DIR"

DEFCONFIG=gki_defconfig
FRAGMENT=$(ls arch/arm64/configs/sprd_gki_sharkl6_debug.fragment 2>/dev/null || \
           ls arch/arm64/configs/sprd_gki_sharkl6.fragment 2>/dev/null || true)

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

echo "=== Сборка ядра (в папку out) ==="
# Собираем в папку out, как это делает официальный build.sh
make O=out -j$(nproc) Image
make O=out -j$(nproc) dtbs
make O=out -j$(nproc) modules || true

echo "=== Ищем, куда собралось ядро ==="
find out -name "Image" -o -name "Image.gz" -o -name "vmlinux" | head -20
