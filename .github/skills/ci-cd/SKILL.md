---
name: ci-cd
description: Apply the repository's GitHub Actions, single-file packaging, release, and Linux ARM64 deployment process for CI/CD and installation changes.
---

# CI/CD and deployments

## System boundaries

- CI, release creation, and deployment are separate operations. The workflows validate and publish; they do not deploy to the maintainer's Raspberry Pi or any customer machine.
- The supported release target is 64-bit ARM Linux (`linux-arm64`), primarily Raspberry Pi 3/4/5 with a 64-bit OS. Keep the build's `RUNTIME` and the installer's architecture checks aligned.
- The application is a self-contained, trimmed single-file .NET executable. A target machine must not need a separate .NET runtime, container runtime, or snap.
- Local x64 execution is useful for development, but a release must be built natively on the ARM64 self-hosted runner.
- Music, database, schedule, environment settings, and systemd overrides are runtime state. Never add them to the release package as normal application content.

## Workflows

### CI

- `.github/workflows/ci.yml` runs for every branch push and by manual dispatch.
- Use the `[self-hosted, Linux, ARM64, streaming-build]` runner and its existing `.NET` SDK at `$DOTNET_ROOT`.
- Keep the three validation stages:
  1. `bash tests/deploy/install-tests.sh`
  2. `dotnet test Streaming.slnx --configuration Release`
  3. `bash deploy/publish.sh linux-arm64 <output>`, followed by an executable check.
- CI proves that a commit can be tested and published as a trimmed ARM64 single-file executable. Do not turn it into a deployment or release workflow.
- A manually dispatched CI run can be started with:

  ```bash
  gh workflow run ci.yml --ref main
  ```

### Quality

- `.github/workflows/quality.yml` runs only on pushes to `main`.
- Preserve the SonarCloud sequence: restore, install the scanner in `$RUNNER_TEMP`, begin analysis, build Release, test with OpenCover coverage, then end analysis.
- Coverage is expected at `tests/Streaming.Tests/TestResults/coverage.opencover.xml`.
- Keep SonarScanner exclusions for generated/build output and static web assets aligned with the existing workflow.
- The workflow requires repository variables `SONAR_ORGANIZATION` and `SONAR_PROJECT_KEY`, plus the `SONAR_TOKEN` secret.
- Do not make the quality workflow a prerequisite for a tag unless the repository intentionally changes that release policy.

### Releases

- `.github/workflows/release.yml` is triggered only by tags matching `v*`.
- Tag a commit that has already passed CI:

  ```bash
  git tag v1.2.3
  git push origin v1.2.3
  ```

- The release workflow retests the exact tagged commit before publishing. A tag by itself does not prove that branch CI passed.
- Publish with `-p:Version="${GITHUB_REF_NAME#v}"` and `-p:SourceRevisionId` set to the commit SHA so the executable version and source revision identify the release.
- Keep reflection-based JSON serialization disabled and preserve trimming requirements from `src/Streaming/streaming.csproj`. When publishing, explicitly verify that `publish/streaming` is executable.
- Use `deploy/publish.sh` to inspect the executable and all bundled native libraries before bundling. Reject a glibc requirement newer than 2.36 so Debian 12 remains supported.
- The release archive must remain named:

  ```text
  streaming-<tag>-linux-arm64.tar.gz
  ```

- The archive currently contains:
  - the published single-file executable and static application files;
  - `deploy/nierop-music.service`;
  - `deploy/install.sh`;
  - `LICENSE`;
  - `glibc-minimum`, derived from the executable and native libraries, and the `bundled-native-libraries` marker.
- Release assets outside the archive are:
  - the matching `.sha256` checksum file;
  - the public `deploy/install-streaming.sh` bootstrap installer.
- If package contents or names change, update the bootstrap installer, installer tests, release workflow, and README together.
- Keep release workflow permissions minimal: release creation currently needs `contents: write`, while CI and quality only need `contents: read`.
- Protect release tags from being moved or deleted. Never silently retarget an existing release tag.

## Installer responsibilities

There are two installer layers with deliberately different roles.

### Public bootstrap installer

`deploy/install-streaming.sh` is downloaded and run directly with root privileges. Treat every change as security- and data-sensitive.

