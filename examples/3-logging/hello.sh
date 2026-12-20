#!/usr/bin/env bash
set -euo pipefail

# shellcheck source=/dev/null
. "$(dirname "${BASH_SOURCE[0]}")/lib/cairn.sh"

log::channel hello
require ./src/greet

if [[ "${1:-}" == "-v" ]]; then
    log::set_level debug
    shift
fi

greet::hello "${1:-world}"
log::info "done"
