#!/usr/bin/env bash
set -euo pipefail

# shellcheck source=/dev/null
. "$(dirname "${BASH_SOURCE[0]}")/lib/cairn.sh"
cairn::path::register ./lib
require fancy-logger

log::channel hello
require ./src/greet

log::set_level debug
log::set_channels "-greet"

greet::hello "${1:-world}"
log::info "done"
