# ksu-pkr110-yukire

KernelSU companion module (`pkr110_yukire`) for **OnePlus Ace 5 Pro (`PKR110` / `hummer` / `24811`)** running **ColorOS 17** with the custom **`yukire`** kernel.

Designed with a modular `features/NN-<name>.sh` architecture so future PKR110 + `yukire` kernel changes requiring userspace coordination can be added cleanly alongside existing features.

## Features

### `10-zswap`: zswap + RAM-sized Native F2FS Swapfile

Coordinates userspace swap with the `yukire` kernel's built-in `zswap` (`zstd` + `zsmalloc` + `exclusive_loads`):

- **Safe ColorOS boot ordering**: Waits for `sys.boot_completed=1` and `/product/bin/init.oplus.nandswap.sh` (`sys.oplus.nandswap.init=true`, service `stopped`) before switching swap, eliminating races with ColorOS `hybridswap` initialization.
- **Graceful kernel detection**: Checks `/sys/module/zswap/parameters/enabled`; if not present (for example before flashing the `yukire` zswap kernel), logs a notice and leaves stock ColorOS `zram0`/`hybridswap` untouched.
- **RAM-sized backing swap (`auto`)**: Automatically detects physical RAM tier from `MemTotal` (e.g. `16384 MiB` on the 16 GB PKR110, `12288 MiB` on 12 GB, `24576 MiB` on 24 GB), overridable via config.
- **Native F2FS swapfile (deadlock-free direct bdev I/O)**: Allocates `/data/adb/pkr110_yukire/swapfile` (outside ColorOS's `/data/nandswap`, which `init.oplus.nandswap.rc` wipes on every boot), pins blocks via `/product/bin/nandswap_tool -s1` (`F2FS_IOC_SET_PIN_FILE`), preallocates section-aligned extents with `fallocate`, and activates swap **directly** via `swapon` (`f2fs_swap_activate()`). Swap I/O submits raw BIOs straight to `/dev/block/dm-19` (`userdata` `dm-default-key` hardware encryption) without going through a `loop` device or F2FS write/checkpoint locks, preventing `f2fs_ckpt` ↔ `loop` ↔ `kswapd0` reclaim deadlocks under heavy memory pressure.
- **Zero-gap handover**: Brings the new backing swapfile online (`mkswap` + `swapon -p 100`) **before** disabling OPlus `hybridswap` (`/sys/block/zram0/hybridswap_enable=0`), running `swapoff /dev/block/zram0`, and resetting `zram0`.
- **VM & OPlus swappiness tuning**: Sets `vm.page-cluster=0`, `vm.swappiness=80`, and `/proc/oplus_mem/swappiness_para` (`vm_swappiness=80`, `direct_swappiness=60`).

## Architecture

```text
module/
├── module.prop            # Module metadata (id=pkr110_yukire)
├── customize.sh           # PKR110/24811 guard, persistent config init, permissions
├── post-fs-data.sh        # Modular dispatcher for feature_<name>_post_fs_data hooks
├── service.sh             # Modular dispatcher for feature_<name>_service hooks
├── action.sh              # KernelSU Manager "Action" live diagnostics
├── uninstall.sh           # Clean swapoff, loop detach, and /data/adb/pkr110_yukire cleanup
├── config.default.sh      # Default configuration template
├── lib/common.sh          # Shared logging, sysfs helpers, device/RAM checks
└── features/
    └── 10-zswap.sh        # zswap + Direct-IO swapfile + ColorOS zram teardown
```

To add a new companion feature, add `module/features/20-<feature>.sh` exporting any subset of:
- `feature_<feature>_post_fs_data`
- `feature_<feature>_service`
- `feature_<feature>_status`
- `feature_<feature>_uninstall`

## Configuration

User settings persist across module upgrades at `/data/adb/pkr110_yukire/config.sh` (copied from `module/config.default.sh` on first install). Key options:

| Variable | Default | Description |
| --- | --- | --- |
| `FEATURE_ZSWAP` | `1` | Enable/disable the `10-zswap` feature |
| `ZSWAP_SWAP_SIZE_MB` | `"auto"` | Backing swap size in MiB, or `"auto"` for physical RAM size |
| `ZSWAP_MIN_FREE_MB` | `4096` | Minimum free headroom on `/data` required before allocating swapfile |
| `ZSWAP_MAX_POOL_PERCENT` | `25` | Max RAM percentage for zswap compressed pool |
| `ZSWAP_COMPRESSOR` | `"zstd"` | zswap compression algorithm |
| `ZSWAP_ZPOOL` | `"zsmalloc"` | zswap zpool allocator |
| `ZSWAP_DISABLE_COLOROS_ZRAM` | `1` | Disable ColorOS `zram0` and `hybridswap` after backing swap is online |
| `ZSWAP_VM_SWAPPINESS` | `80` | `/proc/sys/vm/swappiness` |
| `ZSWAP_OPLUS_VM_SWAPPINESS` | `80` | `vm_swappiness` in `/proc/oplus_mem/swappiness_para` |
| `ZSWAP_OPLUS_DIRECT_SWAPPINESS` | `60` | `direct_swappiness` in `/proc/oplus_mem/swappiness_para` |

## Build & Install

```bash
umask 022
./build.sh
# Output: dist/pkr110_yukire-v0.1.1.zip
```

1. Flash `dist/pkr110_yukire-v0.1.1.zip` in **KernelSU Manager** (safe to install either before or after flashing the `yukire` zswap kernel).
2. Reboot.
3. Tap **Action** in KernelSU Manager (or inspect `/data/adb/pkr110_yukire/pkr110_yukire.log`) to verify zswap, `/proc/swaps`, native F2FS swapfile status, and `zram0` teardown.

## License

Licensed under the [Mozilla Public License Version 2.0](LICENSE).