- Require Linux, 64-bit ARM, running systemd, at least 512 MB RAM, sufficient disk space, supported glibc, and all expected native shared libraries.
- Require an interactive terminal for audio-output selection. The README's pipe-to-bash examples are valid because the script reads the selection from `/dev/tty`.
- With no version pin, resolve the latest stable GitHub release. `STREAMING_VERSION` may explicitly select a stable or pre-release tag and must match the accepted `v...` tag shape.
- Restrict downloads and redirects to HTTPS and enforce connection and transfer timeouts.
- Download the archive and its checksum, validate the checksum-file shape, and verify SHA-256 before extracting or copying files. This detects download corruption but is not an independent publisher signature.
- Enforce `glibc-minimum`, start the bundle in its preflight mode, and inspect `ldd` output for the executable and extracted native libraries. Continue to support older Native AOT release packages without the bundle marker.
- Install `ffmpeg` when missing because uploads depend on it. In ALSA mode also ensure `ffplay`, `aplay`, and `amixer` are available through `ffmpeg` and `alsa-utils`.
- For ALSA playback, require an actual playback device and a matching `pvolume` mixer control on the same card. Do not claim to test audible output or change mixer levels.
- Preserve existing:
  - `Streaming__Playback__UseSonos` is updated from the user's current selection;
  - configured Sonos discovery port, including `0`;
  - other `/etc/nierop-music/environment` values;
  - active service state and configuration.
- The bootstrap installer invokes the package helper with `--no-start`. If a service was active before the upgrade, restart it only after audio configuration is written and verify that it becomes active.
- Fail visibly. Do not turn preflight, checksum, dependency, hardware, or service-health failures into warnings or success-shaped output.

### Internal package helper

`deploy/install.sh` runs from an extracted release package and is not the public entry point.

- Require root, a non-root service user, a safe absolute installation directory, and an extracted source directory distinct from the destination.
- Install into `/opt/streaming` by default and run as the dedicated `streaming` non-login system account.
- Copy application and web assets while explicitly excluding:
  - the music collection under `wwwroot/music`;
  - the SQLite/database and schedule under `data`;
  - installer-only files that must not be installed as application payload.
- Preserve `/opt/streaming/wwwroot/music`, `/opt/streaming/data`, `/etc/nierop-music/environment`, and existing systemd overrides.
- Generate the shared API token and initial LAN URL only when the environment file does not already exist. Keep `/etc/nierop-music` and its environment file owner-restricted.
- Render `deploy/nierop-music.service` with the installation directory and service account, then reload systemd.
- `--no-start` must install without enabling or starting the service. Normal internal-helper execution must enable, restart, and confirm `/health` on port 8080.
- A health-check failure must exit non-zero and point the operator to `journalctl -u nierop-music -f`.

## Runtime deployment

- Installed paths are fixed by convention:

  | Purpose | Path |
  |---|---|
  | Application | `/opt/streaming` |
  | Music | `/opt/streaming/wwwroot/music` |
  | Database and schedule | `/opt/streaming/data` |
  | Secrets and settings | `/etc/nierop-music/environment` |
  | Service unit | `/etc/systemd/system/nierop-music.service` |

- Configuration comes from environment variables using double underscores; there is no production `appsettings.json`.
- The systemd service runs as the `streaming` user, uses `WorkingDirectory=/opt/streaming`, starts the native executable directly, grants `audio` membership, and relies on systemd notify support.
- Keep hardening directives such as `NoNewPrivileges=true` and `PrivateTmp=true` unless a reviewed requirement replaces them.
- The service needs LAN access, but it must not be exposed to the internet. Documentation and deployment changes must preserve this boundary.
- Sonos mode typically needs TCP 8080 from the trusted LAN, UDP replies on the configured `Streaming__Sonos__DiscoveryPort` (installer default 1901), outbound SSDP to `239.255.255.250:1900`, and TCP 1400 to speakers.
- Local ALSA mode requires system audio access and external FFmpeg/ALSA tools; these are operating-system dependencies, not files to bundle into the executable.

## Verification

Run the smallest check matching the change:

```bash
bash tests/deploy/install-tests.sh
dotnet test Streaming.slnx --configuration Release
bash deploy/publish.sh linux-arm64 ./out/verify-arm64
test -x ./out/verify-arm64/streaming
```

- Installer changes must add or update fixture-based tests in `tests/deploy/install-tests.sh`. Cover success and failure paths without requiring root or modifying a real service.
- For workflow/package changes, run the relevant tests and scripts locally where possible, inspect the resulting asset list, and validate that shell scripts pass `bash -n`.
- For deployment behavior, verify upgrade preservation, explicit health-check failure, generated-token permissions, and package exclusion of `wwwroot/music` and `data`.
- If an ARM64 publish or real systemd deployment cannot be run on the current machine, state that limitation explicitly instead of treating a different architecture or mocked test as equivalent.

## Documentation consistency

- Keep `README.md` in sync for installation commands, release assets, prerequisites, paths, systemd behavior, firewall rules, CI triggers, and validation commands.
- Do not retain alternate installer destinations or deployment instructions unless code still publishes and verifies them.
- Update examples without embedding tokens, credentials, host-specific secrets, or private infrastructure paths.