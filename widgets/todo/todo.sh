#!/bin/bash
# A list of things to do. Type to add one, click one when it is done.
# It stays on this Mac, in the file below, and is sent to nobody.
FILE="$HOME/Library/Application Support/Nesos/Todo.txt"

export LC_ALL=en_US.UTF-8
case $NESOS_LANGUAGE in
    fr) words='{"title":"À faire","left":"à faire","none":"Tout est fait","add":"Ajouter une tâche","clear":"Effacer les faites"}' ;;
    es) words='{"title":"Tareas","left":"por hacer","none":"Todo hecho","add":"Añadir una tarea","clear":"Borrar las hechas"}' ;;
    *)  words='{"title":"To do","left":"to do","none":"All done","add":"Add a task","clear":"Clear the done ones"}' ;;
esac

mkdir -p "$(dirname "$FILE")" && touch "$FILE" || exit 1

# One task a line: its number, "open" or "done", and its text, separated by tabs.
change() { awk -F '\t' -v OFS='\t' "$@" "$FILE" > "$FILE.new" && mv "$FILE.new" "$FILE"; }

case $1 in
    add) printf '%s\topen\t%s\n' "$(date +%s)$RANDOM" "$(printf '%s' "$2" | tr '\t\n' '  ' | cut -c 1-200)" >> "$FILE" ;;
    toggle:*) change -v id="${1#toggle:}" '$1 == id { $2 = ($2 == "open" ? "done" : "open") } { print }' ;;
    clear) change '$2 == "open"' ;;
esac

jq -Rs --argjson w "$words" '
[split("\n")[] | select(. != "") | split("\t") | { id: .[0], done: (.[1] == "done"), text: .[2] }]
| map(select(.done | not)) as $open | map(select(.done)) as $done
| {
    title: $w.title, icon: "checklist", color: "indigo",
    value: ($open | length), caption: (if ($open | length) > 0 then $w.left else $w.none end),
    rows: ([
        ($open[] | { label: .text, icon: "circle", action: "toggle:\(.id)" }),
        ($done | reverse[] | { label: .text, icon: "checkmark.circle.fill", color: "green", action: "toggle:\(.id)" })
    ] | .[:20]),
    input: { action: "add", placeholder: $w.add },
    buttons: (if ($done | length) > 0 then [{ title: $w.clear, action: "clear" }] else [] end),
    refresh: 3600
}' "$FILE"
