#!/bin/zsh
# The app's catalogs must carry the same keys: one missing from a language
# leaves its text in the other language on screen. Prints what differs and
# exits 1; prints PASS when every catalog matches the English one.
# Usage: tools/check-strings.sh [Resources folder]
set -euo pipefail
resources=${1:-${0:A:h}/../Resources}
/usr/bin/python3 -I - "$resources" <<'PY'
import json, pathlib, subprocess, sys

resources = pathlib.Path(sys.argv[1])

def keys(catalog):
    # plutil reads the .strings format as it is, escaped quotes included.
    text = subprocess.run(
        ["plutil", "-convert", "json", "-o", "-", str(catalog)],
        check=True, capture_output=True).stdout
    return set(json.loads(text))

catalogs = sorted(resources.glob("*.lproj/Localizable.strings"))
base = resources / "en.lproj/Localizable.strings"
if base not in catalogs:
    sys.exit(f"no English catalog at {base}")
expected = keys(base)
failed = False
for catalog in catalogs:
    missing = sorted(expected - keys(catalog))
    extra = sorted(keys(catalog) - expected)
    if missing or extra:
        failed = True
        print(f"{catalog.parent.name}: missing {missing}; extra {extra}")
if failed:
    sys.exit(1)
names = ", ".join(c.parent.stem for c in catalogs)
print(f"PASS check-strings: {len(expected)} keys in {names}")
PY
