# Configuration for pkr110_yukire (OnePlus Ace 5 Pro / yukire kernel)
# Persisted at /data/adb/pkr110_yukire/config.sh across module upgrades.

# --- Feature toggles (1=enabled, 0=disabled) ---
FEATURE_ZSWAP=1

# --- zswap + backing swap settings ---
# Backing swap size in MiB, or "auto" to match physical RAM size (e.g. 16384 MiB on 16 GB PKR110).
ZSWAP_SWAP_SIZE_MB="auto"

# Minimum free space (MiB) that must remain on /data after allocating the swapfile.
ZSWAP_MIN_FREE_MB=4096

# Backing swapfile location (kept under /data/adb, outside ColorOS's /data/nandswap which is wiped on boot).
ZSWAP_SWAPFILE="/data/adb/pkr110_yukire/swapfile"

# Priority for the zswap backing swap device.
ZSWAP_SWAP_PRIO=100

# Require LOOP_SET_DIRECT_IO on the backing loop device to avoid double caching / reclaim deadlocks.
ZSWAP_REQUIRE_DIO=1

# zswap kernel parameters (/sys/module/zswap/parameters/*)
ZSWAP_COMPRESSOR="zstd"
ZSWAP_ZPOOL="zsmalloc"
ZSWAP_MAX_POOL_PERCENT=25
ZSWAP_ACCEPT_THRESHOLD_PERCENT=90
ZSWAP_SAME_FILLED_PAGES="Y"
ZSWAP_EXCLUSIVE_LOADS="Y"

# Tear down ColorOS zram0 & hybridswap after the backing swap is online (recommended when zswap is active).
ZSWAP_DISABLE_COLOROS_ZRAM=1

# VM & OPlus swappiness tuning applied after zswap activation (set empty to leave untouched).
ZSWAP_VM_PAGE_CLUSTER=0
ZSWAP_VM_SWAPPINESS=80
ZSWAP_OPLUS_VM_SWAPPINESS=80
ZSWAP_OPLUS_DIRECT_SWAPPINESS=60

# Wait timeouts (seconds) during boot_completed synchronization with init.oplus.nandswap.sh.
BOOT_WAIT_TIMEOUT=180
OPLUS_SWAP_WAIT_TIMEOUT=30
