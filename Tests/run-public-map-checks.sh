#!/bin/sh
set -eu
CAMPURA_IOS_ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
CAMAP_SWIFT_SOURCES=${CAMAP_SWIFT_SOURCES:-"$CAMPURA_IOS_ROOT/../../../Web-学校端/CampuraOne_Camap_SDK/swift/Sources/CamapKit"}
CAMPURA_CHECK_DIR=$(mktemp -d /private/tmp/campura-public-map.XXXXXX)
trap 'rm -rf "$CAMPURA_CHECK_DIR"' EXIT HUP INT TERM
swiftc -parse-as-library -emit-library -emit-module -module-name CamapKit \
  -module-cache-path "$CAMPURA_CHECK_DIR/cache" \
  "$CAMAP_SWIFT_SOURCES"/*.swift -o "$CAMPURA_CHECK_DIR/libCamapKit.dylib" \
  -emit-module-path "$CAMPURA_CHECK_DIR/CamapKit.swiftmodule"
cd "$CAMPURA_IOS_ROOT"
swiftc -parse-as-library -swift-version 5 -default-isolation MainActor \
  -enable-upcoming-feature NonisolatedNonsendingByDefault -module-cache-path "$CAMPURA_CHECK_DIR/cache" \
  -I "$CAMPURA_CHECK_DIR" -L "$CAMPURA_CHECK_DIR" -lCamapKit \
  -Xlinker -rpath -Xlinker "$CAMPURA_CHECK_DIR" \
  CampuraOne/API/APIClientError.swift CampuraOne/API/APIDate.swift CampuraOne/API/APIConfig.swift \
  CampuraOne/API/PublicCampusMapSync.swift CampuraOne/DataStructure/PublicCampusMapManifest.swift \
  CampuraOne/DataStructure/Data-Navigation.swift CampuraOne/DataStructure/Data-Announce.swift \
  CampuraOne/DataStructure/Data-ContentPreview.swift CampuraOne/DataStructure/Data-Shop.swift \
  'CampuraOne/DataStructure/Data-ADs&Sales.swift' \
  'CampuraOne/Views/Map Layer/CampusMap/CampusMapGeometry.swift' \
  CampuraOne/ViewModels/Navigation/*.swift Tests/PublicCampusMapChecks.swift \
  -o "$CAMPURA_CHECK_DIR/checks"
fixtures=${CAMPURA_MAP_FIXTURES:-"$CAMPURA_IOS_ROOT/../../../Server/docs/fixtures/public-map-v1"}
for phase in install restart withdraw races; do
  "$CAMPURA_CHECK_DIR/checks" "$CAMPURA_CHECK_DIR/cache-data" "$fixtures" "$phase"
done
