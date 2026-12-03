#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p build
swiftc -O Tests/*.swift Sources/*.swift -o build/MumuDeskTests
build/MumuDeskTests "$@"
