#!/bin/bash
# The players of a FiveM or RedM server.
# With a code or a cfx.re/join link, from the public server list at https://frontend.cfx-services.net.
# With an address such as 127.0.0.1:30120, from that server itself, and from nothing else.
SERVER=${NESOS_OPTION_SERVER:-}
SHOW=${NESOS_OPTION_SHOW:-players}

export LC_ALL=C
case $NESOS_LANGUAGE in
    fr) setup="Ajoute le lien cfx.re/join ou l'adresse de ton serveur dans les options du widget" busy="Cfx.re ne répond pas pour le moment"
        words='{"online":"joueurs","of":"sur","down":"Hors ligne","why":"Éteint, ou le code est faux","local":"Le serveur ne répond pas","slots":"Places","ping":"Ping moyen","mode":"Mode","scripts":"Ressources","join":"Rejoindre"}' ;;
    es) setup="Añade el enlace cfx.re/join o la dirección de tu servidor en las opciones del widget" busy="Cfx.re no responde por ahora"
        words='{"online":"jugadores","of":"de","down":"Desconectado","why":"Apagado, o el código es incorrecto","local":"El servidor no responde","slots":"Plazas","ping":"Ping medio","mode":"Modo","scripts":"Recursos","join":"Unirse"}' ;;
    *)  setup="Add the cfx.re/join link or the address of your server in the options of the widget" busy="Cfx.re does not answer for now"
        words='{"online":"players","of":"of","down":"Offline","why":"Stopped, or the code is wrong","local":"The server does not answer","slots":"Slots","ping":"Average ping","mode":"Mode","scripts":"Resources","join":"Join"}' ;;
esac

fail() { echo "$1" >&2; exit 1; }
offline() {
    jq -n --argjson w "$words" --arg why "$1" '{ title: "FiveM", icon: "gamecontroller.fill", color: "red", value: $w.down, caption: $w[$why], refresh: 60 }'
    exit 0
}

SERVER=${SERVER// /}
SERVER=${SERVER#http://}
SERVER=${SERVER#https://}
SERVER=${SERVER%/}
if [[ $SERVER =~ ^[A-Za-z0-9.-]+:[0-9]{1,5}$ ]]; then
    code=""
    info=$(curl -sf --max-time 4 "http://$SERVER/dynamic.json") || offline local
    players=$(curl -sf --max-time 4 "http://$SERVER/players.json") || players="[]"
    data=$(jq -n --argjson info "$info" --argjson players "$players" '$info + { players: $players }' 2>/dev/null) || offline local
elif [[ $SERVER =~ ^(cfx\.re/join/)?([a-z0-9]{4,10})$ ]]; then
    code=${BASH_REMATCH[2]}
    data=$(curl -sL --max-time 8 -w '\n%{http_code}' "https://frontend.cfx-services.net/api/servers/single/$code") || fail "$busy"
    case ${data##*$'\n'} in
        200) data=$(jq '.Data' <<< "${data%$'\n'*}") ;;
        404) offline why ;;
        *) fail "$busy" ;;
    esac
    # The list keeps a server for a while after it stopped.
    seen=$(jq -r '.lastSeen // "" | sub("\\..*"; "Z") | fromdateiso8601? // empty' <<< "$data")
    [[ -n $seen && $(($(date +%s) - seen)) -gt 900 ]] && offline why
else
    fail "$setup"
fi

jq --argjson w "$words" --arg show "$SHOW" --arg code "$code" '
# Names carry colours, as in "^1Red^7".
def plain: tostring | gsub("\\^[0-9]"; "") | gsub("^\\s+|\\s+$"; "");
(.players // []) as $players
| (.clients // ($players | length)) as $count
| ((.svMaxclients // .sv_maxclients // 0) | tonumber? // 0) as $max
| ([$players[].ping | numbers | select(. > 0)] | if length > 0 then add / length | round else null end) as $ping
| {
    title: ([.vars.sv_projectName, .hostname, "FiveM"] | map(strings | plain | select(length > 0))[0][:40]),
    icon: "gamecontroller.fill", color: "orange", value: $count,
    caption: (if $max > 0 then "\($w.online) \($w.of) \($max)" else $w.online end),
    rows: ([
        (if $max > 0 then ($count / $max) as $full
            | { label: $w.slots, icon: "person.3.fill", value: "\($full * 100 | floor) %", progress: ([$full, 1] | min), color: (if $full >= 0.95 then "red" else "orange" end) }
        else empty end),
        (if $ping then { label: $w.ping, icon: "wifi", value: "\($ping) ms", color: (if $ping > 120 then "red" elif $ping > 70 then "orange" else "green" end) } else empty end),
        (if (.gametype // "") != "" then { label: $w.mode, icon: "flag.fill", value: (.gametype | plain | .[:30]) } else empty end),
        (if .resources then { label: $w.scripts, icon: "puzzlepiece.fill", value: (.resources | length) } else empty end),
        (if $show == "players" then
            # The public list can hide the names: everyone is then "Player".
            $players | map(select(.name != "Player")) | sort_by(.name | tostring | ascii_downcase)[]
            | { label: (.name | plain | if . == "" then "?" else .[:40] end), icon: "person.fill" } + (if (.ping // 0) > 0 then { value: "\(.ping) ms" } else {} end)
        else empty end)
    ] | .[:20]),
    buttons: (if $code == "" then [] else [{ title: $w.join, url: "https://cfx.re/join/\($code)" }] end),
    refresh: 60
}' <<< "$data"
