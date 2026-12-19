"""Verify Android distribution identity and upgrade metadata without accessing a device."""
import argparse
from dataclasses import dataclass
import re
import subprocess
from pathlib import Path

ANDROID_ID = "io.github.akachiina.aquarium"
ANDROID_CERT = "c39952e30f0589dd9c16b9391de5a11ad9425c37ff722969f0e6512eca037e10"
FIRST_CODE = 33  # First build with the permanent package ID.
MAX_CODE = 2_100_000_000


@dataclass(frozen=True)
class Package:
    app_id: str
    code: int
    certificate: str


def fingerprint(value):
    if value is None or not re.fullmatch(r"[0-9a-fA-F]{64}", value):
        raise ValueError("provide the trusted certificate SHA-256 as 64 hex digits")
    return value.lower()


def tool_output(program, *args):
    proc = subprocess.run([program, *args], capture_output=True, text=True, check=False)
    if proc.returncode != 0:
        # Never print raw tool output here: some tools may include local paths.
        raise ValueError(f"{Path(program).name} could not verify the supplied file or credentials")
    return proc.stdout


def inspect_apk(apk, apksigner, aapt2):
    absolute = Path(apk).resolve(strict=True)
    signatures = tool_output(apksigner, "verify", "--print-certs", str(absolute))
    certs = re.findall(r"(?m)^Signer #\d+ certificate SHA-256 digest: ([a-fA-F0-9]+)\s*$", signatures)
    if len(certs) != 1:
        raise ValueError("expected exactly one verified APK signer")
    metadata = tool_output(aapt2, "dump", "badging", str(absolute))
    package = re.search(r"(?m)^package: name='([^']+)' versionCode='(\d+)'", metadata)
    if not package:
        raise ValueError("Android package name or versionCode missing")
    return Package(package[1], int(package[2]), fingerprint(certs[0]))


def enforce(package):
    if package.app_id != ANDROID_ID:
        raise ValueError(f"package mismatch: got {package.app_id}, expected {ANDROID_ID}")
    if package.certificate != ANDROID_CERT:
        raise ValueError("APK signer differs from the pinned app certificate")


def main():
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("candidate", type=Path)
    cli.add_argument("--previous", type=Path, help="Exact APK previously delivered for this app")
    cli.add_argument("--first-install", action="store_true", help="Only the first build with the permanent package ID has no predecessor")
    cli.add_argument("--expected-version-code", type=int, required=True)
    cli.add_argument("--apksigner", default="apksigner")
    cli.add_argument("--aapt2", default="aapt2")
    args = cli.parse_args()
    if args.first_install and (args.expected_version_code != FIRST_CODE or args.previous is not None):
        cli.error(f"--first-install is exclusive to versionCode {FIRST_CODE} of the permanent package")
    if not args.first_install and args.previous is None:
        cli.error("supply the previously delivered APK before approving an update")
    try:
        candidate = inspect_apk(args.candidate, args.apksigner, args.aapt2)
        enforce(candidate)
        if candidate.code != args.expected_version_code or not FIRST_CODE <= candidate.code <= MAX_CODE:
            raise ValueError("candidate versionCode does not match the requested release")
        if args.previous is not None:
            previous = inspect_apk(args.previous, args.apksigner, args.aapt2)
            enforce(previous)
            if not FIRST_CODE <= previous.code < candidate.code:
                raise ValueError("candidate versionCode must be greater than the previous version")
            print(f"Verified update metadata: {ANDROID_ID} {previous.code} -> {candidate.code}; SHA-256 {ANDROID_CERT}")
        else:
            print(f"Verified first canonical build: {ANDROID_ID} {candidate.code}; SHA-256 {ANDROID_CERT}")
    except (OSError, ValueError) as error:
        cli.error(str(error))


if __name__ == "__main__":
    main()
