#!/usr/bin/env bash
# Run locally. Only the owner needs the age identity or signing key.
set -euo pipefail
set +x
umask 077
if [[ $# -ne 7 ]]; then
    echo "usage: $0 UNSIGNED.apk PREVIOUS.apk BACKUP.tar.age AGE_IDENTITY VERSION_CODE EXPECTED_UNSIGNED_SHA256 OUTPUT.apk" >&2
    exit 2
fi
here=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
unsigned=$(realpath -- "$1")
previous=$(realpath -- "$2")
backup=$(realpath -- "$3")
identity=$(realpath -- "$4")
code=$5
expected_unsigned=$6
output=$(realpath -m -- "$7")
verify="$here/verify_android_update.py"
for cmd in age keytool apksigner zipalign aapt2 python3 tar sha256sum; do
    command -v "$cmd" >/dev/null || { echo "Missing on PATH: $cmd" >&2; exit 2; }
done
[[ "$code" =~ ^[1-9][0-9]{0,9}$ ]] || { echo "Invalid versionCode" >&2; exit 2; }
[[ "$expected_unsigned" =~ ^[0-9a-f]{64}$ ]] || { echo "Invalid expected SHA-256" >&2; exit 2; }
actual_unsigned=$(sha256sum -- "$unsigned")
[[ "${actual_unsigned%% *}" == "$expected_unsigned" ]] || {
    echo "Unsigned APK SHA-256 mismatch. Nothing was signed." >&2; exit 2;
}
[[ ! -e "$output" ]] || { echo "Refusing to overwrite the output APK" >&2; exit 2; }
# Check the real artifacts before opening the backup; never publish a new ID.
python3 - "$verify" "$previous" "$unsigned" "$code" <<'PY'
import re
import sys
from pathlib import Path

sys.path.insert(0, str(Path(sys.argv[1]).parent))
from verify_android_update import (ANDROID_ID, FIRST_CODE, MAX_CODE, enforce, inspect_apk, tool_output)

try:
    previous = inspect_apk(sys.argv[2], "apksigner", "aapt2")
    enforce(previous)
    code = int(sys.argv[4])
    if not FIRST_CODE <= previous.code < code <= MAX_CODE:
        raise ValueError("versionCode must exceed the previous signed APK")
    manifest = tool_output("aapt2", "dump", "badging", sys.argv[3])
    pattern = rf"(?m)^package: name='{re.escape(ANDROID_ID)}' versionCode='{code}' "
    if not re.search(pattern, manifest):
        raise ValueError("unsigned APK does not match the required ID and versionCode")
except (OSError, ValueError) as error:
    raise SystemExit(str(error))
PY
work=$(mktemp -d "${TMPDIR:-/tmp}/aquarium-sign.XXXXXXXX")
trap 'rm -rf -- "$work"' EXIT
# Extract only these exact regular file bytes to new, private files.
age -d -i "$identity" "$backup" | tar -xOf - aquarium-release.p12 > "$work/aquarium-release.p12"
SECRET=$(age -d -i "$identity" "$backup" | tar -xOf - store.pass)
export AQUARIUM_APK_STORE_PASS="$SECRET"
unset SECRET
cert=$(keytool -exportcert -keystore "$work/aquarium-release.p12" \
    -storepass:env AQUARIUM_APK_STORE_PASS -alias aquarium-release | sha256sum)
expected=$(python3 - "$here" <<'PY'
import sys
sys.path.insert(0, sys.argv[1])
from verify_android_update import ANDROID_CERT
print(ANDROID_CERT)
PY
)
if [[ "${cert%% *}" != "$expected" ]]; then
    echo "The recovered key does not match the pinned signer. Nothing was signed." >&2
    exit 2
fi
zipalign -P 16 -f 4 "$unsigned" "$work/aligned.apk"
apksigner sign --ks "$work/aquarium-release.p12" --ks-key-alias aquarium-release \
    --ks-pass env:AQUARIUM_APK_STORE_PASS --v4-signing-enabled false \
    --out "$work/signed.apk" "$work/aligned.apk"
unset AQUARIUM_APK_STORE_PASS
zipalign -c -P 16 4 "$work/signed.apk"
python3 "$verify" "$work/signed.apk" --previous "$previous" --expected-version-code "$code"
( set -o noclobber; cat "$work/signed.apk" > "$output" )
sha256sum "$output"
