#!/bin/bash
export LC_ALL=C
case $NESOS_LANGUAGE in
    fr) title="Programmes les plus actifs" ;;
    es) title="Programas más activos" ;;
    *) title="Busiest programs" ;;
esac
cores=$(sysctl -n hw.ncpu)
ps -A -o %cpu=,comm= -r | head -6 | jq --raw-input --slurp --argjson cores "$cores" --arg title "$title" '
[split("\n")[] | select(length > 0) | capture("^ *(?<cpu>[0-9.]+) +(?<path>.+)$")] | {
  title: $title, icon: "flame.fill", color: "red",
  rows: map((.cpu | tonumber / $cores) as $share | {
    label: (.path | split("/") | last), progress: ([$share / 100, 1] | min), value: "\($share * 10 | round / 10)%"
  }),
  refresh: 5
}'
