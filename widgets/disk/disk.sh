#!/bin/bash
# Free space, and the size of the folders that grow without a word. It deletes nothing and contacts nobody.
# It only measures the folders below and, if you name a folder of projects, the node_modules inside.
PROJECTS=${NESOS_OPTION_PROJECTS:-}

if [ "$1" = "storage" ]; then
    open "x-apple.systempreferences:com.apple.settings.Storage"
fi

export LC_ALL=C
case $NESOS_LANGUAGE in
    fr) words='{"title":"Disque","free":"libres sur","used":"Utilisé","caches":"Caches des apps","simulators":"Simulateurs","slow":"Trop long à mesurer","manage":"Gérer","units":["Go","Mo"],"mark":","}' ;;
    es) words='{"title":"Disco","free":"libres de","used":"Usado","caches":"Cachés de las apps","simulators":"Simuladores","slow":"Demasiado lento de medir","manage":"Gestionar","units":["GB","MB"],"mark":","}' ;;
    *)  words='{"title":"Disk","free":"free of","used":"Used","caches":"App caches","simulators":"Simulators","slow":"Too slow to measure","manage":"Manage","units":["GB","MB"],"mark":"."}' ;;
esac

read -r total free < <(df -k /System/Volumes/Data | awk 'NR == 2 { print $2 * 1024, $4 * 1024 }')
# What the Finder shows: it counts the space macOS can free by itself.
finder=$(osascript -l JavaScript -e 'ObjC.import("Foundation"); const room = $()
    $.NSURL.fileURLWithPath("/System/Volumes/Data").getResourceValueForKeyError(room, "NSURLVolumeAvailableCapacityForImportantUsageKey", null); room.js' 2>/dev/null)
[[ $finder =~ ^[1-9][0-9]*$ ]] && free=$finder

# Runs a command for 7 seconds at most, then stops it and what it started.
limit() {
    perl -e '$child = fork // exit 1; if (!$child) { setpgrp; exec @ARGV or exit 1 }
        $SIG{ALRM} = sub { kill "KILL", -$child; exit 1 }; alarm 7; wait; exit($? ? 1 : 0)' "$@" 2>/dev/null
}

# Prints the name, the icon and the size of a folder, in KB, or -1 when it takes too long.
measure() {
    [ -d "$3" ] || return
    local size
    size=$(limit du -skx "$3" | awk '{ print $1 }')
    printf '%s\t%s\t%s\n' "$1" "$2" "${size:--1}"
}

modules() {
    local folder=${PROJECTS/#\~/$HOME} size
    [[ $folder == /* && -d $folder ]] || return
    size=$(limit bash -c 'set -o pipefail; find "$1" -maxdepth 6 -type d -name node_modules -prune -print0 | xargs -0 du -skx | awk "{ total += \$1 } END { print total + 0 }"' _ "$folder")
    printf '%s\t%s\t%s\n' node_modules shippingbox.fill "${size:--1}"
}

sizes=$(
    measure "Xcode DerivedData" hammer.fill "$HOME/Library/Developer/Xcode/DerivedData" &
    measure "Xcode Archives" archivebox.fill "$HOME/Library/Developer/Xcode/Archives" &
    measure simulators iphone "$HOME/Library/Developer/CoreSimulator" &
    measure caches tray.full.fill "$HOME/Library/Caches" &
    measure npm shippingbox.fill "$HOME/.npm" &
    measure Cargo shippingbox.fill "$HOME/.cargo" &
    measure Gradle shippingbox.fill "$HOME/.gradle" &
    modules &
    wait
)

jq -Rs --argjson w "$words" --argjson total "$total" --argjson free "$free" '
def size: if . >= 1e9 then "\(. / 1e8 | round / 10 | tostring | sub("\\."; $w.mark)) \($w.units[0])" else "\(. / 1e6 | round) \($w.units[1])" end;
(1 - $free / $total) as $used
| (if $used > 0.95 then "red" elif $used > 0.85 then "orange" else "teal" end) as $color
| {
    title: $w.title, icon: "internaldrive.fill", color: $color,
    value: "\($free / 1e9 | round) \($w.units[0])", caption: "\($w.free) \($total / 1e9 | round) \($w.units[0])",
    rows: ([{ label: $w.used, icon: "chart.pie.fill", value: "\($used * 100 | round) %", progress: $used, color: $color }]
        + ([split("\n")[] | select(. != "") | split("\t") | { label: ($w[.[0]]? // .[0]), icon: .[1], size: (.[2] | tonumber * 1024) }]
            | map(select(.size < 0 or .size >= 5e7)) | sort_by(-.size)
            | map({ label, icon, value: (if .size < 0 then $w.slow else (.size | size) end) }))),
    buttons: [{ title: $w.manage, action: "storage" }],
    refresh: 3600
}' <<< "$sizes"
