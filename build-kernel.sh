#!/bin/bash
set -e

# Включаем логирование всех команд и вывода (включая ошибки) в файл
exec > >(tee -a "$GITHUB_WORKSPACE/build.log") 2>&1

cd "$KERNEL_DIR"

# 1. Слияние конфигов
DEFCONFIG=gki_defconfig
FRAGMENT=arch/arm64/configs/sprd_gki_sharkl6_debug.fragment
./scripts/kconfig/merge_config.sh -m "arch/arm64/configs/$DEFCONFIG" "$FRAGMENT"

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

# 5. АВТОМАТИЧЕСКИЙ ЭКСПОРТ СИМВОЛОВ (Исправлено: добавлен kernel/ и подробный лог)
echo "=== Поиск и экспорт функций для NFC ==="
for fn in get_project pmic_refout_update get_hardware_info_data; do
    echo "--- Ищем определение $fn ---"
    # Ищем по всем основным папкам, отсеивая прототипы (с точкой с запятой) и заголовки
    f=$(grep -rnw "$fn" --include="*.c" drivers/ arch/ kernel/ mm/ fs/ | grep -v ";" | grep "(" | cut -d: -f1 | head -1)
    
    if [ -n "$f" ]; then
        echo "Найден файл: $f"
        if ! grep -q "EXPORT_SYMBOL.*($fn)" "$f"; then
            echo "Добавляем EXPORT_SYMBOL($fn) в $f"
            if ! grep -q "#include <linux/export.h>" "$f"; then
                sed -i '1i #include <linux/export.h>' "$f"
            fi
            printf "\nEXPORT_SYMBOL(%s);\n" "$fn" >> "$f"
        else
            echo "EXPORT_SYMBOL($fn) уже существует в $f"
        fi
    else
        echo "ВНИМАНИЕ: Определение для $fn не найдено. Возможно, оно в .h файле."
    fi
done

# 6. СБОРКА ЯДРА
echo "=== Сборка MAKE_GOALS: Image.gz и Image.lz4 ==="
make -j$(nproc) Image.gz Image.lz4

# 7. СБОРКА ВНУТРЕННИХ МОДУЛЕЙ
echo "=== Сборка встроенных модулей ==="
make -j$(nproc) modules

# 8. СБОРКА ВНЕШНИХ МОДУЛЕЙ UNISOC
if [ -d "kernel_modules" ]; then
    echo "=== Сборка внешних модулей Unisoc ==="
    make -j$(nproc) M=kernel_modules modules
fi

# 9. СБОРКА DTBO
echo "=== Сборка DTBO для ums9230 ==="
make -j$(nproc) sprd/ums9230-latte-overlay.dtbo

# 10. Копирование артефактов
echo "=== Сборка артефактов в output ==="
mkdir -p "$GITHUB_WORKSPACE/output/modules"
cp arch/arm64/boot/Image* "$GITHUB_WORKSPACE/output/" 2>/dev/null || true
find . -name "*.ko" -exec cp {} "$GITHUB_WORKSPACE/output/modules/" \; 2>/dev/null || true
find . -name "*.dtbo" -exec cp {} "$GITHUB_WORKSPACE/output/" \; 2>/dev/null || true
