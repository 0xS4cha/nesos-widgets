#!/bin/bash
# Glasses of water drunk today. It stays on this Mac, in the file below, and is sent to nobody.
GOAL=${NESOS_OPTION_GOAL:-8}
FILE="$HOME/Library/Application Support/Nesos/Water.txt"

export LC_ALL=C
case $NESOS_LANGUAGE in
    fr) words='{"title":"Eau","glasses":"verres aujourd’hui","done":"Objectif atteint","days":"jours d’affilée","add":"+1 verre","undo":"−1"}' ;;
    es) words='{"title":"Agua","glasses":"vasos hoy","done":"Objetivo cumplido","days":"días seguidos","add":"+1 vaso","undo":"−1"}' ;;
    *)  words='{"title":"Water","glasses":"glasses today","done":"Goal reached","days":"days in a row","add":"+1 glass","undo":"−1"}' ;;
esac
[[ $GOAL =~ ^[1-9][0-9]?$ ]] || GOAL=8

mkdir -p "$(dirname "$FILE")" && touch "$FILE" || exit 1
today=$(date +%Y-%m-%d)

# One line a day: the day and its glasses, separated by a tab.
case $1 in
    add | undo)
        awk -F '\t' -v OFS='\t' -v today="$today" -v step="$([[ $1 == add ]] && echo 1 || echo -1)" '
            $1 == today { count = $2; next } { print }
            END { count += step; print today, (count < 0 ? 0 : count > 99 ? 99 : count) }' "$FILE" > "$FILE.new" && mv "$FILE.new" "$FILE" ;;
esac

# The page starts afresh at midnight.
midnight=$(date -j -v+1d -f "%Y-%m-%d %H:%M:%S" "$today 00:00:05" +%s)
left=$((midnight - $(date +%s)))

jq -Rs --argjson w "$words" --argjson goal "$GOAL" --arg today "$today" --argjson refresh "$((left < 5 ? 5 : left < 3600 ? left : 3600))" '
def number: strptime("%Y-%m-%d") | mktime / 86400;
($today | number) as $now
| (reduce (split("\n")[] | split("\t") | select(length == 2)) as [$day, $count] ({}; .[$day | number | tostring] = ($count | tonumber))) as $log
| ($log[$now | tostring] // 0) as $count
# Today only counts once the goal is reached, and does not break the streak before that.
| ({ day: (if $count >= $goal then $now else $now - 1 end), n: 0 }
    | until(($log[.day | tostring] // 0) < $goal; .day -= 1 | .n += 1) | .n) as $streak
| {
    title: $w.title, icon: "drop.fill", color: "cyan",
    value: "\($count) / \($goal)", compact: "\($count)/\($goal)",
    caption: ((if $count >= $goal then $w.done else $w.glasses end) + (if $streak > 1 then ", \($streak) \($w.days)" else "" end)),
    progress: ([$count / $goal, 1] | min),
    buttons: ([{ title: $w.add, action: "add" }] + (if $count > 0 then [{ title: $w.undo, action: "undo" }] else [] end)),
    refresh: $refresh
}' "$FILE"
