#!/bin/sh
set -eu
CAMPURA_IOS_ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
CAMPURA_CHECK_DIR=$(mktemp -d /private/tmp/campura-watch-calendar.XXXXXX)
trap 'rm -rf "$CAMPURA_CHECK_DIR"' EXIT HUP INT TERM
cd "$CAMPURA_IOS_ROOT"
swiftc -parse-as-library -module-cache-path "$CAMPURA_CHECK_DIR/cache" \
  CampuraOne/API/APIConfig.swift \
  'CampuraOne/ICS ToolKit/ICSEventItem.swift' \
  'CampuraOne/ICS ToolKit/SimpleICSParser.swift' \
  'CampuraOne/ICS ToolKit/SchoolCalendarCore.swift' \
  'CampuraOne/ICS ToolKit/CourseScheduleResolver.swift' \
  CampuraOne/ViewModels/LoadableListViewModel.swift \
  CampuraOneWatch/WatchAPI.swift CampuraOneWatch/WatchCalendarData.swift \
  CampuraOneWatch/WatchScheduleStore.swift Tests/WatchCalendarChecks.swift \
  -o "$CAMPURA_CHECK_DIR/checks"
"$CAMPURA_CHECK_DIR/checks"
