#!/bin/bash
#
# Serious Sam Classic Vulkan for Apple Silicon — one-line installer.
#
# From the internet:
#   curl -fsSL https://raw.githubusercontent.com/totalfractal/serious-sam-classic-vulkan-macos/main/quick-install.sh | bash
#
# Or from a local checkout:
#   bash quick-install.sh
#
# Pass the path(s) to your own game folders after "--", for example:
#   curl -fsSL .../quick-install.sh | bash -s -- "/path/to/Serious Sam Classic TFE"
#   curl -fsSL .../quick-install.sh | bash -s -- --only tfe
#
# This file only bootstraps (downloads the repository archive and calls
# scripts/install.sh). All the actual work lives there.

set -euo pipefail

REPO_OWNER="${SS_REPO_OWNER:-totalfractal}"
REPO_NAME="${SS_REPO_NAME:-serious-sam-classic-vulkan-macos}"
REF="${SS_REF:-main}"
ARCHIVE_URL="${SS_ARCHIVE_URL:-https://github.com/${REPO_OWNER}/${REPO_NAME}/archive/refs/heads/${REF}.tar.gz}"

# If we were started from a checkout of this repository, use that checkout
# directly — no download.
if [ -n "${BASH_SOURCE[0]:-}" ] && [ -f "${BASH_SOURCE[0]}" ]; then
    HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
    if [ -f "$HERE/scripts/install.sh" ]; then
        exec bash "$HERE/scripts/install.sh" "$@"
    fi
fi

say() { printf '\033[1;36m==>\033[0m %s\n' "$*"; }
die() { printf '\033[1;31m[error]\033[0m %s\n' "$*" >&2; exit 1; }

command -v curl >/dev/null 2>&1 || die "Нужен curl (он есть в macOS)."
command -v tar  >/dev/null 2>&1 || die "Нужен tar (он есть в macOS)."

TMP="$(mktemp -d "${TMPDIR:-/tmp}/ss-quick-install.XXXXXX")"
cleanup() { rm -rf -- "$TMP"; }
trap cleanup EXIT

say "Скачиваю установщик Serious Sam Classic Vulkan для macOS…"
if ! curl -fsSL --retry 3 -o "$TMP/repo.tar.gz" "$ARCHIVE_URL"; then
    cat >&2 <<EOF
[error] Не удалось скачать $ARCHIVE_URL
        Проверьте интернет и что репозиторий уже опубликован.
        Если репозиторий называется иначе, задайте:
          SS_REPO_OWNER=user SS_REPO_NAME=repo bash <этот скрипт>
EOF
    exit 1
fi

mkdir -p "$TMP/repo"
if ! tar -xzf "$TMP/repo.tar.gz" -C "$TMP/repo" --strip-components=1; then
    die "Не удалось распаковать архив установщика."
fi

bash "$TMP/repo/scripts/install.sh" "$@"
