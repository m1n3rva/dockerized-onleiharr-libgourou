#!/bin/bash
set -eu

IMAGE_TAG="${1:-}"

sanitize_tag() {
  printf '%s' "$1" | sed 's|[^a-zA-Z0-9_.-]|-|g'
}

case "$IMAGE_TAG" in
  dev)
    echo "Building dev image from OIDC fork..."
    podman build \
      --build-arg ONLEIHARR_SOURCE=git+https://github.com/m1n3rva/Onleiharr.git@oidc_autologin \
      -t dockerized-onleiharr-libgourou:dev .
    ;;
  branch)
    if [ -z "${3:-}" ]; then
      REPO="nzb-tuxxx/Onleiharr"
      BRANCH="${2:-}"
    else
      REPO="$2"
      BRANCH="$3"
    fi
    if [ -z "$BRANCH" ]; then
      echo "Usage: $0 branch [<owner/repo>] <branch>" >&2
      exit 1
    fi
    SANITIZED=$(sanitize_tag "$BRANCH")
    echo "Building test image from ${REPO}@${BRANCH}..."
    podman build \
      --build-arg "ONLEIHARR_SOURCE=git+https://github.com/${REPO}.git@${BRANCH}" \
      -t "dockerized-onleiharr-libgourou:test-${SANITIZED}" .
    ;;
  *)
    podman build -t dockerized-onleiharr-libgourou .
    ;;
esac