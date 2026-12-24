#!/bin/bash
# Players right now on the games you follow, or their discount when they are on sale, from Steam. Not made by Valve.
# It sends Steam the names below, and your country for the prices, and nothing else.
# The number and the cover of each game, once found, are kept in ~/Library/Caches.
GAMES=${NESOS_OPTION_GAMES-"Counter-Strike 2
ELDEN RING
Baldur's Gate 3
Stardew Valley"}
COUNTRY=${NESOS_OPTION_COUNTRY:-auto}
FOUND="$HOME/Library/Caches/nesos-steam.json"

export LC_ALL=C
case $NESOS_LANGUAGE in
    fr) language=french space=" " words='{"on":"joueurs sur","unknown":"Introuvable","point":","}' missing="Aucun jeu trouvé : prends son nom sur Steam" ;;
    es) language=spanish space="." words='{"on":"jugadores en","unknown":"No encontrado","point":","}' missing="Ningún juego encontrado: usa su nombre en Steam" ;;
    *)  language=english space="," words='{"on":"players on","unknown":"Not found","point":"."}' missing="No game found: use its name on Steam" ;;
esac
# "fr_FR" gives FR: the region of this Mac.
[ "$COUNTRY" = auto ] && COUNTRY=$(defaults read -g AppleLocale 2>/dev/null | sed -nE 's/^[A-Za-z-]+_([A-Z]{2}).*/\1/p')
[[ $COUNTRY =~ ^[A-Z]{2}$ ]] || COUNTRY=US

ask() { curl -fsS --compressed --max-time 4 --get "$@"; }

# A name, or the address of its page, gives { asked, id, name }. Without an id, Steam does not know it.
find_game() {
    local known
    known=$(jq -c --arg asked "$1" '.[$asked] // empty | select(has("image"))' "$FOUND" 2>/dev/null)
    if [ -z "$known" ]; then
        if [[ $1 =~ ^https://store\.steampowered\.com/app/([0-9]+) ]]; then
            known=$(ask "https://store.steampowered.com/api/appdetails" -d "appids=${BASH_REMATCH[1]}" -d "filters=basic" |
                jq -c --arg asked "$1" '.[] | { asked: $asked, id: .data.steam_appid, name: .data.name, image: .data.capsule_image }')
        else
            # The exact name first: the search also gives add-ons and other games.
            known=$(ask "https://store.steampowered.com/api/storesearch/" --data-urlencode "term=$1" -d "cc=$COUNTRY" -d "l=$language" |
                jq -c --arg asked "$1" '[.items[] | select(.type == "app")] as $all
                    | ([$all[] | select((.name | ascii_downcase) == ($asked | ascii_downcase))] + $all)[0] | { asked: $asked, id, name, image: .tiny_image }')
        fi
    fi
    # Steam did not answer: nothing is known yet, and nothing is kept.
    [ -n "$known" ] && echo "$known"
}

names=$(jq -Rrn '[inputs | gsub("^\\s+|\\s+$"; "") | select(. != "") | .[:80]] | reduce .[] as $n ([]; if index($n) then . else . + [$n] end) | .[:8][]' <<< "$GAMES")
[ -n "$names" ] || { echo "$missing" >&2; exit 1; }

games=$(while IFS= read -r name; do find_game "$name" & done <<< "$names"; wait)
[ -n "$games" ] || exit 1
jq -s 'map(select(.id) | { key: .asked, value: . }) | from_entries' <<< "$games" > "$FOUND.new" && mv "$FOUND.new" "$FOUND"
ids=$(jq -r '.id // empty' <<< "$games" | sort -un)
[ -n "$ids" ] || { echo "$missing" >&2; exit 1; }

# The players of each game, and all the prices together. At once: the page waits for the slowest only.
answers=$(
    ask "https://store.steampowered.com/api/appdetails" -d "appids=$(paste -sd , - <<< "$ids")" -d "cc=$COUNTRY" -d "filters=price_overview" |
        jq -c 'to_entries[] | { id: (.key | tonumber), price: (.value.data | if type == "object" then .price_overview else null end) }' &
    while read -r id; do
        ask "https://api.steampowered.com/ISteamUserStats/GetNumberOfCurrentPlayers/v1/" -d "appid=$id" 2>/dev/null |
            jq -c --argjson id "$id" '{ id: $id, players: .response.player_count }' &
    done <<< "$ids"
    wait
)
[ -n "$answers" ] || exit 1

jq -n --argjson w "$words" --arg space "$space" --arg names "$names" --slurpfile games <(echo "$games") --slurpfile answers <(echo "$answers") '
def full: tostring | [while(. != ""; .[:-3]) | .[-3:]] | reverse | join($space);
def tenth: . * 10 | floor / 10 | tostring | sub("\\."; $w.point);
def short: if . >= 1000000 then "\(. / 1000000 | tenth)M" elif . >= 10000 then "\(. / 1000 | floor)k" elif . >= 1000 then "\(. / 1000 | tenth)k" else tostring end;
(reduce $answers[] as $a ({}; .[$a.id | tostring] += ($a | del(.id)))) as $facts
| [$names | split("\n")[] as $name | $games[] | select(.asked == $name)
    | . + (if .id then $facts[.id | tostring] // {} else {} end) | .off = (.price.discount_percent // 0)] as $all
| first($all[] | select(.id)) as $main
| {
    title: "Steam", icon: "gamecontroller.fill", color: "blue",
    value: (if $main.players then $main.players | full else "–" end), compact: (if $main.players then $main.players | short else "–" end),
    caption: ("\($w.on) \($main.name)" + (if $main.off > 0 then ", \($main.price.final_formatted) (-\($main.off)%)" else "" end)),
    rows: ($all | map(if .id == null then { label: .asked, value: $w.unknown, color: "orange" } else {
        label: .name, url: "https://store.steampowered.com/app/\(.id)/", image,
        # One of the two: both would be cut in a small place.
        value: (if .off > 0 then "-\(.off)%" elif .players then .players | short else "–" end),
        color: (if .off > 0 then "green" else "blue" end)
    } | if .image then . else del(.image) end end)),
    alerts: [$all[] | select(.off > 0) | { id: "\(.id) \(.off)", title: "\(.name) -\(.off)%", text: .price.final_formatted, icon: "tag.fill", color: "green" }],
    refresh: 600
}'
