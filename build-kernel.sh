#!/bin/bash
set -e

exec > >(tee -a "$GITHUB_WORKSPACE/build.log") 2>&1

cd "$KERNEL_DIR"

# 1. Используем чистый релизный GKI конфиг (без debug)
echo "=== Генерация чистого gki_defconfig ==="
make gki_defconfig

# 2. Добавляем опции SukiSU-Nova, KPM и SUSFS
if [ "${NO_SUSFS:-0}" != "1" ]; then
    cat >> .config <<EOF
CONFIG_KPROBES=y
CONFIG_EXT4_FS=y
CONFIG_KPM=y
CONFIG_KSU=y
CONFIG_KSU_SUSFS=y
CONFIG_KSU_SUSFS_SUS_PATH=y
CONFIG_KSU_SUSFS_SUS_MOUNT=y
CONFIG_KSU_SUSFS_SUS_KSTAT=y
EOF
else
    cat >> .config <<EOF
CONFIG_KPROBES=y
CONFIG_EXT4_FS=y
CONFIG_KPM=y
CONFIG_KSU=y
EOF
fi

# 3. Отключаем проблемные трассировщики
scripts/config --disable IRQSOFF_TRACER --disable PREEMPT_TRACER
make olddefconfig

# 4. Патч pahole
if [ -f "scripts/pahole-flags.sh" ]; then
    sed -i '/echo \${extra_paholeopt}/i if [ "${pahole_ver}" -ge "124" ]; then extra_paholeopt="${extra_paholeopt} --skip_encoding_btf_enum64"; fi' scripts/pahole-flags.sh
fi

# 5. Вырезаем проблемные вендорные модули NFC из сборки
scripts/config --disable CONFIG_OPLUS_NFC --disable CONFIG_NFC_PN557 --disable CONFIG_TMS_NFC_DEVICE
sed -i '/pn557/d; /tms/d; /oplus_nfc/d' drivers/nfc/Makefile 2>/dev/null || true
make olddefconfig

# 6. Сборка GKI образов (как в build.config.gki.aarch64)
echo "=== Сборка Image, Image.lz4 и Image.gz ==="
make -j$(nproc) Image Image.lz4 Image.gz

# 7. Копирование артефактов
echo "=== Копирование артефактов в output ==="
mkdir -p "$GITHUB_WORKSPACE/output"
cp arch/arm64/boot/Image* "$GITHUB_WORKSPACE/output/"
