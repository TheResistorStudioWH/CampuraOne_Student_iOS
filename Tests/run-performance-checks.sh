#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
CAMAP_SWIFT_SOURCES=${CAMAP_SWIFT_SOURCES:-"../../../Web-学校端/CampuraOne_Camap_SDK/swift/Sources/CamapKit"}
work=$(mktemp -d /private/tmp/campura-perf.XXXXXX)
trap 'rm -rf "$work"' EXIT HUP INT TERM
swiftc -O -parse-as-library -emit-library -emit-module -module-name CamapKit \
  -module-cache-path "$work/cache" "$CAMAP_SWIFT_SOURCES"/*.swift \
  -o "$work/libCamapKit.dylib" -emit-module-path "$work/CamapKit.swiftmodule"
swiftc -O -parse-as-library -module-cache-path "$work/cache" \
  -I "$work" -L "$work" -lCamapKit -Xlinker -rpath -Xlinker "$work" \
  CampuraOne/API/APIDate.swift CampuraOne/DataStructure/Data-Announce.swift \
  CampuraOne/DataStructure/Data-Navigation.swift \
  'CampuraOne/Views/Map Layer/CampusMap/CampusMapGeometry.swift' \
  'CampuraOne/ICS ToolKit/ICSEventItem.swift' 'CampuraOne/ICS ToolKit/CourseScheduleResolver.swift' \
  'CampuraOne/ICS ToolKit/SchoolCalendarCore.swift' Tests/PerformanceChecks.swift \
  -o "$work/checks"
"$work/checks"
