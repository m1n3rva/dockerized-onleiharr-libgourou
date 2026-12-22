# dockerized-onleiharr-libgourou

Dockerized [Onleiharr](https://github.com/nzb-tuxxx/Onleiharr) with [libgourou](https://forge.soutade.fr/soutade/libgourou/) ACSM downloader for the German [Onleihe](https://www.onleihe.de) library service.

Onleiharr monitors Onleihe products and categories, sends notifications for new media, and can auto-lend items. libgourou downloads the actual ebook files (`.acsm` → `.epub`) and optionally removes DRM.

---

## Table of Contents

- [Quick Start](#quick-start)
  - [Prerequisites](#prerequisites)
  - [1. Get the Image](#1-get-the-image)
  - [2. Configuration](#2-configuration)
  - [3. Run the Service](#3-run-the-service)
  - [4. Verify It's Running](#4-verify-its-running)
- [Running as a Background Service](#running-as-a-background-service)
  - [Docker Compose](#docker-compose)
  - [Podman](#podman)
  - [Systemd User Service](#systemd-user-service)
- [Configuration Reference](#configuration-reference)
  - [onleiharr.toml](#onleiharctoml)
  - [External library login (OpenID)](#external-library-login-openid)
  - [Environment Overrides](#environment-overrides)
- [Available Images](#available-images)
- [Development Image (OIDC beta)](#development-image-oidc-beta)
- [Test Builds for Branches](#test-builds-for-branches)
- [Automated Updates](#automated-updates)
- [Multiple Instances](#multiple-instances)
- [Data Backup](#data-backup)
- [Container Health Check](#container-health-check)
- [Troubleshooting](#troubleshooting)
- [Development](#development)
- [License](#license)

---

## Quick Start

### Prerequisites

- Docker, Podman, or Docker Compose installed
- Onleihe library account (user credentials)
- Python 3.10+ (for Onleiharr, bundled in the image)

### 1. Get the Image

The image is automatically built and pushed to GitHub Container Registry by CI. To pull it:

```bash
docker pull ghcr.io/m1n3rva/dockerized-onleiharr-libgourou:latest
# or
podman pull ghcr.io/m1n3rva/dockerized-onleiharr-libgourou:latest
```

To build locally:

```bash
./buildimage.sh
```

### 2. Configuration

Create your working directory and config files:

```bash
mkdir -p ~/onleiharr/{config,downloads}
```

#### Onleiharr Configuration

Onleiharr requires a `onleiharr.toml` configuration file. Run the config wizard:

```bash
docker run --rm -it \
  -v ~/onleiharr/config:/config \
  ghcr.io/m1n3rva/dockerized-onleiharr-libgourou:latest \
  --init-config
```

Fill in your Onleihe credentials (`username`, `password`, `library`, `library_id`) and the pages you want to monitor.

For external-library authentication (e.g. Münchner Stadtbibliothek), run `--init-config` and choose the OpenID flow when prompted. The wizard writes `auth_type = "open_id"` and `session_path = "session.json"` instead of `username`/`password`.

Alternatively, create the file manually:

```bash
cat > ~/onleiharr/config/onleiharr.toml << 'EOF'
[general]
poll_interval_secs = 300.0
watch_product_ids = [
  "69b3ed6bc56755bf97cb3b9a",  # product or magazine series
]

[[watch_categories]]
description = "Sachbuch & Ratgeber"
category_ids = [
  "65afa17e40246d5939bdbb53",
]
keywords = ["python"]

[notification]
# Uncomment and configure to receive notifications:
# urls = ["tgram://{bot_token}/{chat_id}/?format=html"]  # Telegram
# urls = ["discord://{webhook_url}"]  # Discord

[credentials]
host = "niedersachsen.onleihe.de"
onleihe_name = "Onleihe Niedersachsen"
library_name = "Stadtbibliothek Achim"
username = "your-username"
password = "your-password"

[gourou]
bin_dir = "/usr/local/bin"
download_dir = "/downloads"
download_permissions = "0644"
timeout_secs = 30.0
EOF
```

**Finding your `library` and `library_id`:**

1. Open your library's Onleihe page: `https://www.onleihe.de/nbibXXX/frontend/myBib,0-0-0-100-0-0-0-0-0-0-0.html` (replace `nbibXXX` with your consortium code)
2. Select your library and look at the URL — it contains `libraryId=YYY`
3. The part before the path is `library` (`nbibXXX`), the number is `library_id` (`YYY`)

#### libgourou Setup (optional)

libgourou is already included in the image. Before downloading ebooks, initialize ADEPT once:

```bash
docker run --rm --name adept-init \
  -v ~/onleiharr/config:/config \
  ghcr.io/m1n3rva/dockerized-onleiharr-libgourou:latest \
  adept_activate --anonymous
```

### External library login (OpenID)

Libraries such as the Münchner Stadtbibliothek redirect authentication to their own identity provider. The image ships with **Playwright + Chromium** so the watcher can perform unattended OIDC login automatically when the session expires.

The config wizard (`--init-config`) detects external-login libraries and writes:

```toml
[credentials]
host = "ssl.muenchen.de"
auth_type = "open_id"
session_path = "session.json"
# no username / password here
```

The `session.json` file must live in the same mounted `/config` directory. Onleiharr refreshes it automatically; if refresh fails, it sends an Apprise notification with the exact `onleiharr --login` command.

Currently supported providers (exact hostname match):
- `ssl.muenchen.de` — Münchner Stadtbibliothek

For an external-login library, the wizard writes `auth_type = "open_id"` and `session_path = "session.json"` instead of `username` and `password`.

Environment overrides:

| Variable | Description |
|----------|-------------|
| `ONLEIHARR_AUTH_TYPE` | Override auth type (`password` or `open_id`) |
| `ONLEIHARR_SESSION_PATH` | Path (relative to config dir) for the session file |

### ⚠️ DRM Removal

DRM removal is **disabled by default**. Enabling it requires two explicit config options:

```toml
[gourou]
remove_drm = true
remove_drm_ack = "I_UNDERSTAND"
```

This is not legal advice. You are responsible for verifying whether DRM removal for personal use is lawful in your jurisdiction. Onleiharr developers accept no liability for misuse. See the [Onleiharr README](https://github.com/nzb-tuxxx/Onleiharr) for details.

### 3. Run the Service

#### Option A: Docker Compose (recommended)

Create `docker-compose.yml`:

```yaml
services:
  onleiharr:
    image: ghcr.io/m1n3rva/dockerized-onleiharr-libgourou:latest
    container_name: onleiharr
    restart: on-failure:5
    volumes:
      - ~/onleiharr/config:/config
      - ~/onleiharr/downloads:/downloads
    environment:
      - TZ=Europe/Berlin
```

Start the service:

```bash
docker compose up -d
```

#### Option B: Podman

```bash
mkdir -p ~/onleiharr/{config,downloads}

podman run \
  --replace \
  --name onleiharr \
  --restart on-failure:5 \
  -v ~/onleiharr/config:/config \
  -v ~/onleiharr/downloads:/downloads \
  -it \
  ghcr.io/m1n3rva/dockerized-onleiharr-libgourou:latest
```

#### Option C: Wrapper script

```bash
./runimage.sh
```

### 4. Verify It's Running

Check logs:

```bash
docker logs -f onleiharr
# or
podman logs -f onleiharr
```

Check the container status:

```bash
docker ps --filter name=onleiharr
```

---

## Running as a Background Service

### Docker Compose

The `docker compose up -d` command above already runs the container detached. To stop it:

```bash
docker compose down
```

To update to the latest image:

```bash
docker compose pull && docker compose up -d
```

### Podman

To run in the background (detach):

```bash
podman run \
  --replace \
  --name onleiharr \
  --restart on-failure:5 \
  -d \
  -v ~/onleiharr/config:/config \
  -v ~/onleiharr/downloads:/downloads \
  ghcr.io/m1n3rva/dockerized-onleiharr-libgourou:latest
```

To stop:

```bash
podman stop onleiharr && podman rm onleiharr
```

### Systemd User Service

For a persistent system-level service, install a systemd user unit:

```bash
# Run once to create the unit file
docker run --rm -it \
  -v ~/onleiharr/config:/config \
  -v ~/onleiharr/downloads:/downloads \
  ghcr.io/m1n3rva/dockerized-onleiharr-libgourou:latest \
  --install-as-user-systemd

# Reload and enable
systemctl --user daemon-reload
systemctl --user enable --now onleiharr
```

To check status:

```bash
journalctl --user -u onleiharr -f
```

---

## Configuration Reference

### onleiharr.toml

| Section | Key | Description | Default |
|---------|-----|-------------|---------|
| `[general]` | `poll_interval_secs` | How often to poll monitored products/categories | `300.0` |
| | `watch_product_ids` | Direct product or series watches | `[]` |
| `[[watch_categories]]` | `description` | Human-readable category label | *(required)* |
| | `category_ids` | Onleihe v3 category IDs | `[]` |
| | `category_urls` | Category search URLs (IDs extracted automatically) | `[]` |
| | `keywords` | Keywords to trigger auto-lend on category matches | `[]` |
| | `sort_field` | Sort order: `licence.stockChangedTimestamp` or `publicationDate` | `licence.stockChangedTimestamp` |
| `[credentials]` | `host` | Onleihe host (e.g. `niedersachsen.onleihe.de`) | — |
| | `library_name` | Library name | — |
| | `auth_type` | `password` or `open_id` | `password` |
| | `username` / `password` | Onleihe credentials (use with `auth_type = "password"`) | — |
| `[notification]` | `urls` | Apprise notification URLs | *(optional)* |
| | `test_notification` | Send a test notification on startup | `false` |
| `[gourou]` | `bin_dir` | Path to libgourou binaries | `/usr/local/bin` |
| | `download_dir` | Where to save downloaded ebooks | `/downloads` |
| | `download_permissions` | File mode for downloads | `0644` |
| | `timeout_secs` | Download timeout in seconds | `30.0` |
| | `remove_drm` | Enable DRM removal (⚠️ legal considerations) | `false` |
| | `remove_drm_ack` | Acknowledge DRM removal risk | *(required if `remove_drm = true`)* |
| | `lendings_poll_interval_secs` | Interval for scanning "Mein Konto" loans | `21600.0` |
| | `lendings_notify` | Notify on MyBib downloads | `true` |

### Environment Overrides

Override config values with environment variables:

| Variable | Description |
|----------|-------------|
| `ONLEIHARR_CONFIG` | Custom path to `onleiharr.toml` |
| `ONLEIHARR_USERNAME`, `ONLEIHARR_PASSWORD` | Onleihe credentials |
| `ONLEIHARR_HOST`, `ONLEIHARR_ONLEIHE_NAME` | Onleihe host and display name |
| `ONLEIHARR_LIBRARY_NAME`, `ONLEIHARR_LIBRARY_ID` | Library identifier |
| `ONLEIHARR_AUTH_TYPE`, `ONLEIHARR_SESSION_PATH` | OIDC auth type and session file path |
| `ONLEIHARR_WATCH_PRODUCT_IDS` | Space-separated product/series IDs |
| `ONLEIHARR_POLL_INTERVAL` | Override poll interval (seconds) |
| `ONLEIHARR_GOUROU_BIN_DIR` | Override libgourou binary directory |
| `ONLEIHARR_GOUROU_DOWNLOAD_DIR` | Override download directory |
| `TZ` | Timezone (e.g. `Europe/Berlin`) |

---

## Available Images

The image is built and published automatically via CI. Pull the latest:

```bash
docker pull ghcr.io/m1n3rva/dockerized-onleiharr-libgourou:latest
```

**Image size** includes Playwright and Chromium (~600–800 MB) to support automated OIDC login for external libraries (e.g. Münchner Stadtbibliothek). If you only need password-based auth, you can pin to an older image tag that predates the Playwright dependency.

### Version Schema

Images use a composite version: `{onleiharr_version}[-{suffix}]-{revision}`

| Tag | Example | Description |
|-----|---------|-------------|
| `{onleiharr_version}-{revision}` | `0.3.0-1` | Full version — pin to exact build |
| `{onleiharr_version}` | `0.3.0` | Latest revision of this onleiharr version |
| `latest` | `latest` | Always the newest build |
| `sha-{commit}` | `sha-e3b0c44` | Build tied to a specific commit |

- **revision** — auto-incremented per onleiharr version; resets to `1` when onleiharr or suffix changes
- **suffix** — optional marker for local container changes (set via `ARG IMAGE_SUFFIX` in `Dockerfile`); e.g., `0.3.0-container-2`
- Pre-release onleiharr versions (beta, rc, alpha) skip version tagging; only `latest` + `sha-*` are pushed until a stable version is available

Git tags follow the same scheme with a `v` prefix (e.g., `v0.3.0-1`).

### Development Image (OIDC beta)

A development image (`:dev`) is automatically built from the `oidc_autologin` fork of Onleiharr. It includes the latest OIDC external-auth features (e.g., `onleiharr.external_auth`) that may not yet be on PyPI.

Pull the dev image:

```bash
docker pull ghcr.io/m1n3rva/dockerized-onleiharr-libgourou:dev
# or by commit sha
docker pull ghcr.io/m1n3rva/dockerized-onleiharr-libgourou:oidc-dev-{sha}
```

Build locally:

```bash
./buildimage.sh dev
```

The dev image is tagged as `dev` on every push to `main` and also has a `oidc-dev-{sha}` tag for reproducibility. Use it to test new OIDC features before they reach a stable release.

### Test Builds for Branches

Test images built from arbitrary branches of any Onleiharr repository (e.g., to evaluate open pull requests) are published automatically as `test-<branch>` tags, where `<branch>` is the branch name with invalid characters replaced by `-` (e.g., `integration/pr-11-notifications` → `test-integration-pr-11-notifications`). Each build also gets a reproducible `test-<branch>-<shortsha>` tag.

Tracked branches are configured in [`.github/branch-builds.conf`](.github/branch-builds.conf) (one `owner/repo|branch` per line). The workflow [`.github/workflows/branch-build.yml`](.github/workflows/branch-build.yml) checks tracked branches daily at 04:00 UTC and only rebuilds a branch if its head changed since the previous build.

Pull a branch test image:

```bash
docker pull ghcr.io/m1n3rva/dockerized-onleiharr-libgourou:test-integration-pr-11-notifications
```

Trigger a build on demand via **Actions → Branch Test Builds → Run workflow** with any `owner/repo` and branch, or build locally:

```bash
./buildimage.sh branch integration/pr-11-notifications
./buildimage.sh branch nzb-tuxxx/Onleiharr integration/pr-11-notifications
```

Smoke tests must pass before a branch image is pushed; on failure the previous image remains in place.

---

## Automated Updates

This repository includes an automated update workflow (`.github/workflows/auto-update.yml`) that:

- **Checks** for new stable versions of `onleiharr` (from PyPI)
- **Bumps** the pinned version in `Dockerfile` via a pull request
- **Runs smoke tests** on the updated image
- **Auto-merges** the PR if tests pass, triggering a build with the new version tag
- **Pushes** the updated image to GitHub Container Registry (GHCR)

### Version Tagging

When the merged changes are pushed to `main`, the CI workflow automatically:

1. Computes the next version based on the `ONLEIHARR_VERSION` and `IMAGE_SUFFIX` in `Dockerfile`
2. Builds and pushes the image with the computed version tag
3. Creates a lightweight git tag (`v{version}`) for the release

### Update Policy

| Dependency | Source | Policy |
|---|---|---|
| `onleiharr` | PyPI (pypi.org) | Stable releases only (no pre-releases) |
| Base image (`bcliang/docker-libgourou:ubuntu`) | Docker Hub | `ubuntu` tag |

- **Schedule**: Every Monday at 03:00 UTC, plus manual trigger via GitHub UI
- **Smoke tests**: Verifies `onleiharr --help`, `onleiharr --version`, `acsmdownloader --help`, `adept_activate --help`, Playwright + `onleiharr.external_auth` imports (dev builds fail on missing `external_auth`; stable builds skip it), and that the Chromium browser binary is present
- **Downgrade guard**: The workflow never downgrades a version; it only updates when a strictly newer version is available

---

## Multiple Instances

To run multiple Onleiharr instances (e.g., for different libraries), use separate directories and container names:

```yaml
services:
  onleiharr-berlin:
    image: ghcr.io/m1n3rva/dockerized-onleiharr-libgourou:latest
    container_name: onleiharr-berlin
    restart: on-failure:5
    volumes:
      - ~/onleiharr/berlin/config:/config
      - ~/onleiharr/berlin/downloads:/downloads
    environment:
      - TZ=Europe/Berlin

  onleiharr-munich:
    image: ghcr.io/m1n3rva/dockerized-onleiharr-libgourou:latest
    container_name: onleiharr-munich
    restart: on-failure:5
    volumes:
      - ~/onleiharr/munich/config:/config
      - ~/onleiharr/munich/downloads:/downloads
    environment:
      - TZ=Europe/Berlin
```

```bash
mkdir -p ~/onleiharr/{berlin,munich}/{config,downloads}
docker compose up -d
```

---

## Data Backup

The following files and directories contain user data that should be backed up:

| Path | Contents |
|------|----------|
| `~/onleiharr/config/onleiharr.toml` | Main configuration file (credentials, monitored URLs, etc.) |
| `~/onleiharr/downloads/` | Downloaded ebooks (`.epub` files) |
| `~/.config/adept/` | ADEPT license database (required for downloading DRM-protected ebooks) |

To backup:

```bash
# Backup everything
tar czf ~/onleiharr-backup-$(date +%Y%m%d).tar.gz \
  ~/onleiharr/config/onleiharr.toml \
  ~/onleiharr/downloads/ \
  ~/.config/adept/

# Restore
tar xzf ~/onleiharr-backup-YYYYMMDD.tar.gz
```

**Note:** The ADEPT license (`~/.config/adept/`) is tied to the machine that created it. Restoring it on a different machine may require running `adept_activate --anonymous` again.

---

## Container Health Check

To verify Onleiharr is functioning correctly:

### Check the entrypoint responds

```bash
docker run --rm --entrypoint bash \
  -v ~/onleiharr/config:/config \
  ghcr.io/m1n3rva/dockerized-onleiharr-libgourou:latest \
  -c 'onleiharr --version && acsmdownloader --help && adept_activate --help'
```

### Check a single run completes

```bash
docker run --rm \
  -v ~/onleiharr/config:/config \
  ghcr.io/m1n3rva/dockerized-onleiharr-libgourou:latest \
  --once
```

### Check container uptime and restart count

```bash
docker inspect --format='{{.State.Status}} (restarts: {{.RestartCount}})' onleiharr
# Example output: running (restarts: 0)
```

A high restart count indicates configuration issues — check the logs:

```bash
docker logs --tail 50 onleiharr
```

---

## Troubleshooting

### Container crashes and restarts in a loop

The container is configured with `restart: on-failure:5` (or `--restart on-failure:5`) to **prevent crash loops**. This means Podman/Docker will attempt to restart the container up to **5 times** before giving up.

If your container keeps crashing:

1. Check the logs to identify the error:
   ```bash
   docker logs onleiharr
   # or
   podman logs onleiharr
   ```
2. Common issues:
   - **Missing config**: Ensure `onleiharr.toml` exists and is valid TOML
   - **Invalid credentials**: Test with `docker run --rm -v ~/onleiharr/config:/config ghcr.io/... --once`
   - **Network issues**: Onleiharr needs outbound access to Onleihe servers and notification services
3. Reset the restart counter after fixing the issue:
   ```bash
   docker rm onleiharr  # then start fresh
   ```

### No notifications received

- Verify your Apprise notification URL is correct and test it
- Add `test_notification = true` to `[notification]` in `onleiharr.toml` and restart to send a test
- Check logs with `--log-level DEBUG`:
  ```bash
  docker run ... --log-level DEBUG
  ```

### Downloads not working

- Ensure `acsmdownloader` is in the expected path (`/usr/local/bin` by default)
- Verify ADEPT license is initialized: `adept_activate --anonymous`
- Check that `download_dir` in `[gourou]` maps to a writable volume
- Confirm the `[gourou]` section in `onleiharr.toml` is present and enabled

### How to force an update before the weekly schedule

Run the workflow manually on GitHub:
1. Go to [Actions → Auto-Update Dependencies](https://github.com/m1n3rva/dockerized-onleiharr-libgourou/actions/workflows/auto-update.yml)
2. Click **"Run workflow"** → **"Run workflow"**

Or trigger a rebuild of the latest image:

```bash
docker pull ghcr.io/m1n3rva/dockerized-onleiharr-libgourou:latest
docker compose down && docker compose up -d
```

---

## Development

For local development/testing, you can use the `buildimage.sh` and `runimage.sh` scripts.

### Smoke tests

A basic smoke test suite verifies that the installed binaries work correctly:

```bash
./buildimage.sh
podman run --rm dockerized-onleiharr-libgourou:latest /tests/smoke.sh
```

Or run them via the provided build script with an override:

```bash
podman build -t smoke-test .
podman run --rm smoke-test /tests/smoke.sh
```

### Build the dev image (OIDC fork)

To build and test against the OIDC autologin fork:

```bash
./buildimage.sh dev
podman run --rm --entrypoint bash \
  -e ONLEIHARR_SOURCE=git+https://github.com/m1n3rva/Onleiharr.git@oidc_autologin \
  -v "$(pwd)/tests:/tests" \
  dockerized-onleiharr-libgourou:dev /tests/smoke.sh
```

---

## License

MIT
