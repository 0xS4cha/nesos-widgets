#!/bin/bash
# Players on Minecraft servers, from the public API of https://mc-stats.fr.
# It receives the numbers it gave to the servers below, and nothing else.
# To know these numbers, the script downloads the list of servers once and keeps it in ~/Library/Caches.
SERVERS=${NESOS_OPTION_SERVERS-"Hypixel
DonutSMP
The Hive
HugoSMP"}
API="https://api.mc-stats.fr"
LIST="$HOME/Library/Caches/nesos-minecraft.json"

export LC_ALL=C
case $NESOS_LANGUAGE in
    fr) space=" " words='{"on":"Joueurs sur","day":"24 h","offline":"Hors ligne","unknown":"Introuvable"}'
        missing="Aucun serveur trouvé : prends son nom ou son adresse sur mc-stats.fr" ;;
    es) space="." words='{"on":"Jugadores en","day":"24 h","offline":"Desconectado","unknown":"No encontrado"}'
        missing="Ningún servidor encontrado: usa su nombre o su dirección en mc-stats.fr" ;;
    *)  space="," words='{"on":"Players on","day":"24 h","offline":"Offline","unknown":"Not found"}'
        missing="No server found: use its name or its address on mc-stats.fr" ;;
esac

# The servers of the options, in their order. Those without an id are not on mc-stats.fr.
find_servers() {
    jq -Rn --slurpfile list "$LIST" '
        def plain: ascii_downcase | gsub("^\\s+|\\s+$"; "");
        [inputs | select(plain != "")][:20] | map(plain as $text | {
            asked: .[:60],
            id: (first($list[0][] | select($text == (.name | plain), $text == (.ip | plain)))
                // first($list[0][] | select($text == (.name | plain | sub(" *\\([a-z]+\\)$"; "")))) // {}).id
        })' <<< "$SERVERS" 2>/dev/null
}

servers=$(find_servers)
# A new server can be missing from the list: it is read again, once a day at most.
if [ -z "$servers" ] || { jq -e 'any(.[]; .id == null)' <<< "$servers" >/dev/null && [ -z "$(find "$LIST" -mtime -1 2>/dev/null)" ]; }; then
    list=$(curl -fsS --compressed --max-time 5 "$API/servers" | jq -c '[.data[] | { id, name, ip }]')
    if [ -n "$list" ]; then printf '%s\n' "$list" > "$LIST"; elif [ -z "$servers" ]; then exit 1; fi
    servers=$(find_servers)
fi
ids=$(jq -r '[.[].id | values | tostring] | unique | join(",")' <<< "$servers")
[ -n "$ids" ] || { echo "$missing" >&2; exit 1; }

data=$(curl -fsS --compressed --max-time 4 "$API/servers?include_stats=true&ids=$ids") || exit 1

# The last 24 hours of the first server: how many points, the first date, the date of each point, then its players.
first=$(jq -r '[.[].id | values][0]' <<< "$servers")
chart=$(jq -r --argjson id "$first" '.data[] | select(.id == $id) | .stats_data // ""' <<< "$data" | base64 -d 2>/dev/null | od -An -v -t d4 |
    jq -sc '.[0] as $count | .[3 + ($count // 0):] | map([., 0] | max) | [range(0; length; 3) as $at | .[$at:$at + 3] | add / length | round]')

jq --argjson servers "$servers" --argjson chart "${chart:-[]}" --argjson w "$words" --arg space "$space" '
def players: tostring | [while(. != ""; .[:-3]) | .[-3:]] | reverse | join($space);
(.data | map({ key: (.id | tostring), value: . }) | from_entries) as $found
| [$servers[] | . + { server: $found[.id // "" | tostring] }] as $all
| def count: if .last_status == "online" and .last_connected != null then .last_connected else null end;
first($all[].server | values) as $main
| {
    title: "Minecraft", icon: "cube.fill", color: (if $main | count == null then "red" else "green" end),
    value: ($main | count | if . == null then $w.offline else players end), caption: "\($w.on) \($main.name), \($w.day)",
    rows: ($all | map(if .server == null then { label: .asked, value: $w.unknown, color: "orange" } else .server | {
        label: .name, value: (count | if . == null then $w.offline else players end),
        color: (if count == null then "red" else "green" end), url: "https://mc-stats.fr/server/\(.id)"
    } end)),
    refresh: 120
} + (if ($chart | length) > 1 then { chart: $chart } else {} end)' <<< "$data"
