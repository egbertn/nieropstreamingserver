#!/bin/bash
set -euo pipefail

runtime="$1"
output="$2"
shift 2
work_dir="$(mktemp -d)"
trap 'rm -rf "$work_dir"' EXIT

project=src/Streaming/streaming.csproj
common=(--configuration Release --runtime "$runtime" --self-contained true
  -p:DebugType=none -p:DebugSymbols=false "$@")

# Inspect the same native libraries before they are embedded in the single-file bundle.
dotnet publish "$project" "${common[@]}" --output "$work_dir/unbundled" \
  -p:PublishSingleFile=false -p:IncludeNativeLibrariesForSelfExtract=false
dotnet publish "$project" "${common[@]}" --output "$output"

test -x "$output/streaming" || { echo "Published executable is missing." >&2; exit 1; }
test -f "$work_dir/unbundled/libcoreclr.so" || { echo "The .NET runtime is missing." >&2; exit 1; }
test -f "$work_dir/unbundled/libe_sqlite3.so" || { echo "The SQLite library is missing." >&2; exit 1; }
shopt -s nullglob
libraries=("$work_dir"/unbundled/*.so*)
bundled_libraries=("$output"/*.so*)
((${#bundled_libraries[@]} == 0)) || {
  echo "Native libraries were not bundled into the executable." >&2
  exit 1
}
for file in "$output/streaming" "$work_dir/unbundled/streaming" "${libraries[@]}"; do
  versions="$(readelf --version-info "$file")"
  awk '{ line = $0; while (match(line, /GLIBC_[0-9]+\.[0-9]+/)) {
    print substr(line, RSTART, RLENGTH); line = substr(line, RSTART + RLENGTH)
  } }' <<< "$versions" >> "$work_dir/glibc-versions"
done
sort -Vu "$work_dir/glibc-versions" | tail -n 1 | sed 's/GLIBC_//' > "$output/glibc-minimum"
minimum_glibc="$(< "$output/glibc-minimum")"
[[ "$minimum_glibc" =~ ^[0-9]+\.[0-9]+$ ]] || {
  echo "Could not determine the minimum glibc version." >&2
  exit 1
}
[[ "$(printf '%s\n2.36\n' "$minimum_glibc" | sort -V | head -n 1)" == "$minimum_glibc" ]] || {
  echo "Release requires glibc $minimum_glibc; Debian 12 support requires at most 2.36." >&2
  exit 1
}
touch "$output/bundled-native-libraries"
