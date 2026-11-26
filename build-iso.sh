#!/usr/bin/env bash
set -euo pipefail
umask 077

usage() {
    printf '%s\n' 'Usage: ./build-iso.sh INPUT.iso [OUTPUT.iso]' \
        'Requires xorriso, Python 3, and OpenSSL. Reads secrets.env beside this script.' \
        'The output ISO contains recoverable Wi-Fi credentials.'
}

if [[ ${1:-} == --help ]]; then
    usage
    exit 0
fi
if (( $# < 1 || $# > 2 )); then
    usage >&2
    exit 2
fi

exec python3 - "$(dirname -- "${BASH_SOURCE[0]}")" "$@" <<'PY'
import hashlib
import os
from pathlib import Path
import re
import shlex
import subprocess
import sys
import tempfile

BOOT_ARGS = "auto=true priority=critical preseed/file=/cdrom/preseed.cfg"
BIOS_CONFIG = "isolinux/txt.cfg"
UEFI_CONFIG = "boot/grub/grub.cfg"
ISO_INFO = ".disk/info"
CHECKSUMS = "md5sum.txt"
CREDENTIALS = {"MAIN_USER_FULL", "MAIN_USER", "MAIN_PW", "WIFI_SSID", "WIFI_PASSWORD"}


def read_credentials(path):
    values = {}
    for number, line in enumerate(path.read_text().splitlines(), 1):
        line = line.strip()
        if not line or line.startswith("#"):
            continue
        key, separator, value = line.partition("=")
        key = key.strip()
        try:
            parts = shlex.split(value, comments=True)
        except ValueError:
            parts = []
        if not separator or key not in CREDENTIALS or key in values or len(parts) != 1:
            raise ValueError(f"Invalid secrets.env assignment on line {number}")
        values[key] = parts[0]

    for key in sorted(CREDENTIALS):
        value = values.get(key, "")
        if not value or not value.isprintable():
            raise ValueError(f"{key} must be a nonempty printable value")
    if not re.fullmatch(r"[a-z][a-z0-9_-]{0,31}", values["MAIN_USER"]) or values["MAIN_USER"] == "root":
        raise ValueError("MAIN_USER must be a valid non-root Debian username")
    for key in ("MAIN_USER_FULL", "WIFI_SSID", "WIFI_PASSWORD"):
        value = values[key]
        if value != value.strip() or value.endswith("\\"):
            raise ValueError(f"{key} cannot have outer whitespace or end in a backslash")
    if len(values["MAIN_PW"].encode()) > 255:
        raise ValueError("MAIN_PW must fit in 255 bytes")
    if len(values["WIFI_SSID"].encode()) > 32:
        raise ValueError("WIFI_SSID must fit in 32 bytes")
    if not re.fullmatch(r"(?:[ -~]{8,63}|[0-9a-fA-F]{64})", values["WIFI_PASSWORD"]):
        raise ValueError("WIFI_PASSWORD must be a WPA-Personal passphrase or 64 hex digits")
    return values


def render(template, values):
    return re.sub(r"(?<!\$)\{([A-Z_]+)\}", lambda match: values[match[1]], template)


def xorriso(*args, capture=False):
    return subprocess.run(["xorriso", "-abort_on", "FAILURE", *args], check=True,
                   stdin=subprocess.DEVNULL, text=True,
                   stdout=subprocess.PIPE if capture else None).stdout


def build(repo, source, output):
    if not source.is_file():
        raise ValueError("Input must be a readable Debian 13 amd64 installer ISO")
    if os.path.lexists(output):
        raise ValueError("Output path already exists")

    values = read_credentials(repo / "secrets.env")
    password_hash = subprocess.run(
        ["openssl", "passwd", "-6", "-stdin"], input=values["MAIN_PW"] + "\n",
        text=True, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, check=True,
    ).stdout.strip()
    preseed = render((repo / "preseed.cfg.template").read_text(),
                     {**values, "MAIN_PW_HASH": password_hash})
    post_install = render((repo / "scripts/post-install.sh").read_text(), {
        "WIFI_SSID_BYTES": "".join(f"{byte};" for byte in values["WIFI_SSID"].encode()),
        "WIFI_PASSWORD_KEYFILE": values["WIFI_PASSWORD"].replace("\\", "\\\\"),
    })

    with tempfile.TemporaryDirectory(prefix=".build-iso-", dir=output.parent) as directory:
        stage = Path(directory)
        extracts = []
        for name in (ISO_INFO, BIOS_CONFIG, UEFI_CONFIG, CHECKSUMS):
            path = stage / name
            path.parent.mkdir(parents=True, exist_ok=True)
            extracts.extend(("-extract", "/" + name, str(path)))
        xorriso("-osirrox", "on", "-indev", str(source), *extracts)
        info = (stage / ISO_INFO).read_text()
        if not re.search(r"\bDebian GNU/Linux 13(?:\.[0-9]+)*\b.*\bamd64\b", info):
            raise ValueError("Expected a Debian 13 amd64 installer ISO")

        payloads = {
            "preseed.cfg": preseed,
            "scripts/post-install.sh": post_install,
            BIOS_CONFIG: (stage / BIOS_CONFIG).read_text() + f"""
label project-autoinstall
    menu label Automated install
    kernel /install.amd/vmlinuz
    append initrd=/install.amd/initrd.gz {BOOT_ARGS} ---
""",
            UEFI_CONFIG: (stage / UEFI_CONFIG).read_text() + f"""
menuentry 'Automated install' {{
    linux /install.amd/vmlinuz {BOOT_ARGS} ---
    initrd /install.amd/initrd.gz
}}
""",
        }
        manifest = (stage / CHECKSUMS).read_text().splitlines()
        manifest = [line for line in manifest
                    if line[34:].removeprefix("./") not in payloads]
        for name, content in payloads.items():
            digest = hashlib.md5(content.encode(), usedforsecurity=False).hexdigest()
            manifest.append(f"{digest}  ./{name}")
        payloads[CHECKSUMS] = "\n".join(manifest) + "\n"

        maps = []
        for name, content in payloads.items():
            path = stage / name
            path.parent.mkdir(parents=True, exist_ok=True)
            if path.exists():
                path.chmod(0o600)
            path.write_text(content, encoding="utf-8")
            maps.extend(("-map", str(path), "/" + name, "-chmod", "0444", "/" + name, "--"))
        subprocess.run(["bash", "-n", str(stage / "scripts/post-install.sh")], check=True)
        result = stage / "output.iso"
        xorriso("-indev", str(source), "-outdev", str(result), *maps,
                "-boot_image", "any", "replay", "-commit")
        boot_report = xorriso("-indev", str(result), "-report_el_torito", "plain",
                              capture=True)
        for platform in ("BIOS", "UEFI"):
            if not re.search(rf"^El Torito boot img\s*:\s*\d+\s+{platform}\s+y\b",
                             boot_report, re.MULTILINE):
                raise ValueError(f"Output ISO is missing a bootable {platform} entry")
        result.chmod(0o600)
        os.link(result, output)
    print(output)


try:
    repo = Path(sys.argv[1]).resolve()
    source = Path(os.path.abspath(sys.argv[2]))
    output = (Path(os.path.abspath(sys.argv[3])) if len(sys.argv) == 4
              else source.with_name(source.stem + "-autoinstall.iso"))
    build(repo, source, output)
except (OSError, ValueError, KeyError, subprocess.CalledProcessError) as error:
    if isinstance(error, subprocess.CalledProcessError):
        error = f"{error.cmd[0]} failed with exit status {error.returncode}"
    elif isinstance(error, UnicodeError):
        error = "Expected UTF-8 input"
    print(f"build-iso: {error}", file=sys.stderr)
    sys.exit(1)
PY
