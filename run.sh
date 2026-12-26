#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"

usage() {
    echo "Usage: ./run.sh [setup | fixture-name | --serve]" >&2
    exit 2
}

require() {
    for program in "$@"; do
        command -v "$program" >/dev/null || {
            echo "Missing prerequisite: $program" >&2
            exit 1
        }
    done
}

(( $# <= 1 )) || usage
mode=${1-}
case "$mode" in
    setup|--serve|"") ;;
    *)
        [[ "$mode" =~ ^[[:alnum:]_][[:alnum:]_-]*$ && -f "fixtures/$mode.json" ]] || usage
        ;;
esac

require zig cargo go bun
if [[ "$mode" == setup ]]; then
    require python3 node npm
    python3 -m venv .venv
    .venv/bin/python -m pip install -r requirements.txt
    npm ci
    zig build
    exit 0
fi

require hyperfine
if [[ ! -x .venv/bin/python ]]; then
    echo "Missing Python environment. Run ./run.sh setup first." >&2
    exit 1
fi

if [[ -n "$mode" && "$mode" != --serve ]]; then
    exec zig build benchmark-single "-Dbench=$mode"
fi

require node
if [[ "$mode" == --serve ]]; then
    require markserv
fi
zig build benchmark
if [[ "$mode" == --serve ]]; then
    [[ -s results.md ]] || { echo "No benchmark report generated" >&2; exit 1; }
    exec markserv ./results.md
fi
