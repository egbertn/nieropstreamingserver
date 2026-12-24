#!/bin/bash
set -euo pipefail

repository="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
test_root="$(mktemp -d)"
trap 'rm -rf "$test_root"' EXIT
trap 'echo "Test failed at line $LINENO" >&2; if [[ -f "$test_root/output" ]]; then cat "$test_root/output" >&2; fi' ERR
export TEST_ROOT="$test_root"
mkdir -p "$test_root/run/systemd/system" "$test_root/fixture/streaming-v1.2.3-linux-arm64"
package="$test_root/fixture/streaming-v1.2.3-linux-arm64"
printf '#!/bin/bash\nprintf "%%s\\n" "$*" > "$TEST_ROOT/invocation"\nmkdir -p "$TEST_ROOT/etc/nierop-music"\nif [[ ! -f "$TEST_ROOT/etc/nierop-music/environment" ]]; then\n  printf "Streaming__ApiToken=%%048d\\n" 0 > "$TEST_ROOT/etc/nierop-music/environment"\nfi\n' > "$package/install.sh"
cat > "$package/streaming" <<'EOF'
#!/bin/bash
if [[ "${1:-}" == --verify-native-dependencies ]]; then
  [[ "${TEST_BUNDLE_FAIL:-false}" == false ]] || exit 1
  mkdir -p "$DOTNET_BUNDLE_EXTRACT_BASE_DIR/streaming/hash"
  if [[ "${TEST_NO_SQLITE:-false}" == false ]]; then
    touch "$DOTNET_BUNDLE_EXTRACT_BASE_DIR/streaming/hash/libe_sqlite3.so"
  fi
  touch "$DOTNET_BUNDLE_EXTRACT_BASE_DIR/streaming/hash/libother.so"
fi
EOF
chmod +x "$package/streaming"
echo 2.36 > "$package/glibc-minimum"
tar -czf "$test_root/legacy-release.tar.gz" -C "$test_root/fixture" streaming-v1.2.3-linux-arm64
touch "$package/bundled-native-libraries"
tar -czf "$test_root/release.tar.gz" -C "$test_root/fixture" streaming-v1.2.3-linux-arm64

# Only bypass root and systemd-host gates in the fixture; no real service is modified.
sed -e '/^\[\[ \$EUID -eq 0 \]\]/d' \
  -e "s|/run/systemd/system|$test_root/run/systemd/system|" \
  -e "s|/dev/tty|$test_root/tty|" \
  -e "s|/etc/nierop-music/environment|$test_root/etc/nierop-music/environment|g" \
  "$repository/deploy/install-streaming.sh" > "$test_root/bootstrap.sh"
echo 1 > "$test_root/tty"

