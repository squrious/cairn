#!/usr/bin/env bash

greet::hello() {
    printf 'Hello, %s!\n' "${1:?name}"
}
