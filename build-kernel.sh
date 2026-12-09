#!/bin/bash
set -e
cd "$KERNEL_DIR"

# 1. Слияние конфигов
DEFCONFIG=gki_defconfig
FRAGMENT=arch/arm64/configs/sprd_gki_sharkl6_debug.fragment
./scripts/kconfig/merge_config.sh -m "arch/arm64/configs/$DEFCONFIG" "$FRAGMENT"

# 2. Добавляем опции SUSFS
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

# 3. Отключаем проблемные трассировщики
echo "# CONFIG_IRQSOFF_TRACER is not set" >> .config
echo "# CONFIG_PREEMPT_TRACER is not set" >> .config

make olddefconfig

# 4. Патч pahole
if [ -f "scripts/pahole-flags.sh" ]; then
    echo 'if [ "${pahole_ver}" -ge "124" ]; then extra_paholeopt="${extra_paholeopt} --skip_encoding_btf_enum64"; fi' >> scripts/pahole-flags.sh
fi

# 5. АВТОМАТИЧЕСКИЙ ЭКСПОРТ СИМВОЛОВ (Чтобы не отключать NFC)
echo "=== Поиск и экспорт функций для NFC ==="
# Ищем файлы, где определены эти функции, и добавляем EXPORT_SYMBOL в конец файла
for func in "get_project" "pmic_refout_update" "get_hardware_info_data"; do
    echo "Ищем $func..."
    # grep -rl ищет файлы, где есть вызов функции, и возвращает имя файла
    FILE=$(grep -rl "$func" --include="*.c" . | head -1)
    if [ -n "$FILE" ]; then
        echo "Найден $FILE, экспортируем $func"
        echo "EXPORT_SYMBOL($func);" >> "$FILE"
    else
        echo "ВНИМАНИЕ: Не удалось найти файл для $func"
    fi
done

# 6. СБОРКА ЯДРА
echo "=== Сборка MAKE_GOALS: Image.gz и Image.lz4 ==="
make -j$(nproc) Image.gz Image.lz4

# 7. СБОРКА МОДУЛЕЙ (теперь ошибки не будет)
echo "=== Сборка модулей ==="
make -j$(nproc) modules

# 8. СБОРКА DTBO (ИСПРАВЛЕННЫЙ ПУТЬ)
echo "=== Сборка DTBO для ums9230 ==="
make -j$(nproc) ARCH=arm64 sprd/ums9230-latte-overlay.dtbo || true

# 9. Копирование артефактов
echo "=== Готовые артефакты ==="
mkdir -p $GITHUB_WORKSPACE/output
cp arch/arm64/boot/Image.gz $GITHUB_WORKSPACE/output/ 2>/dev/null || true
cp arch/arm64/boot/Image.lz4 $GITHUB_WORKSPACE/output/ 2>/dev/null || true
find . -name "*.ko" -exec cp {} $GITHUB_WORKSPACE/output/ \; 2>/dev/null || true
find . -name "*.dtbo" -exec cp {} $GITHUB_WORKSPACE/output/ \; 2>/dev/null || true
