#!/bin/sh
set -eu
CAMPURA_IOS_ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
CAMPURA_CHECK_DIR=$(mktemp -d /private/tmp/campura-api-configuration.XXXXXX)
trap 'rm -rf "$CAMPURA_CHECK_DIR"' EXIT HUP INT TERM
cd "$CAMPURA_IOS_ROOT"
swiftc -parse-as-library -module-cache-path "$CAMPURA_CHECK_DIR/cache" \
  CampuraOne/API/APIConfig.swift Tests/APIConfigurationChecks.swift \
  -o "$CAMPURA_CHECK_DIR/checks"
"$CAMPURA_CHECK_DIR/checks"
