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
- **Zero-gap handover**: Configures zswap parameters (`zstd` / `zsmalloc` / `exclusive_loads`), brings the new backing swapfile online (`mkswap` + `swapon -p 100`) first, and only then enables `zswap` (`enabled=Y`) and disables OPlus `hybridswap` (`/sys/block/zram0/hybridswap_enable=0`) + `swapoff /dev/block/zram0` + `reset`. If swapfile activation ever fails, `zswap` stays disabled (`enabled=N`) and stock ColorOS `zram0` stays untouched without stacking.
- **VM & OPlus swappiness tuning**: Sets `vm.page-cluster=0`, `vm.swappiness=80`, and `/proc/oplus_mem/swappiness_para` (`vm_swappiness=80`, `direct_swappiness=60`).

### `20-mglru`: MGLRU Full ARM64 Mode + Working-Set Thrashing Protection

ColorOS 17 leaves `oplus_bsp_mglru_opt` disabled in config, Qualcomm's `init.target.rc` only sets `/sys/kernel/mm/lru_gen/enabled` to `0x0001` (core only), and `min_ttl_ms` remains `0` (no thrashing protection):

- Enables `0x0003` (`core + page-table walk`, the full ARM64 capability mask; bit `0x0004` non-leaf PMD young is x86-only and automatically masked out by the kernel on ARM64).
- Sets `min_ttl_ms=1000` (protects working-set pages accessed within the last 1 second from premature eviction, reducing `workingset_refault_file` file-cache thrashing under heavy `zswap` pressure).

### `30-net`: BBR + `fq` Network Congestion Control

The GKI kernel already ships with `CONFIG_TCP_CONG_BBR=y` and `CONFIG_NET_SCH_FQ=y`, but defaults to `cubic`:

- Sets `/proc/sys/net/core/default_qdisc` to `fq` and `/proc/sys/net/ipv4/tcp_congestion_control` to `bbr` in both `post-fs-data` (so newly brought-up `wlan0`/`rmnet_data*` interfaces inherit `fq` pacing) and `late_start service` (in case ColorOS init overrides sysctls during boot).
- Gracefully validates `tcp_available_congestion_control` before switching and restores stock `cubic` / `fq_codel` on uninstall.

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
    ├── 10-zswap.sh        # zswap + native F2FS swapfile + ColorOS zram teardown
    ├── 20-mglru.sh        # MGLRU 0x0003 + 1000ms min_ttl_ms thrashing protection
    └── 30-net.sh          # BBR TCP congestion control + fq default qdisc
```

To add a new companion feature, add `module/features/NN-<feature>.sh` exporting any subset of:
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
| `FEATURE_MGLRU` | `1` | Enable/disable the `20-mglru` feature |
| `MGLRU_ENABLED` | `"0x0003"` | `/sys/kernel/mm/lru_gen/enabled` bitmask (`0x0003` = full ARM64 MGLRU) |
| `MGLRU_MIN_TTL_MS` | `1000` | `/sys/kernel/mm/lru_gen/min_ttl_ms` working-set protection (ms) |
| `FEATURE_NET` | `1` | Enable/disable the `30-net` feature |
| `NET_DEFAULT_QDISC` | `"fq"` | `/proc/sys/net/core/default_qdisc` (`fq` pairs with BBR pacing) |
| `NET_TCP_CONG` | `"bbr"` | `/proc/sys/net/ipv4/tcp_congestion_control` (`bbr` or stock `cubic`) |

## Build & Install

```bash
umask 022
./build.sh
# Output: dist/pkr110_yukire-v0.2.2.zip
```

1. Flash `dist/pkr110_yukire-v0.2.2.zip` in **KernelSU Manager** (safe to install either before or after flashing the `yukire` zswap kernel).
2. Reboot.
3. Tap **Action** in KernelSU Manager (or inspect `/data/adb/pkr110_yukire/pkr110_yukire.log`) to verify zswap, `/proc/swaps`, native F2FS swapfile status, MGLRU parameters, BBR + `fq` networking, and `zram0` teardown.

## License

Licensed under the [Mozilla Public License Version 2.0](LICENSE).
