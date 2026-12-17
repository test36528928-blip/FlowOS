#!/usr/bin/env bash
set -Eeuo pipefail

ROOT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
VERSION_FILE="${ROOT_DIR}/profile/VERSION"
VERSION="$(tr -d '[:space:]' < "${VERSION_FILE}")"
CHECK_ONLY="${1:-}"

[[ "${VERSION}" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || {
  echo "Invalid version in profile/VERSION: ${VERSION}" >&2
  exit 1
}

python - "${ROOT_DIR}" "${VERSION}" "${CHECK_ONLY}" <<'PY'
from pathlib import Path
import re
import sys

root = Path(sys.argv[1])
version = sys.argv[2]
check_only = sys.argv[3] == "--check"

def replace_one(path: Path, pattern: str, replacement: str, expected: int = 1) -> None:
    original = path.read_text(encoding="utf-8")
    updated, count = re.subn(pattern, replacement, original, count=0, flags=re.MULTILINE)
    if count != expected:
        raise SystemExit(f"{path.relative_to(root)}: expected {expected} matching version fields, found {count}")
    if check_only:
        if updated != original:
            raise SystemExit(f"Stale version metadata: {path.relative_to(root)}")
    else:
        path.write_text(updated, encoding="utf-8")

replace_one(
    root / "profile/profiledef.sh",
    r'^iso_version="[^"]*"$',
    f'iso_version="{version}"',
)
replace_one(
    root / "profile/airootfs/etc/os-release",
    r'^PRETTY_NAME="FlowOS [^"]*"$',
    f'PRETTY_NAME="FlowOS {version}"',
)
replace_one(
    root / "profile/airootfs/etc/os-release",
    r'^VERSION="[^"]*"$',
    f'VERSION="{version}"',
)
replace_one(
    root / "profile/airootfs/etc/os-release",
    r'^VERSION_ID=[^\n]*$',
    f'VERSION_ID={version}',
)
branding = root / "profile/airootfs/etc/calamares/branding/flowos/branding.desc"
replace_one(branding, r"^  version: '.*'$", f"  version: '{version}'")
replace_one(branding, r"^  shortVersion: '.*'$", f"  shortVersion: '{version}'")
replace_one(branding, r"^  versionedName: FlowOS .*?$", f"  versionedName: FlowOS {version}")
replace_one(branding, r"^  shortVersionedName: FlowOS .*?$", f"  shortVersionedName: FlowOS {version}")
PY
