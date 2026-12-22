#!/bin/bash
# Names as listed in /usr/share/zoneinfo
ZONES=${NESOS_OPTION_ZONES-"America/Los_Angeles
America/New_York
Europe/London
Asia/Tokyo
Australia/Sydney"}

case $NESOS_LANGUAGE in
    fr) title="Horloges du monde" locale=fr_FR.UTF-8 ;;
    es) title="Relojes del mundo" locale=es_ES.UTF-8 ;;
    *) title="World clocks" locale=en_US.UTF-8 ;;
esac

echo "$ZONES" | while read -r zone; do
    [ -f "/usr/share/zoneinfo/$zone" ] || continue
    hour=$(TZ="$zone" date +%H)
    [ "$hour" -ge 7 ] && [ "$hour" -lt 20 ] && icon=sun.max.fill color=yellow || icon=moon.fill color=indigo
    city=${zone##*/}
    jq --null-input --arg label "${city//_/ }" --arg value "$(TZ="$zone" LC_ALL=$locale date '+%a %H:%M')" --arg icon $icon --arg color $color \
        '{ label: $label, value: $value, icon: $icon, color: $color }'
done | jq --slurp --arg title "$title" '{ title: $title, icon: "globe", color: "indigo", rows: ., refresh: 20 }'
