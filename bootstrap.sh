#!/bin/bash
# Download the complete project without requiring Git or Command Line Tools.
set -euo pipefail

if [[ "$(uname -s)" != Darwin ]]; then
  printf 'Этот установщик предназначен для macOS.\n' >&2
  exit 1
fi

WORK_DIR="$(mktemp -d "${TMPDIR:-/tmp}/mac-for-mom.XXXXXX")"
trap 'rm -rf "$WORK_DIR"' EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

curl --fail --silent --show-error --location --proto '=https' --tlsv1.2 --retry 2 \
  https://github.com/calmmage/mac-for-mom/archive/refs/heads/main.zip \
  -o "$WORK_DIR/project.zip"
ditto -x -k "$WORK_DIR/project.zip" "$WORK_DIR"

/bin/bash "$WORK_DIR/mac-for-mom-main/install.sh" "$@"
