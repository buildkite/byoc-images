#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p ../artifacts
stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
CGO_ENABLED=0 GOOS=linux GOARCH=amd64 go build -trimpath -o "$stage/microvm-runner" main.go
python3 -m zipfile -c ../artifacts/runtime.zip Dockerfile "$stage/microvm-runner"
