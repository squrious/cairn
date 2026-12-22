#!/usr/bin/env bash
set -euo pipefail

# shellcheck source=/dev/null
. "$(dirname "${BASH_SOURCE[0]}")/lib/cairn.sh"
cairn::path::register ./src

require greet

greet::hello "${1:-world}"
