#!/bin/bash
if [ "$1" = "stop" ]; then
    docker ps --quiet | xargs docker stop --time 5 >/dev/null 2>&1
fi

case $NESOS_LANGUAGE in
    fr) running="actifs sur" stop="Tout arrêter" ;;
    es) running="activos de" stop="Parar todos" ;;
    *) running="running of" stop="Stop all" ;;
esac

list=$(docker ps --all --format '{{json .}}') || exit 1
echo "$list" | jq --slurp --arg caption "$running" --arg stop "$stop" '
([.[] | select(.State == "running")] | length) as $running | {
  title: "Docker", icon: "shippingbox.fill", color: "blue",
  value: $running, caption: "\($caption) \(length)",
  rows: (sort_by(.State != "running") | map({
    label: .Names, value: .Status, icon: "circle.fill",
    color: (if .State == "running" then "green" else "white" end)
  })),
  buttons: (if $running > 0 then [{ title: $stop, action: "stop" }] else [] end),
  refresh: 15
}'
