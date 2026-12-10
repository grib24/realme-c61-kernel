#!/bin/bash
set -e

exec > >(tee -a "$GITHUB_WORKSPACE/build.log") 2>&1

cd "$KERNEL_DIR"

# 1. Исправляем оба .rej конфликта от патча SUSFS и возможный баг с vmalloc.h (если SUSFS включён)
if [ "${NO_SUSFS:-0}" != "1" ]; then
    echo "=== Применение фиксов для fs/namespace.c, fs/proc/task_mmu.c и fs/susfs.c ==="
    python3 - << 'EOF'
# Фикс для fs/namespace.c
with open("fs/namespace.c", "r") as f:
    ns = f.read()
if "susfs_def.h" not in ns:
    ns = ns.replace(
        '#include "internal.h"',
        '#include "internal.h"\n#ifdef CONFIG_KSU_SUSFS\n#include <linux/susfs_def.h>\n#endif\n#ifdef CONFIG_KSU_SUSFS_SUS_MOUNT\nextern bool susfs_is_current_ksu_domain(void);\nextern struct static_key_true susfs_is_sdcard_android_data_not_decrypted;\n#define CL_COPY_MNT_NS BIT(25)\n#endif',
        1
    )
    with open("fs/namespace.c", "w") as f:
        f.write(ns)

# Фикс для fs/proc/task_mmu.c
with open("fs/proc/task_mmu.c", "r") as f:
    mmu = f.read()
if "susfs_def.h" not in mmu:
    mmu = mmu.replace(
        '#include <asm/elf.h>',
        '#if defined(CONFIG_KSU_SUSFS_SUS_KSTAT) || defined(CONFIG_KSU_SUSFS_SUS_MAP) || defined(CONFIG_KSU_SUSFS_OPEN_REDIRECT)\n#include <linux/susfs_def.h>\n#endif\n#include <asm/elf.h>',
        1
    )
    with open("fs/proc/task_mmu.c", "w") as f:
        f.write(mmu)
EOF

    # Превентивный фикс отсутствия vmalloc.h в свежих версиях fs/susfs.c
    if [ -f "fs/susfs.c" ] && ! grep -q "linux/vmalloc.h" fs/susfs.c; then
        sed -i '1i #include <linux/vmalloc.h>' fs/susfs.c
    fi
fi

# 2. Используем чистый релизный GKI конфиг
echo "=== Генерация чистого gki_defconfig ==="
make gki_defconfig

# 3. Добавляем опции SukiSU-Nova (ветка builtin с ARM64_BRANCH_LINK), KPM и полный набор SUSFS
if [ "${NO_SUSFS:-0}" != "1" ]; then
    cat >> .config <<EOF
CONFIG_KPROBES=y
CONFIG_EXT4_FS=y
CONFIG_KPM=y
CONFIG_KSU=y
CONFIG_KSU_HACK_ARM64_BRANCH_LINK=y
CONFIG_KSU_SUSFS=y
CONFIG_KSU_SUSFS_SUS_PATH=y
CONFIG_KSU_SUSFS_SUS_MOUNT=y
CONFIG_KSU_SUSFS_SUS_KSTAT=y
CONFIG_KSU_SUSFS_TRY_UMOUNT=y
CONFIG_KSU_SUSFS_SPOOF_UNAME=y
CONFIG_KSU_SUSFS_ENABLE_LOG=y
CONFIG_KSU_SUSFS_HIDE_KSU_SUSFS_SYMBOLS=y
CONFIG_KSU_SUSFS_SPOOF_CMDLINE_OR_BOOTCONFIG=y
CONFIG_KSU_SUSFS_OPEN_REDIRECT=y
CONFIG_KSU_SUSFS_SUS_MAP=y
EOF
else
    cat >> .config <<EOF
CONFIG_KPROBES=y
CONFIG_EXT4_FS=y
CONFIG_KPM=y
CONFIG_KSU=y
CONFIG_KSU_HACK_ARM64_BRANCH_LINK=y
EOF
fi

# 4. Отключаем проблемные трассировщики
scripts/config --disable IRQSOFF_TRACER --disable PREEMPT_TRACER
make olddefconfig

# 5. Патч pahole
if [ -f "scripts/pahole-flags.sh" ]; then
    sed -i '/echo \${extra_paholeopt}/i if [ "${pahole_ver}" -ge "124" ]; then extra_paholeopt="${extra_paholeopt} --skip_encoding_btf_enum64"; fi' scripts/pahole-flags.sh
fi

# 6. Вырезаем проблемные вендорные модули NFC из сборки
scripts/config --disable CONFIG_OPLUS_NFC --disable CONFIG_NFC_PN557 --disable CONFIG_TMS_NFC_DEVICE
sed -i '/pn557/d; /tms/d; /oplus_nfc/d' drivers/nfc/Makefile 2>/dev/null || true
make olddefconfig

# 7. Проверяем, какие опции SUSFS и KSU реально попали в итоговый .config
echo "=== Итоговые опции KSU и SUSFS в .config ==="
grep -E "CONFIG_KSU" .config || true

# 8. Сборка GKI образов
echo "=== Сборка Image, Image.lz4 и Image.gz ==="
make -j$(nproc) Image Image.lz4 Image.gz

# 9. Копирование артефактов
echo "=== Копирование артефактов в output ==="
mkdir -p "$GITHUB_WORKSPACE/output"
cp arch/arm64/boot/Image* "$GITHUB_WORKSPACE/output/"
