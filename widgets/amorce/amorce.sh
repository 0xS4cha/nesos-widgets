#!/bin/bash
# The next step of Amorce (https://amorce.sacha-dev.me), a to-do app for Mac. Needs Amorce 1.6.
# It reads the next step Amorce keeps for its widgets, asks Amorce to do the rest, and sends nothing anywhere.
FILE="${AMORCE_GLANCE:-$HOME/Library/Application Support/Amorce/glance.json}"
# From the App Store, Amorce keeps that file to itself, and this small program inside the app reads it out.
READER="${AMORCE_READER:-/Applications/Amorce.app/Contents/Helpers/amorce-mcp}"

export LC_ALL=en_US.UTF-8
case $NESOS_LANGUAGE in
    fr) words='{"start":"Commencer","pause":"Pause","resume":"Reprendre","done":"Étape faite","open":"Ouvrir Amorce","next":"Et ensuite ?","empty":"Rien en place","closed":"La journée est fermée",
        "walk":"Marche, puis reviens","add":"Noter une tâche","paused":"en pause","missing":"Ouvre Amorce 1.6 ou plus récent","left":"restantes","over":"C’est l’heure"}' ;;
    es) words='{"start":"Empezar","pause":"Pausa","resume":"Seguir","done":"Paso hecho","open":"Abrir Amorce","next":"¿Y después?","empty":"Nada en curso","closed":"El día está cerrado",
        "walk":"Camina y vuelve","add":"Anotar una tarea","paused":"en pausa","missing":"Abre Amorce 1.6 o posterior","left":"restantes","over":"Se acabó el tiempo"}' ;;
    *)  words='{"start":"Start","pause":"Pause","resume":"Resume","done":"Step done","open":"Open Amorce","next":"And next?","empty":"Nothing in place","closed":"The day is closed",
        "walk":"Walk, then come back","add":"Note a task","paused":"paused","missing":"Open Amorce 1.6 or later","left":"left","over":"Time is up"}' ;;
esac

# -g: Amorce works without coming to the front.
ask() { open -g -b app.amorce "amorce://$1" && sleep 0.6; }
case $1 in
    start | toggle | done | start/*) ask "$1" ;;
    open) open -b app.amorce "amorce://open" ;;
    add) ask "note?text=$(printf '%s' "$2" | jq -sRr @uri)" ;;
esac

[ -r "$FILE" ] || FILE=/dev/null
# Amorce 1.7 and older have a reader too, but it knows nothing about "glance" and waits for its input.
look() {
    if [ -z "$AMORCE_GLANCE" ] && [ -x "$READER" ] && "$READER" glance </dev/null 2>/dev/null | grep .; then return; fi
    cat "$FILE"
}

# Amorce counts its dates from 2001, Unix from 1970.
jq -s --argjson w "$words" '
def clock: (. | ceil) as $s | "\($s / 60 | floor):\("0\($s % 60)"[-2:])";
(.[0] // {}) as $a | now as $now
| (if $a.ends then $a.ends + 978307200 else null end) as $ends
| ($ends != null and $ends > $now) as $runs
| ($ends != null and ($runs | not)) as $over
| ($a.left != null) as $paused
| ($a.closedAt != null and (($a.closedAt + 978307200 | localtime | strftime("%F")) == ($now | localtime | strftime("%F")))) as $closed
| ($a.places // []) as $places
| (($a.step // "") != "") as $ready
| ($a.length // 0) as $length
| { title: "Amorce", icon: "line.3.horizontal.decrease", color: "yellow", refresh: 10,
    input: { action: "add", placeholder: $w.add } }
+ if (.[0] == null) or ($a.places == null) then { text: $w.missing, compact: "–", buttons: [{ title: $w.open, action: "open" }], input: null }
  elif $closed and ($runs or $paused | not) then { icon: "moon.fill", text: $w.closed, compact: "☾" }
  elif $a.title == null then { text: $w.empty, compact: "–", buttons: [{ title: $w.open, action: "open" }] }
  else
    { text: (if $a.isBreak == true and ($runs or $paused) then $w.walk elif $ready then $a.step else $w.next end),
      rows: ([$places[1:][] | { label: (if .step != "" then .step else .title end), icon: "circle.dotted" }
              + (if .step != "" then { value: $w.start, action: "start/\(.id)" } else {} end)]) }
    + if $runs then { value: ($ends - $now | clock), until: ($ends | ceil), caption: $a.title }
        + (if $length > 0 then { progress: ([[1 - ($ends - $now) / $length, 0] | max, 1] | min) } else {} end)
      elif $paused then { value: ($a.left | clock), caption: "\($a.title) · \($w.paused)" }
        + (if $length > 0 then { progress: ([[1 - $a.left / $length, 0] | max, 1] | min) } else {} end)
      elif $over then { caption: "\($a.title) · \($w.over)", compact: "✓" }
      else { caption: $a.title, compact: "▸" } end
    + { buttons: ([
          (if $runs then { title: $w.pause, action: "toggle" } elif $paused then { title: $w.resume, action: "toggle" }
           elif $over then { title: $w.open, action: "open" } elif $ready then { title: $w.start, action: "start" } else { title: $w.open, action: "open" } end),
          (if $ready and $a.isBreak != true then { title: $w.done, action: "done" } else empty end)]) }
  end
| with_entries(select(.value != null))' <(look)
