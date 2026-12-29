#!/bin/bash
# ==============================================================================
# build.sh - Omni-boot UKI builder (v2)
# Builds a unified kernel image that boots ANY rootfs (.img / dir / .sqfs)
# found under /images on any connected drive, with LUKS + overlay support.
#
# Usage:  ./build.sh [kernel-pkg]        (default: linux, e.g. linux-cachyos)
# ==============================================================================
set -euo pipefail

SCRIPT_DIR=$(dirname "$(readlink -f "$0")")
# Always run from the project root: deploy/ and hooks/ paths are relative.
cd "$SCRIPT_DIR"
# shellcheck source=config.sh
source "${SCRIPT_DIR}/config.sh"

KERNEL_PKG=${1:-"linux"}

# --- Dependency check ---
for cmd in mkinitcpio ukify file rsync; do
    command -v "$cmd" &>/dev/null || { echo "Error: $cmd missing"; exit 1; }
done

# --- Kernel detection ---
KERNEL_IMAGE="/boot/vmlinuz-${KERNEL_PKG}"
if [ ! -f "$KERNEL_IMAGE" ]; then
    echo "Error: kernel not found at $KERNEL_IMAGE"
    echo "Available kernels (pass the suffix as the argument):"
    for k in /boot/vmlinuz-*; do
        [ -f "$k" ] && echo "  ${k#/boot/vmlinuz-}"
    done
    exit 1
fi

# Exact kernel release (e.g. 6.12.4-cachyos) straight from the image header,
# so we build initramfs + export modules for precisely this binary.
TARGET_KVER=$(file -bL "$KERNEL_IMAGE" | sed -n 's/.*version \([^ ]\+\).*/\1/p')
[ -n "$TARGET_KVER" ] || { echo "Error: could not extract kver from $KERNEL_IMAGE"; exit 1; }

echo "===================================================="
echo "  OMNI-BUILDER v2"
echo "===================================================="
echo "  Kernel pkg:     $KERNEL_PKG"
echo "  Kernel release: $TARGET_KVER"
echo "  Output:         $PWD/$OUTPUT_DIR"
echo "  Cmdline:        $KERNEL_CMDLINE"
echo "===================================================="

rm -rf "$OUTPUT_DIR"
mkdir -p "$OUTPUT_DIR"

INITRAMFS_TMP="/tmp/initramfs-rootfs.img"
# mkinitcpio runs as root -> initramfs is root-owned -> cleanup needs sudo too.
trap 'sudo rm -f "$INITRAMFS_TMP"' EXIT

# --- [1/4] Initramfs ---
# Prepend our hooks/install dirs via env override (mkinitcpio reads them at
# startup). Using -D instead would REPLACE the search paths and break
# the stock hooks (base, udev, keyboard...).
echo "-> [1/4] Generating initramfs (Omni-Scanner)..."
sudo env \
    MKINITCPIO_HOOKS="${SCRIPT_DIR}/hooks:/etc/initcpio/hooks:/usr/lib/initcpio/hooks" \
    MKINITCPIO_INSTALL="${SCRIPT_DIR}/install:/etc/initcpio/install:/usr/lib/initcpio/install" \
    mkinitcpio -c "${SCRIPT_DIR}/mkinitcpio-rootfs.conf" \
    -g "$INITRAMFS_TMP" \
    -k "$TARGET_KVER" > /dev/null

# --- [2/4] UKI ---
echo "-> [2/4] Packing UKI..."
sudo ukify build \
    --linux="$KERNEL_IMAGE" \
    --initrd="$INITRAMFS_TMP" \
    --cmdline="$KERNEL_CMDLINE" \
    --uname="$TARGET_KVER" \
    --output="$OUTPUT_DIR/$UKI_NAME"

# --- [3/4] Modules (the nerves) ---
echo "-> [3/4] Exporting kernel modules..."
SRC_MOD="/usr/lib/modules/$TARGET_KVER"
[ -d "$SRC_MOD" ] || SRC_MOD="/lib/modules/$TARGET_KVER"
[ -d "$SRC_MOD" ] || { echo "CRITICAL: modules for $TARGET_KVER not found!"; exit 1; }

mkdir -p "$OUTPUT_DIR/addons/modules" "$OUTPUT_DIR/addons/firmware"
rsync -a "$SRC_MOD" "$OUTPUT_DIR/addons/modules/"

# --- [4/4] Firmware ---
echo "-> [4/4] Exporting firmware..."
# Trim only dead-weight NIC firmware; do NOT trim GPU firmware - the addons
# folder gets bind-mounted into rootfs images that may lack drivers.
rsync -a --exclude=netronome --exclude=liquidio \
      /lib/firmware/ "$OUTPUT_DIR/addons/firmware/"

echo "===================================================="
echo "  BUILD COMPLETE"
echo "===================================================="
echo "1. Copy 'deploy/$UKI_NAME' to the ESP:"
echo "     Portable USB stick (plug+boot anywhere, no NVRAM entry needed):"
echo "       <stick ESP>/EFI/BOOT/BOOTX64.EFI    <- firmware fallback path,"
echo "          file MUST be named exactly BOOTX64.EFI (FAT is case-insensitive)"
echo "     Installed system ESP:"
echo "       /boot/EFI/Linux/$UKI_NAME           <- systemd-boot auto-scans EFI/Linux/"
echo "       ...or pick any path from the firmware boot menu / efibootmgr below"
echo "2. Manual firmware entry (if no bootloader):"
echo "     sudo efibootmgr --create --disk /dev/<DISK> --part <ESP_PART> \\"
echo "         --label 'Omni-Boot' --loader '\\EFI\\Linux\\omni-boot.efi'"
echo "3. Copy 'deploy/addons' to the ROOT of the boot drive"
echo "     -> /addons/modules/$TARGET_KVER"
echo "4. Drop rootfs images into /images/ on any drive."
echo "===================================================="
