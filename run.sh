#!/bin/bash

set -e

usage() {
    echo "Usage: ./run.sh [setup|fixture-name]" >&2
    exit 2
}

if (( $# > 1 )); then
    usage
fi
if (( $# == 1 )) && [[ $1 != setup ]]; then
    if [[ ! $1 =~ ^[a-zA-Z0-9_][a-zA-Z0-9_-]*$ || ! -f "fixtures/$1.json" ]]; then
        echo "Expected a fixture name from fixtures/ without the .json extension." >&2
        usage
    fi
fi

# Check if Zig is installed
if ! command -v zig &> /dev/null; then
    echo "Error: Zig is not installed!"
    echo ""
    echo "Please install Zig from: https://ziglang.org/download/"
    if [[ "$OSTYPE" == "darwin"* ]]; then
        echo "  brew install zig"
    fi
    exit 1
fi

if (( $# == 0 )); then
    if ! command -v bunx &> /dev/null; then
        echo "Error: the full suite needs bunx to serve results.md. Install Bun or run a single fixture." >&2
        exit 1
    fi
    zig build benchmark
    echo ""
    echo "Starting markserv to display results..."
    bunx markserv ./results.md
elif [[ $1 == setup ]]; then
    zig build
else
    zig build benchmark-single "-Dbench=$1"
fi
