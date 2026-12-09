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
scripts/config --disable IRQSOFF_TRACER --disable PREEMPT_TRACER
make olddefconfig

# 4. Патч pahole
if [ -f "scripts/pahole-flags.sh" ]; then
    sed -i '/echo \${extra_paholeopt}/i if [ "${pahole_ver}" -ge "124" ]; then extra_paholeopt="${extra_paholeopt} --skip_encoding_btf_enum64"; fi' scripts/pahole-flags.sh
fi

# 5. АВТОМАТИЧЕСКИЙ ЭКСПОРТ СИМВОЛОВ (Поиск именно определения функции)
echo "=== Поиск и экспорт функций для NFC ==="
for func in "get_project" "pmic_refout_update" "get_hardware_info_data"; do
    echo "Ищем определение $func..."
    # Ищем строку, похожую на определение функции (тип, имя, скобка)
    FILE=$(grep -rnE "^[a-zA-Z0-9_*[:space:]]+\b${func}\s*\(" --include="*.c" drivers/ arch/ kernel/ | grep -v ";" | cut -d: -f1 | head -1)
    if [ -n "$FILE" ]; then
        if ! grep -q "EXPORT_SYMBOL.*($func)" "$FILE"; then
            echo "Найден $FILE, экспортируем $func"
            # Добавляем include, если его нет
            if ! grep -q "#include <linux/export.h>" "$FILE"; then
                sed -i '1i #include <linux/export.h>' "$FILE"
            fi
            echo -e "\nEXPORT_SYMBOL($func);" >> "$FILE"
        fi
    else
        echo "ВНИМАНИЕ: Определение для $func не найдено"
    fi
done

# 6. СБОРКА ЯДРА
echo "=== Сборка MAKE_GOALS: Image.gz и Image.lz4 ==="
make -j$(nproc) Image.gz Image.lz4

# 7. СБОРКА ВНУТРЕННИХ МОДУЛЕЙ
echo "=== Сборка встроенных модулей ==="
make -j$(nproc) modules

# 8. СБОРКА ВНЕШНИХ МОДУЛЕЙ UNISOC (kernel_modules)
if [ -d "kernel_modules" ]; then
    echo "=== Сборка внешних модулей Unisoc ==="
    make -j$(nproc) M=kernel_modules modules
fi

# 9. СБОРКА DTBO (ИСПРАВЛЕННЫЙ ПУТЬ)
echo "=== Сборка DTBO для ums9230 ==="
make -j$(nproc) sprd/ums9230-latte-overlay.dtbo

# 10. Копирование артефактов
echo "=== Сборка артефактов в output ==="
mkdir -p "$GITHUB_WORKSPACE/output/modules"
cp arch/arm64/boot/Image* "$GITHUB_WORKSPACE/output/" 2>/dev/null || true
find . -name "*.ko" -exec cp {} "$GITHUB_WORKSPACE/output/modules/" \; 2>/dev/null || true
find . -name "*.dtbo" -exec cp {} "$GITHUB_WORKSPACE/output/" \; 2>/dev/null || true
