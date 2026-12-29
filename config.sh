#!/bin/bash
# ==============================================================================
# config.sh - Single source of truth for the omni-boot UKI builder.
# Sourced by build.sh.
# Runtime-side tuning (mount opts, I/O scheduler) lives in hooks/rootfs_hook,
# because /config.sh is not visible inside initramfs.
# ==============================================================================

# --- UKI identity ---
UKI_NAME="omni-boot.efi"
OUTPUT_DIR="deploy"

# --- Kernel cmdline (inspired by mykyosinstaller, portable subset) ---
# Tune to taste. 'mitigations=off' etc. are fine for YOUR machines,
# re-enable if the stick gets handed to strangers.
KERNEL_CMDLINE="rw quiet \
nowatchdog \
no_timer_check \
tsc=reliable clocksource=tsc \
random.trust_cpu=on \
mitigations=off \
mce=off \
audit=0 \
preempt=lazy \
rcutree.rcu_normal_wake_from_gp=1 \
transparent_hugepage=madvise \
split_lock_detect=off \
iommu=pt \
mem_sleep_default=deep \
zswap.max_pool_percent=50 \
zswap.shrinker_enabled=0 \
processor.ignore_ppc=1"

