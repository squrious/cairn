#!/usr/bin/env bash

log::channel greet

greet::hello() {
    log::debug "greeting ${1:?name}"
    printf 'Hello, %s!\n' "${1}"
}
