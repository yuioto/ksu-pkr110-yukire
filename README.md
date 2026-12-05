# ksu-pkr110-yukire

KernelSU companion module (`pkr110_yukire`) for **OnePlus Ace 5 Pro (`PKR110` / `hummer` / `24811`)** running **ColorOS 17** with the custom **`yukire`** kernel.

Designed with a modular `features/NN-<name>.sh` architecture so PKR110 + `yukire` kernel changes requiring userspace coordination can be added cleanly as independent feature modules.

## Architecture

```text
module/
├── module.prop            # Module metadata (id=pkr110_yukire)
├── customize.sh           # PKR110/24811 guard, persistent config init, permissions
├── post-fs-data.sh        # Modular dispatcher for feature_<name>_post_fs_data hooks
├── service.sh             # Modular dispatcher for feature_<name>_service hooks
├── action.sh              # KernelSU Manager "Action" live diagnostics
├── uninstall.sh           # Feature teardown and /data/adb/pkr110_yukire cleanup
├── config.default.sh      # Default configuration template
├── lib/common.sh          # Shared logging, sysfs helpers, device/RAM checks
└── features/              # Modular features (NN-<feature>.sh)
```

To add a companion feature, place `module/features/NN-<feature>.sh` exporting any subset of:
- `feature_<feature>_post_fs_data`
- `feature_<feature>_service`
- `feature_<feature>_status`
- `feature_<feature>_uninstall`

## Build & Install

```bash
umask 022
./build.sh
```

Flash the generated `.zip` under `dist/` in **KernelSU Manager** and reboot.

## License

Licensed under the [Mozilla Public License Version 2.0](LICENSE).