uname() {
  case "$1" in -s) echo "${TEST_OS:-Linux}" ;; -m) echo "${TEST_ARCH:-aarch64}" ;; esac
}
getconf() {
  case "$1" in
    LONG_BIT) echo "${TEST_BITS:-64}" ;;
    _PHYS_PAGES) echo "${TEST_PAGES:-125000}" ;;
    PAGE_SIZE) echo 4096 ;;
    GNU_LIBC_VERSION) echo "glibc ${TEST_GLIBC:-2.36}" ;;
  esac
}
df() {
  printf 'Filesystem 1024-blocks Used Available Capacity Mounted on\n'
  printf 'test 9999999 0 %s 0%% /\n' "${TEST_DISK:-9999999}"
}
ldd() {
  if [[ "${TEST_MISSING_BUNDLE_LIBRARY:-false}" == true && "$1" == *.so ]]; then
    echo "libz.so.1 => not found"
  else
    echo "${TEST_LIBRARIES:-libc.so.6 => /lib/libc.so.6}"
  fi
}
curl() {
  local url="" output="" previous=""
  for argument in "$@"; do
    if [[ "$previous" == -o ]]; then output="$argument"; fi
    if [[ "$argument" == http://* || "$argument" == https://* ]]; then url="$argument"; fi
    previous="$argument"
  done
  case "$url" in
    http://localhost:8080/health) [[ "${TEST_HEALTH:-true}" == true ]] ;;
    */releases/latest)
      [[ "${TEST_NO_RELEASE:-false}" == false ]] || return 22
      echo "https://github.com/egbertn/nieropstreamingserver/releases/tag/v1.2.3"
      ;;
    *.sha256)
      if [[ "${TEST_BAD_CHECKSUM:-false}" == true ]]; then
        printf '%064d  streaming-v1.2.3-linux-arm64.tar.gz\n' 0 > "$output"
      else
        local archive="$TEST_ROOT/release.tar.gz"
        [[ "${TEST_LEGACY_RELEASE:-false}" == false ]] || archive="$TEST_ROOT/legacy-release.tar.gz"
        printf '%s  streaming-v1.2.3-linux-arm64.tar.gz\n' \
          "$(sha256sum "$archive" | cut -d ' ' -f 1)" > "$output"
      fi
      ;;
    *.tar.gz)
      if [[ "${TEST_LEGACY_RELEASE:-false}" == true ]]; then
        cp "$TEST_ROOT/legacy-release.tar.gz" "$output"
      else
        cp "$TEST_ROOT/release.tar.gz" "$output"
      fi
      ;;
    *) return 1 ;;
  esac
}
useradd() { echo "useradd $*" >> "$TEST_ROOT/system.log"; }
command() {
  if [[ "${1:-}" == -v ]]; then
    case "${2:-}" in
      ffplay) [[ "${TEST_FFPLAY:-false}" == true ]]; return ;;
      ffmpeg) [[ "${TEST_FFMPEG:-true}" == true ]]; return ;;
      amixer) [[ "${TEST_AMIXER:-false}" == true ]]; return ;;
      aplay) [[ "${TEST_APLAY:-false}" == true ]]; return ;;
    esac
  fi
  builtin command "$@"
}
apt-get() {
  echo "apt-get $*" >> "$TEST_ROOT/apt.log"
  TEST_FFPLAY=true
  TEST_FFMPEG=true
  TEST_AMIXER=true
  TEST_APLAY=true
}
aplay() {
  [[ "${TEST_APLAY_FAIL:-false}" == false ]] || return 1
  [[ "${TEST_NO_CARDS:-false}" == false ]] || return 0
  echo '**** List of PLAYBACK Hardware Devices ****'
  echo 'card 0: HDMI [HDMI], device 0: HDMI [HDMI]'
  echo 'card 2: USB_DAC [USB DAC], device 1: USB Audio [USB Audio]'
}
amixer() {
  echo "$*" >> "$TEST_ROOT/mixer.log"
  [[ "${TEST_MIXER_FAIL:-false}" == false ]] || return 1
  if [[ "$3" == scontents ]]; then
    echo "Simple mixer control 'IEC958',0"
    echo '  Capabilities: pswitch'
    if [[ "${TEST_NO_VOLUME:-false}" == false ]]; then
      echo "Simple mixer control 'Speaker',0"
      echo '  Capabilities: pvolume pswitch'
      echo "Simple mixer control 'PCM',1"
      echo '  Capabilities: pvolume'
      echo "Simple mixer control 'Mic',0"
      echo '  Capabilities: cvolume cswitch'
    fi
  fi
}
systemctl() {
  echo "$*" >> "$TEST_ROOT/system.log"
  if [[ "$1" == restart && -f "$TEST_ROOT/etc/nierop-music/environment" ]]; then
    cp "$TEST_ROOT/etc/nierop-music/environment" "$TEST_ROOT/environment-at-restart"
  fi
  if [[ "$1" == is-active ]]; then [[ "${TEST_ACTIVE:-false}" == true ]]; fi
}
export -f uname getconf df ldd curl useradd command apt-get aplay amixer systemctl

expect_failure() {
  local name="$1" message="$2"
  shift 2
  rm -f "$test_root/invocation"
  if env "$@" bash "$test_root/bootstrap.sh" > "$test_root/output" 2>&1; then
    echo "FAIL: $name unexpectedly succeeded" >&2
    exit 1
  fi
  grep -Fq "$message" "$test_root/output"
  [[ ! -f "$test_root/invocation" ]]
  echo "PASS: $name"
}

