#!/usr/bin/env bash
set -Eeuo pipefail

ROOT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
PROFILE_DIR="${ROOT_DIR}/profile"
AIROOTFS="${PROFILE_DIR}/airootfs"

fail() {
  printf 'ERROR: %s\n' "$*" >&2
  exit 1
}

bash "${ROOT_DIR}/scripts/set-version.sh" --check

profile_version="$(sed -n 's/^iso_version="\([^"]*\)"/\1/p' "${PROFILE_DIR}/profiledef.sh")"
os_version="$(sed -n 's/^VERSION_ID=//p' "${AIROOTFS}/etc/os-release" | tr -d '"')"
branding_version="$(sed -n "s/^  shortVersion: '\([^']*\)'/\1/p" "${AIROOTFS}/etc/calamares/branding/flowos/branding.desc")"

[[ -n "${profile_version}" ]] || fail "iso_version is missing from profile/profiledef.sh"
[[ "${profile_version}" == "${os_version}" ]] || fail "profile version (${profile_version}) differs from os-release (${os_version})"
[[ "${profile_version}" == "${branding_version}" ]] || fail "profile version (${profile_version}) differs from Calamares branding (${branding_version})"

bash -n "${PROFILE_DIR}/profiledef.sh"
bash -n "${ROOT_DIR}/scripts/set-version.sh"
bash -n "${ROOT_DIR}/scripts/validate-profile.sh"
bash -n "${AIROOTFS}/usr/local/bin/choose-mirror"
bash -n "${AIROOTFS}/root/.automated_script.sh"
shellcheck -S error "${PROFILE_DIR}/profiledef.sh" "${ROOT_DIR}/scripts/set-version.sh" "${ROOT_DIR}/scripts/validate-profile.sh" "${AIROOTFS}/usr/local/bin/choose-mirror" "${AIROOTFS}/root/.automated_script.sh"

python - "${AIROOTFS}/etc/calamares" <<'PY'
import pathlib
import sys
import yaml

root = pathlib.Path(sys.argv[1])
files = [root / "settings.conf", root / "branding" / "flowos" / "branding.desc"]
files += sorted((root / "modules").glob("*.conf"))

for path in files:
    with path.open(encoding="utf-8") as stream:
        yaml.safe_load(stream)
    print(f"YAML OK: {path.relative_to(root)}")
PY

grep -Fxq "calamares" "${PROFILE_DIR}/packages.x86_64" ||
  fail "Calamares is missing from packages.x86_64"

mapfile -t packages < <(sed -e 's/#.*$//' -e '/^[[:space:]]*$/d' "${PROFILE_DIR}/packages.x86_64")
(("${#packages[@]}" > 0)) || fail "profile/packages.x86_64 is empty"
if ! pacman --config "${PROFILE_DIR}/pacman.conf" -Sp --noconfirm "${packages[@]}" >/tmp/flowos-pacman-plan.txt 2>/tmp/flowos-pacman-errors.txt; then
  cat /tmp/flowos-pacman-errors.txt >&2
  fail "the x86_64 package manifest cannot be resolved from the configured repositories; Calamares must be supplied by a configured signed package repository or a reproducible package build before ISO creation"
fi

[[ ! -e "${AIROOTFS}/etc/systemd/system/multi-user.target.wants/sshd.service" ]] ||
  fail "sshd is still enabled by default in the live image"

grep -Eq '^PasswordAuthentication no$' "${AIROOTFS}/etc/ssh/sshd_config.d/10-archiso.conf" ||
  fail "SSH password authentication must remain disabled"
grep -Eq '^PermitRootLogin no$' "${AIROOTFS}/etc/ssh/sshd_config.d/10-archiso.conf" ||
  fail "SSH root login must remain disabled"

printf 'FlowOS profile validation passed. Version: %s\n' "${profile_version}"
