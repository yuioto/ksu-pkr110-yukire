#!/system/bin/sh
# Clean up persistent swapfile, loop device, and runtime state on module uninstall.

MODDIR="${0%/*}"
. "${MODDIR}/lib/common.sh"

load_config "$MODDIR"

for script in "${MODDIR}"/features/[0-9][0-9]-*.sh; do
    [ -f "$script" ] || continue
    . "$script"
    base="${script##*/}"
    feat="${base#[0-9][0-9]-}"
    feat="${feat%.sh}"
    fn="feature_${feat}_uninstall"
    if command -v "$fn" >/dev/null 2>&1; then
        "$fn" 2>/dev/null || true
    fi
done

rm -rf "$STATE_DIR"
exit 0