expect_failure "unsupported OS" "Only Linux" TEST_OS=Darwin
expect_failure "x86" "64-bit ARM" TEST_ARCH=x86_64
expect_failure "32-bit userspace" "64-bit ARM" TEST_BITS=32
expect_failure "below 512 MB" "At least 512 MB" TEST_PAGES=124999
expect_failure "old glibc" "needs glibc 2.36" TEST_GLIBC=2.35
expect_failure "missing library" "libraries are missing" TEST_LIBRARIES="libz.so.1 => not found"
expect_failure "bundled runtime fails" "bundled .NET runtime could not start" TEST_BUNDLE_FAIL=true
expect_failure "missing bundled dependency" "libraries are missing" TEST_MISSING_BUNDLE_LIBRARY=true
expect_failure "missing bundled SQLite" "bundled SQLite library is missing" TEST_NO_SQLITE=true
expect_failure "no stable release" "No published stable release" TEST_NO_RELEASE=true
expect_failure "invalid explicit release" "Invalid STREAMING_VERSION" STREAMING_VERSION=v1.2.3/bad
expect_failure "checksum mismatch" "checksum does not match" TEST_BAD_CHECKSUM=true
expect_failure "insufficient disk" "Not enough free space" TEST_DISK=1
rmdir "$test_root/run/systemd/system"
expect_failure "no running systemd" "systemd must be running"
mkdir "$test_root/run/systemd/system"

bash "$test_root/bootstrap.sh" > "$test_root/output" 2>&1
grep -Fxq '/opt/streaming streaming --no-start' "$test_root/invocation"
grep -Fxq 'Streaming__Playback__UseSonos=true' "$test_root/etc/nierop-music/environment"
grep -Fxq 'Streaming__Sonos__DiscoveryPort=1901' "$test_root/etc/nierop-music/environment"
echo "PASS: exactly 512 MB, verified download and no-start installation"

env TEST_LEGACY_RELEASE=true bash "$test_root/bootstrap.sh" > "$test_root/output" 2>&1
echo "PASS: older Native AOT release remains installable"

env TEST_NO_RELEASE=true STREAMING_VERSION=v1.2.3 bash "$test_root/bootstrap.sh" > "$test_root/output" 2>&1
grep -Fxq 'Downloading v1.2.3...' "$test_root/output"
echo "PASS: explicit prerelease-compatible version bypasses latest stable release"

sed -i '/^Streaming__Sonos__DiscoveryPort=/d' "$test_root/etc/nierop-music/environment"
printf '2\n2\n1\n' > "$test_root/tty"
env TEST_FFPLAY=false bash "$test_root/bootstrap.sh" > "$test_root/output" 2>&1
grep -Fxq 'apt-get update' "$test_root/apt.log"
grep -Fxq 'apt-get install -y ffmpeg alsa-utils' "$test_root/apt.log"
grep -Fxq 'Streaming__Playback__UseSonos=false' "$test_root/etc/nierop-music/environment"
grep -Fxq 'Streaming__Playback__AlsaPlaybackDevice="plughw:CARD=USB_DAC,DEV=1"' "$test_root/etc/nierop-music/environment"
grep -Fxq 'Streaming__Playback__AlsaMixerDevice="hw:CARD=USB_DAC"' "$test_root/etc/nierop-music/environment"
grep -Fxq 'Streaming__Playback__AlsaVolumeControl="Speaker,0"' "$test_root/etc/nierop-music/environment"
grep -Fxq -- '-D hw:CARD=USB_DAC sget Speaker,0' "$test_root/mixer.log"
! grep -q '^Streaming__Sonos__DiscoveryPort=' "$test_root/etc/nierop-music/environment"
grep -q '^Streaming__ApiToken=[a-f0-9]\{48\}$' "$test_root/etc/nierop-music/environment"
echo "PASS: ALSA selection installs ffmpeg and alsa-utils when local audio tools are missing"

rm -f "$test_root/apt.log"
printf '2\n2\n2\n' > "$test_root/tty"
env TEST_FFPLAY=true TEST_AMIXER=false TEST_ACTIVE=true bash "$test_root/bootstrap.sh" > "$test_root/output" 2>&1
grep -Fxq 'apt-get install -y ffmpeg alsa-utils' "$test_root/apt.log"
grep -Fxq 'Streaming__Playback__AlsaVolumeControl="PCM,1"' "$test_root/environment-at-restart"
echo "PASS: ALSA selection installs alsa-utils when only amixer is missing"

printf '2\n1\n' > "$test_root/tty"
expect_failure "no playback hardware" "No ALSA playback devices found" TEST_FFPLAY=true TEST_AMIXER=true TEST_APLAY=true TEST_NO_CARDS=true
expect_failure "mixer without playback volume" "No supported playback volume control found" TEST_FFPLAY=true TEST_AMIXER=true TEST_APLAY=true TEST_NO_VOLUME=true
expect_failure "unreadable ALSA mixer" "Cannot inspect ALSA mixer" TEST_FFPLAY=true TEST_AMIXER=true TEST_APLAY=true TEST_MIXER_FAIL=true

