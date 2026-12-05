#!/system/bin/sh
# KernelSU Manager Action button: display live status of pkr110_yukire features.

MODDIR="${0%/*}"
. "${MODDIR}/lib/common.sh"

load_config "$MODDIR"

echo "=== PKR110 yukire Companion ==="
echo "Device:  $(getprop ro.product.model) (prj=$(getprop ro.boot.prjname))"
echo "Kernel:  $(uname -r)"
echo "RAM:     MemTotal=$(get_mem_total_kb 2>/dev/null || echo '?') KiB (tier=$(get_physical_ram_mb 2>/dev/null || echo '?') MiB)"
echo "Config:  $CONFIG_FILE"
echo ""

for script in "${MODDIR}"/features/[0-9][0-9]-*.sh; do
    [ -f "$script" ] || continue
    . "$script"
    base="${script##*/}"
    feat="${base#[0-9][0-9]-}"
    feat="${feat%.sh}"
    fn="feature_${feat}_status"
    if command -v "$fn" >/dev/null 2>&1; then
        "$fn"
        echo ""
    fi
done

if [ -f "$LOG_FILE" ]; then
    echo "=== Recent Log ($LOG_FILE) ==="
    tail -n 20 "$LOG_FILE" 2>/dev/null
fi
