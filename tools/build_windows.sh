#!/bin/bash
# Builds the Windows app into export/windows/ and zips it as export/Hexmer-<version>-windows.zip.
# Exports a clean copy of the project, because Godot would also pack git-ignored files such as
# exported maps lying in the project folder: don't export from the editor for a release.
# Needs git, godot and python3 on the PATH, and Godot's Windows export templates for that version.
set -euo pipefail
cd "$(dirname "$0")/.."

out=export/windows
version=$(sed -n 's/^config\/version="\(.*\)"$/\1/p' project.godot)
[ -n "$version" ] || { echo "No config/version in project.godot" >&2; exit 1; }
zip=export/Hexmer-$version-windows.zip
mkdir -p "$out"
touch export/.gdignore  # keeps Godot from importing the build
rm -f "$out/Hexmer.exe" "$zip"

work=$(mktemp -d)  # left for the system to clean up
mkdir "$work/project"
git ls-files -z --cached --others --exclude-standard -- . ':!tests' ':!docs' ':!*.hexmer' \
	| tar --null --ignore-failed-read -T - -cf - | tar -xf - -C "$work/project"
log=$work/export.log
godot --headless --path "$work/project" --import > "$work/import.log" 2>&1
godot --headless --path "$work/project" --export-release Windows "$PWD/$out/Hexmer.exe" > "$log" 2>&1 || true
if grep -q "ERROR" "$log" || [ ! -s "$out/Hexmer.exe" ]; then
	cat "$log" >&2
	echo "Export failed" >&2
	exit 1
fi
packed=$(sed 's/\x1b\[[0-9;]*m//g' "$log" | sed -n 's/.*Storing File: res:\/\///p')
unexpected=$(grep -vE '^(\.godot|resources|scenes|scripts)/|^(icon\.svg(\.import)?|project\.binary)$' <<< "$packed" || true)
if [ -z "$packed" ] || [ -n "$unexpected" ]; then
	echo "Unexpected files in the build: ${unexpected:-could not list them}" >&2
	exit 1
fi

cp LICENSE "$out/LICENSE.txt"
godot --headless --path . -s tools/write_engine_notices.gd -- "$PWD/$out/THIRD_PARTY_LICENSES.txt"
python3 - "$zip" "$out" <<'PY'
import sys, zipfile
target, folder = sys.argv[1:]
with zipfile.ZipFile(target, "w", zipfile.ZIP_DEFLATED) as archive:
    for name in ("Hexmer.exe", "LICENSE.txt", "THIRD_PARTY_LICENSES.txt"):
        archive.write(f"{folder}/{name}", f"Hexmer/{name}")
PY
echo "Built $zip"