printf 'Streaming__Sonos__DiscoveryPort=0\n' >> "$test_root/etc/nierop-music/environment"
echo 1 > "$test_root/tty"
env TEST_FFPLAY=false bash "$test_root/bootstrap.sh" > "$test_root/output" 2>&1
grep -Fxq 'Streaming__Playback__UseSonos=true' "$test_root/etc/nierop-music/environment"
grep -Fxq 'Streaming__Sonos__DiscoveryPort=0' "$test_root/etc/nierop-music/environment"
[[ "$(grep -c '^Streaming__Sonos__DiscoveryPort=' "$test_root/etc/nierop-music/environment")" == 1 ]]
[[ "$(wc -l < "$test_root/apt.log")" == 2 ]]
echo "PASS: Sonos selection preserves configured discovery port without installing ffmpeg"

sed -i '/^Streaming__Sonos__DiscoveryPort=/d' "$test_root/etc/nierop-music/environment"
env TEST_FFPLAY=false bash "$test_root/bootstrap.sh" > "$test_root/output" 2>&1
grep -Fxq 'Streaming__Sonos__DiscoveryPort=1901' "$test_root/etc/nierop-music/environment"
echo "PASS: Sonos upgrade adds missing discovery port"

rm -f "$test_root/apt.log"
env TEST_FFMPEG=false bash "$test_root/bootstrap.sh" > "$test_root/output" 2>&1
grep -Fxq 'apt-get install -y ffmpeg' "$test_root/apt.log"
echo "PASS: Sonos selection installs missing ffmpeg for upload conversion"

env TEST_GLIBC=2.40 bash "$test_root/bootstrap.sh" > "$test_root/output" 2>&1
echo "PASS: newer glibc"

# Exercise the real package copy/configuration logic using private filesystem paths.
mkdir -p "$test_root/opt" "$test_root/etc/systemd/system" "$test_root/source/wwwroot/music"
rm -f "$test_root/etc/nierop-music/environment"
sed -e 's/if \[\[ \$EUID -ne 0 \]\]; then/if false; then/' \
  -e "s|/etc/|$test_root/etc/|g" -e "s|/opt/|$test_root/opt/|g" \
  "$repository/deploy/install.sh" > "$test_root/source/install.sh"
cp "$repository/deploy/nierop-music.service" "$test_root/source/nierop-music.service"
cp "$package/streaming" "$test_root/source/streaming"
touch "$test_root/source/bundled-native-libraries" "$test_root/source/glibc-minimum"
echo new > "$test_root/source/wwwroot/index.html"
echo excluded > "$test_root/source/wwwroot/music/excluded.mp3"
id() { if [[ "$1" == -gn ]]; then echo streaming; else return 0; fi; }
chown() { :; }
hostname() { echo raspberrypi; }
sleep() { :; }
export -f id chown hostname sleep

bash "$test_root/source/install.sh" "$test_root/opt/streaming" streaming --no-start > "$test_root/output" 2>&1
[[ -f "$test_root/opt/streaming/wwwroot/index.html" ]]
[[ ! -f "$test_root/opt/streaming/wwwroot/music/excluded.mp3" ]]
[[ ! -e "$test_root/opt/streaming/bundled-native-libraries" ]]
[[ ! -e "$test_root/opt/streaming/glibc-minimum" ]]
grep -Fxq "Environment=DOTNET_BUNDLE_EXTRACT_BASE_DIR=$test_root/opt/streaming/.net" \
  "$test_root/etc/systemd/system/nierop-music.service"
grep -q '^Streaming__ApiToken=[a-f0-9]\{48\}$' "$test_root/etc/nierop-music/environment"
grep -Fxq 'Streaming__PublicBaseUrl=http://raspberrypi.local:8080' "$test_root/etc/nierop-music/environment"
grep -Fxq 'Streaming__HttpsPort=8443' "$test_root/etc/nierop-music/environment"
grep -Fqx "Streaming__Https__CertificatePath=$test_root/etc/nierop-music/tls/server.crt" "$test_root/etc/nierop-music/environment"
[[ -s "$test_root/etc/nierop-music/tls/local-ca.key" ]]
[[ -s "$test_root/etc/nierop-music/tls/server.crt" ]]
cmp "$test_root/etc/nierop-music/tls/local-ca.crt" "$test_root/opt/streaming/wwwroot/local-ca.crt"
openssl x509 -in "$test_root/etc/nierop-music/tls/server.crt" -noout -checkhost raspberrypi.local > /dev/null
openssl verify -CAfile "$test_root/etc/nierop-music/tls/local-ca.crt" \
  "$test_root/etc/nierop-music/tls/server.crt" | grep -q ': OK$'
