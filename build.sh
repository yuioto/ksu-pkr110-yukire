#!/usr/bin/env bash
set -euo pipefail
umask 022

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
MOD_DIR="${ROOT_DIR}/module"
DIST_DIR="${ROOT_DIR}/dist"

VERSION="$(awk -F= '/^version=/{print $2; exit}' "${MOD_DIR}/module.prop")"
MOD_ID="$(awk -F= '/^id=/{print $2; exit}' "${MOD_DIR}/module.prop")"
OUT_ZIP="${DIST_DIR}/${MOD_ID}-${VERSION}.zip"

mkdir -p "${DIST_DIR}"
rm -f "${OUT_ZIP}"

python3 - "${MOD_DIR}" "${OUT_ZIP}" <<'PY'
import os
import sys
import zipfile

mod_dir, out_zip = sys.argv[1], sys.argv[2]

with zipfile.ZipFile(out_zip, "w", compression=zipfile.ZIP_DEFLATED, compresslevel=9) as zf:
    for root, dirs, files in os.walk(mod_dir):
        dirs.sort()
        files.sort()
        for name in files:
            full_path = os.path.join(root, name)
            rel_path = os.path.relpath(full_path, mod_dir).replace(os.sep, "/")
            info = zipfile.ZipInfo(rel_path)
            info.compress_type = zipfile.ZIP_DEFLATED
            # Preserve executable bit for shell scripts inside zip
            mode = 0o755 if rel_path.endswith(".sh") else 0o644
            info.external_attr = (0o100000 | mode) << 16
            with open(full_path, "rb") as f:
                zf.writestr(info, f.read())

print(f"Built {out_zip} ({os.path.getsize(out_zip)} bytes)")
PY
