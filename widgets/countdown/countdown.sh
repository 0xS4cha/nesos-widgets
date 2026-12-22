#!/bin/bash
# One date per line, year-month-day, then its name.
DATES=${NESOS_OPTION_DATES-"2027-01-01 New Year
2027-06-21 Summer"}

case $NESOS_LANGUAGE in
    fr) title="Compte à rebours" until="jours avant" days="jours" none="Aucune date à venir" ;;
    es) title="Cuenta atrás" until="días para" days="días" none="Ninguna fecha próxima" ;;
    *) title="Countdown" until="days until" days="days" none="No date ahead" ;;
esac

today=$(date -j -f "%Y-%m-%d %H:%M" "$(date +%Y-%m-%d) 12:00" +%s)
echo "$DATES" | while read -r day name; do
    [ -n "$day" ] || continue
    then=$(date -j -f "%Y-%m-%d %H:%M" "$day 12:00" +%s) || exit 1
    left=$(( (then - today + 43200) / 86400 ))
    [ "$left" -ge 0 ] && jq --null-input --arg label "$name" --argjson left "$left" '{ $label, $left }'
done | jq --slurp --arg title "$title" --arg until "$until" --arg days "$days" --arg none "$none" 'sort_by(.left) | {
  title: $title, icon: "calendar.badge.clock", color: "pink",
  value: (.[0].left // "–"), caption: (if length > 0 then "\($until) \(.[0].label)" else $none end),
  rows: (.[1:] | map({ label: .label, value: "\(.left) \($days)" })),
  refresh: 3600
}'