[[ "$(stat -c %a "$test_root/etc/nierop-music/tls/local-ca.key")" == 600 ]]
[[ "$(stat -c %a "$test_root/etc/nierop-music/tls/server.key")" == 640 ]]
[[ "$(stat -c %a "$test_root/etc/nierop-music/environment")" == 600 ]]
! grep -q '^restart' "$test_root/system.log"
echo "PASS: first install, generated protected token, LAN CA and HTTPS certificate, no service start"

echo music > "$test_root/opt/streaming/wwwroot/music/existing.mp3"
echo database > "$test_root/opt/streaming/data/streaming.db"
echo schedule > "$test_root/opt/streaming/data/schedule.json"
cp "$test_root/etc/nierop-music/environment" "$test_root/environment-before"
rm -f "$test_root/system.log"
env TEST_ACTIVE=true bash "$test_root/source/install.sh" "$test_root/opt/streaming" streaming --no-start \
  > "$test_root/output" 2>&1
grep -Fxq music "$test_root/opt/streaming/wwwroot/music/existing.mp3"
grep -Fxq database "$test_root/opt/streaming/data/streaming.db"
grep -Fxq schedule "$test_root/opt/streaming/data/schedule.json"
cmp "$test_root/environment-before" "$test_root/etc/nierop-music/environment"
grep -Fxq 'stop nierop-music' "$test_root/system.log"
! grep -q '^restart' "$test_root/system.log"
echo "PASS: upgrade preserves music, database, schedule, settings and token; defers restart"

if env TEST_HEALTH=false bash "$test_root/source/install.sh" "$test_root/opt/streaming" streaming \
  > "$test_root/output" 2>&1; then
  echo "FAIL: unhealthy service reported success" >&2
  exit 1
fi
grep -Fq "Service failed its health check" "$test_root/output"
echo "PASS: unhealthy service fails explicitly"

dotnet() {
  local output="" unbundled=false previous=""
  for argument in "$@"; do
    [[ "$previous" != --output ]] || output="$argument"
    [[ "$argument" != -p:PublishSingleFile=false ]] || unbundled=true
    previous="$argument"
  done
  mkdir -p "$output"
  printf '#!/bin/bash\n' > "$output/streaming"
  chmod +x "$output/streaming"
  if [[ "$unbundled" == true ]]; then
    touch "$output/libcoreclr.so"
    [[ "${TEST_NO_BUILD_SQLITE:-false}" == true ]] || touch "$output/libe_sqlite3.so"
  fi
}
readelf() {
  if [[ "${TEST_NEW_GLIBC_FILE:-}" == "${2##*/}" ]]; then
    echo GLIBC_2.37
  else
    echo GLIBC_2.36
  fi
}
export -f dotnet readelf

bash "$repository/deploy/publish.sh" linux-arm64 "$test_root/published" > "$test_root/output" 2>&1
grep -Fxq 2.36 "$test_root/published/glibc-minimum"
[[ -f "$test_root/published/bundled-native-libraries" ]]
echo "PASS: publish accepts glibc 2.36 and writes bundle metadata"

for file in streaming libe_sqlite3.so; do
  if env TEST_NEW_GLIBC_FILE="$file" bash "$repository/deploy/publish.sh" linux-arm64 \
    "$test_root/published" > "$test_root/output" 2>&1; then
    echo "FAIL: publish accepted $file requiring glibc 2.37" >&2
    exit 1
  fi
  grep -Fq 'Release requires glibc 2.37' "$test_root/output"
done
echo "PASS: publish rejects executable and native library requirements above glibc 2.36"

if env TEST_NO_BUILD_SQLITE=true bash "$repository/deploy/publish.sh" linux-arm64 \
  "$test_root/published" > "$test_root/output" 2>&1; then
  echo "FAIL: publish accepted a missing SQLite library" >&2
  exit 1
fi
echo "PASS: publish rejects missing SQLite library"
