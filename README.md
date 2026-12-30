# omni-boot toolchain (uki_builder2 v2)

Portable boot: one UKI boots ANY rootfs found on ANY drive under `/images/`.

## Files

| File                  | What it does |
|-----------------------|--------------|
| `config.sh`           | Build config: UKI name, output dir, kernel cmdline |
| `build.sh`            | Builds `omni-boot.efi` + exports `addons/` (modules+firmware) |
| `hooks/rootfs_hook`   | initramfs logic: drive scan, LUKS, menu, overlay/fs-aware mount |
| `install/rootfs_hook` | mkinitcpio install script (binaries + fs kernel modules) |
| `mkinitcpio-rootfs.conf` | initramfs preset (HW modules + hook list) |

## Usage

```sh
./build.sh linux-cachyos          # build UKI + addons into deploy/
```

Deploy:
1. `deploy/omni-boot.efi` -> EFI partition, boot it from firmware/efibootmgr.
2. `deploy/addons/` -> root of boot drive (`/addons/modules/<kver>`).
3. Rootfs images/dirs -> `/images/` on any connected drive.

## Boot menu (in initramfs)

- `u` unlock a LUKS partition, `o` toggle snapshot/persistent,
  `m` toggle exposing host drive at `/mnt/host_device`, `r` rescan, `s` shell.
- `*.sqfs` entries always boot in snapshot mode (read-only squashfs + tmpfs overlay).

Host drive handling:

- The host drive cannot be unmounted while the image is booted from it (loop
  backing file / bind mount pin the mount). Unexposed means *not moved into the
  new root*; it stays mounted as image backing.
- Snapshot mode mounts the host drive **read-only** (loop attached with `-r`,
  inner LUKS opened `--readonly`) and puts `/` on a tmpfs overlay
  (`OVERLAY_SIZE`, default 50% RAM). Persistent mode mounts it read-write.
- `.img` partition pick: first partition whose filesystem has `/etc` or `/usr`
  (probed read-only), else first LUKS partition, else first non-swap partition,
  else whole-device filesystem (superfloppy).
- Inner LUKS passphrase gets `LUKS_TRIES` (3) attempts, then back to the menu.

## Making the firmware/bootloader pick up the UKI

**Portable USB stick (recommended for this tool)** — the removable-media
fallback path. Firmware boots it on any machine with zero NVRAM entries:

```sh
# on the stick's ESP:
sudo cp deploy/omni-boot.efi /EFI/BOOT/BOOTX64.EFI
```

File MUST be named exactly `BOOTX64.EFI` (FAT is case-insensitive).
WARNING: doing this on your installed system's ESP shadows its existing
bootloader — only use `BOOTX64.EFI` on dedicated boot media.

**Installed system ESP:**

```sh
sudo cp deploy/omni-boot.efi /boot/EFI/Linux/   # systemd-boot auto-scans EFI/Linux/
```

Or create a firmware entry directly (UKIs are bootable as-is):

```sh
sudo efibootmgr --create --disk /dev/nvme0n1 --part 1 \
    --label 'Omni-Boot' --loader '\EFI\Linux\omni-boot.efi'
```

## Filesystem support

Runtime (hook, fs-aware mount via blkid): ext4, btrfs, xfs, f2fs, vfat, exfat,
ntfs3, udf, iso9660, squashfs, hfsplus, jfs.

## Kernel cmdline

Tuned in `config.sh` (`KERNEL_CMDLINE`, mykyosinstaller-inspired):
`nowatchdog tsc=reliable mitigations=off mce=off audit=0 preempt=lazy
transparent_hugepage=madvise iommu=pt zswap.max_pool_percent=50 ...`
Edit there; rebuild required.

## Runtime I/O tuning

`hooks/rootfs_hook` applies `IO_SCHEDULER="mq-deadline"` (only where the
block queue advertises it) and `READ_AHEAD_KB=64` to all non-rotational
`/sys/block/*` queues (`queue/rotational` 0; spinning disks are skipped).
It runs before the first scan and again on every scan + right before
the root mount, so a LUKS mapper unlocked from the menu, a drive plugged in
later, or an inner loop/dm device all get tuned before being mounted.
A freshly unlocked dm mapping (menu unlock, or an inner-image LUKS) gets the
same 64 KB readahead pinned immediately by `tune_dm_dev` — dm nodes have no
scheduler of their own and can report rotational=1 depending on the backing
disk, so the generic non-rotational tuning would skip them.
Tunables live in `hooks/rootfs_hook` (the hook cannot source `config.sh`
inside initramfs) — edit there, then rebuild.
Boot-time only by design: no userspace rule is installed, so the booted
distro's udev rules own the queues after switch_root.

## Notes

- `build.sh` injects its hooks via `MKINITCPIO_HOOKS/INSTALL` env vars —
  no copying into `/etc/initcpio` anymore. (`-D`/`--hookdir` REPLACES
  mkinitcpio's search paths and breaks stock hooks — do not use.)
- Rule: never `((x++))` under `set -e` (dvdtest lesson) — all counters use `$((x + 1))`.

## License

GPL-3. See `LICENSE` for the full text.
