#!/usr/bin/env bash

# Private to the package: the `__` prefix says so.
__greet::format() {
    printf 'Hello, %s!\n' "${1^^}"
}
