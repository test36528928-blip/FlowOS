#!/usr/bin/env bash
set -Eeuo pipefail

ROOT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
VERSION_FILE="${ROOT_DIR}/profile/VERSION"
VERSION="$(tr -d '[:space:]' < "${VERSION_FILE}")"

[[ "${VERSION}" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || {
  echo "Invalid version in profile/VERSION: ${VERSION}" >&2
  exit 1
}

python - "${ROOT_DIR}" "${VERSION}" "${1:-}" <<'PY'
from pathlib import Path
import re
import sys

root = Path(sys.argv[1])
version = sys.argv[2]
check_only = sys.argv[3] == "--check"

targets = {
    root / "profile/profiledef.sh": (
        r'^iso_version="[^"]*"$',
        f'iso_version="{version}"',
    ),
    root / "profile/airootfs/etc/os-release": (
        r'^PRETTY_NAME="FlowOS [^"]*"$',
        f'PRETTY_NAME="FlowOS {version}"',
    ),
}
os_release = root / "profile/airootfs/etc/os-release"
targets[os_release] = (
    r'^VERSION="[^"]*"$',
    f'VERSION="{version}"',
)
targets[os_release] = (
    r'^(?:PRETTY_NAME|VERSION|VERSION_ID)=.*$',
    None,
)

for path, (pattern, replacement) in list(targets.items()):
    text = path.read_text(encoding="utf-8")
    if path == os_release:
        lines = text.splitlines()
        updated = []
        for line in lines:
            if line.startswith("PRETTY_NAME="):
                updated.append(f'PRETTY_NAME="FlowOS {version}"')
            elif line.startswith("VERSION="):
                updated.append(f'VERSION="{version}"')
            elif line.startswith("VERSION_ID="):
                updated.append(f'VERSION_ID={version}')
            else:
                updated.append(line)
        new_text = "\n".join(updated) + "\n"
    else:
        new_text, count = re.subn(pattern, replacement, text, flags=re.MULTILINE)
        if count != 1:
            raise SystemExit(f"Expected one version field in {path}, found {count}")
    if check_only:
        if new_text != text:
            raise SystemExit(f"Version metadata is stale: {path.relative_to(root)}")
    else:
        path.write_text(new_text, encoding="utf-8")

branding = root / "profile/airootfs/etc/calamares/branding/flowos/branding.desc"
text = branding.read_text(encoding="utf-8")
new_text, count = re.subn(
    r"^  (version|shortVersion): '.*'$",
    lambda m: f"  {m.group(1)}: '{version}'",
    text,
    flags=re.MULTILINE,
)
if count != 2:
    raise SystemExit(f"Expected two branding version fields, found {count}")
new_text = re.sub(
    r"^  (versionedName|shortVersionedName): FlowOS .*?$",
    lambda m: f"  {m.group(1)}: FlowOS {version}",
    new_text,
    flags=re.MULTILINE,
)
if check_only:
    if new_text != text:
        raise SystemExit("Calamares branding version is stale")
else:
    branding.write_text(new_text, encoding="utf-8")
PY
