#!/bin/bash
# Habits to tick every day, one a line. A number at the end is how many times a day.
# A click adds one; a click on a finished one starts it again. It stays on this Mac, in the file below.
HABITS=${NESOS_OPTION_HABITS-"Water 8
Exercise
Read"}
FILE="$HOME/Library/Application Support/Nesos/Habits.txt"

export LC_ALL=en_US.UTF-8
case $NESOS_LANGUAGE in
    fr) setup="Ajoute une habitude dans les options du widget"
        words='{"title":"Habitudes","done":"faites aujourd’hui","all":"Tout est fait","days":"j"}' ;;
    es) setup="Añade un hábito en las opciones del widget"
        words='{"title":"Hábitos","done":"hechos hoy","all":"Todo hecho","days":"d"}' ;;
    *)  setup="Add a habit in the options of the widget"
        words='{"title":"Habits","done":"done today","all":"All done","days":"d"}' ;;
esac

[[ $HABITS =~ [^[:space:]] ]] || { echo "$setup" >&2; exit 1; }
mkdir -p "$(dirname "$FILE")" && touch "$FILE" || exit 1
today=$(date +%Y-%m-%d)

# What is done: a day, a habit and a count a line, separated by tabs. The page comes from it.
page() {
    jq -Rs --argjson w "$words" --arg habits "$HABITS" --arg today "$today" --argjson refresh "$1" '
    def number: strptime("%Y-%m-%d") | mktime / 86400;
    ($today | number) as $now
    | (reduce (split("\n")[] | select(. != "") | split("\t")) as [$day, $name, $count] ({}; .[$name][$day | number | tostring] = ($count | tonumber))) as $log
    | [$habits | split("\n")[] | gsub("^\\s+|\\s+$"; "") | gsub("\t"; " ") | select(. != "")
        | (capture("^(?<name>.*\\S)\\s+(?<goal>[1-9][0-9]?)$") // { name: ., goal: "1" }) | .goal |= tonumber
        | . as $h | ($log[.name] // {}) as $days
        | .count = ($days[$now | tostring] // 0) | .done = (.count >= .goal)
        # Today only counts once it is done, and does not break the streak before that.
        | .streak = ({ day: (if .done then $now else $now - 1 end), n: 0 }
            | until(($days[.day | tostring] // 0) < $h.goal; .day -= 1 | .n += 1) | .n)]
    | reduce .[] as $h ([]; if any(.[]; .name == $h.name) then . else . + [$h] end) | .[:20] as $list
    | ($list | map(select(.done)) | length) as $done
    | {
        title: $w.title, icon: "flame.fill", color: "orange",
        value: "\($done) / \($list | length)", compact: "\($done)/\($list | length)",
        caption: (if $done == ($list | length) then $w.all else $w.done end),
        progress: ($list | map([.count / .goal, 1] | min) | add / length),
        rows: ($list | map({
            label: .name, action: "tick:\(.name)",
            icon: (if .done then "checkmark.circle.fill" else "circle" end), color: (if .done then "green" else "orange" end),
            value: ([(if .goal > 1 then "\(.count)/\(.goal)" else empty end), (if .streak > 1 then "\(.streak) \($w.days)" else empty end)] | join(" · "))
        } + (if .goal > 1 then { progress: ([.count / .goal, 1] | min) } else {} end) | if .value == "" then del(.value) else . end)),
        refresh: $refresh
    }' "$FILE"
}

if [[ $1 == tick:* ]]; then
    name=${1#tick:}
    done=$(page 60 | jq --arg action "$1" 'any(.rows[]; .action == $action and .color == "green")') || exit 1
    NAME=$name awk -F '\t' -v OFS='\t' -v today="$today" -v again="$done" '
        $1 == today && $2 == ENVIRON["NAME"] { count = $3; next } { print }
        END { print today, ENVIRON["NAME"], (again == "true" ? 0 : count + 1) }' "$FILE" > "$FILE.new" && mv "$FILE.new" "$FILE"
fi

# The page starts afresh at midnight.
midnight=$(date -j -v+1d -f "%Y-%m-%d %H:%M:%S" "$today 00:00:05" +%s)
left=$((midnight - $(date +%s)))
page $((left < 5 ? 5 : left < 3600 ? left : 3600))
