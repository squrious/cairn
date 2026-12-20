#!/usr/bin/env bash
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=/dev/null
. "${HERE}/lib/cairn.sh"
require::add_path "${HERE}/lib"
require fancy-logger

log::channel hello
require ./src/greet

log::set_level debug
log::set_channels "-greet"

greet::hello "${1:-world}"
log::info "done"
