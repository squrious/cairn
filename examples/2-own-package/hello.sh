#!/usr/bin/env bash
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=/dev/null
. "${HERE}/lib/cairn.sh"
require::add_path "${HERE}/src"

require greet

greet::hello "${1:-world}"
