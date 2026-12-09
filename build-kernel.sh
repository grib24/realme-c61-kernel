#!/bin/bash
set -e
cd "$KERNEL_DIR"

DEFCONFIG=gki_defconfig
FRAGMENT=$(ls arch/arm64/configs/sprd_gki_sharkl6_debug.fragment 2>/dev/null || \
           ls arch/arm64/configs/sprd_gki_sharkl6.fragment 2>/dev/null || true)

echo "=== merge: $DEFCONFIG + $FRAGMENT ==="
MERGE=$(find scripts -name merge_config.sh | head -1)
bash "$MERGE" -m "arch/arm64/configs/$DEFCONFIG" "$FRAGMENT"

# --- 1. Отключаем проблемные трассировщики ---
# Это уберет undefined symbol: start_irqsoff_extra_timing
echo "=== Отключаем IRQSOFF/PREEMPT трассировщики ==="
echo "# CONFIG_IRQSOFF_TRACER is not set" >> .config
echo "# CONFIG_PREEMPT_TRACER is not set" >> .config
echo "# CONFIG_PREEMPTIRQSOFF_TRACER is not set" >> .config

# --- 2. Добавляем опции SUSFS ---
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

# --- 3. Патчим pahole-flags.sh для совместимости с новым pahole ---
echo "=== Патчим pahole-flags.sh ==="
PAHOLE_FLAGS="scripts/pahole-flags.sh"
if [ -f "$PAHOLE_FLAGS" ]; then
    # Добавляем флаг --skip_encoding_btf_enum64 для pahole >= 1.24
    sed -i 's/^extra_paholeopt=.*/&/' "$PAHOLE_FLAGS"
    echo 'if [ "${pahole_ver}" -ge "124" ]; then' >> "$PAHOLE_FLAGS"
    echo '    extra_paholeopt="${extra_paholeopt} --skip_encoding_btf_enum64"' >> "$PAHOLE_FLAGS"
    echo 'fi' >> "$PAHOLE_FLAGS"
else
    echo "Файл $PAHOLE_FLAGS не найден, пропускаем."
fi

echo "=== Сборка ядра ==="
make -j$(nproc) Image
make -j$(nproc) dtbs
make -j$(nproc) modules || true

echo "=== Проверка результатов ==="
ls -la arch/arm64/boot/
find . -maxdepth 3 -name "Image*" -o -name "vmlinux" | head -20
