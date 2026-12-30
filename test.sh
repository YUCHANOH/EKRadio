#!/bin/zsh
set -e
cd "${0:A:h}"
mkdir -p build
swiftc Relay.swift tests/main.swift -o build/tests
build/tests
