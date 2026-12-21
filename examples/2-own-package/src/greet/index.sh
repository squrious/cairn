#!/usr/bin/env bash

require ./src/format

greet::hello() {
    __greet::format "${1:?name}"
}
