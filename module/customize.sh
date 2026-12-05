#!/system/bin/sh
# KernelSU installer hook (sourced by ksud; do not call exit).

. "${MODPATH}/lib/common.sh"

ui_print "=============================================="
ui_print "  PKR110 yukire Companion (pkr110_yukire)"
ui_print "=============================================="

if ! is_pkr110_device; then
    abort "! Unsupported device: model=$(getprop ro.product.model), prj=$(getprop ro.boot.prjname). Expected PKR110 (24811)."
fi

ui_print "- Device: $(getprop ro.product.model) (prj=$(getprop ro.boot.prjname))"
ui_print "- Kernel: $(uname -r)"

RAM_MB="$(get_physical_ram_mb 2>/dev/null || echo unknown)"
ui_print "- Detected RAM tier: ${RAM_MB} MiB (default zswap backing swap size)"

if ! is_yukire_kernel; then
    ui_print "! Notice: yukire kernel not currently booted; features will auto-enable once flashed."
fi

if [ ! -e /sys/module/zswap/parameters/enabled ]; then
    ui_print "! Notice: /sys/module/zswap not present on current kernel."
    ui_print "  Stock ColorOS swap will remain untouched until yukire zswap kernel is booted."
fi

init_state_dir
if [ ! -f "$CONFIG_FILE" ]; then
    cp "${MODPATH}/config.default.sh" "$CONFIG_FILE"
    chmod 0600 "$CONFIG_FILE"
    ui_print "- Created default config: $CONFIG_FILE"
else
    ui_print "- Preserved existing config: $CONFIG_FILE"
fi

set_perm_recursive "$MODPATH" 0 0 0755 0644
set_perm "${MODPATH}/post-fs-data.sh" 0 0 0755
set_perm "${MODPATH}/service.sh" 0 0 0755
set_perm "${MODPATH}/action.sh" 0 0 0755
set_perm "${MODPATH}/uninstall.sh" 0 0 0755
for f in "${MODPATH}"/lib/*.sh "${MODPATH}"/features/*.sh; do
    [ -f "$f" ] && set_perm "$f" 0 0 0755
done

ui_print "- Installation complete. Reboot to apply."
