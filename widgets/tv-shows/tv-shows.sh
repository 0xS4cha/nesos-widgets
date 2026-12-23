#!/bin/bash
# The next episode of the shows you follow, from https://www.tvmaze.com.
# It receives the names below, and nothing else.
SHOWS=${NESOS_OPTION_SHOWS-"The Simpsons
Severance
Silo"}

export LC_ALL=en_US.UTF-8
case $NESOS_LANGUAGE in
    fr) setup="Ajoute une série dans les options du widget" busy="TVmaze ne répond pas pour le moment"
        words='{"title":"Séries","today":"Aujourd’hui","tomorrow":"Demain","days":"jours avant","short":"j","none":"Aucune date annoncée","unknown":"Introuvable","ended":"Terminée","wait":"Pas de date"}' ;;
    es) setup="Añade una serie en las opciones del widget" busy="TVmaze no responde por ahora"
        words='{"title":"Series","today":"Hoy","tomorrow":"Mañana","days":"días para","short":"d","none":"Ninguna fecha anunciada","unknown":"No encontrada","ended":"Terminada","wait":"Sin fecha"}' ;;
    *)  setup="Add a show in the options of the widget" busy="TVmaze does not answer for now"
        words='{"title":"TV shows","today":"Today","tomorrow":"Tomorrow","days":"days until","short":"d","none":"No date announced","unknown":"Not found","ended":"Ended","wait":"No date"}' ;;
esac

fail() { echo "$1" >&2; exit 1; }

folder=$(mktemp -d) || exit 1
trap 'rm -rf "$folder"' EXIT

# A name, or the address of the show's page when several share a name.
ask() {
    local code
    if [[ $2 =~ ^(https?://)?(www\.)?tvmaze\.com/shows/([0-9]+) ]]; then
        code=$(curl -s --max-time 8 -o "$folder/$1.json" -w '%{http_code}' "https://api.tvmaze.com/shows/${BASH_REMATCH[3]}?embed=nextepisode")
    else
        code=$(curl -s --max-time 8 -o "$folder/$1.json" -w '%{http_code}' --get "https://api.tvmaze.com/singlesearch/shows" \
            --data-urlencode "q=$2" --data "embed=nextepisode")
    fi
    case $code in
        200) ;;
        404) jq -n --arg name "$2" '{ $name, unknown: true }' > "$folder/$1.json" ;;
        *) touch "$folder/failed" ;;
    esac
}

# TVmaze takes 20 requests every 10 seconds.
count=0
while read -r show; do
    [[ -n $show && $count -lt 15 ]] || continue
    count=$((count + 1))
    ask "$count" "$show" &
done <<< "$SHOWS"
wait
[[ $count -gt 0 ]] || fail "$setup"
[[ ! -e $folder/failed ]] || fail "$busy"

jq -s --argjson w "$words" '
def day: localtime | mktime / 86400 | floor;
def two: tostring | if length < 2 then "0\(.)" else . end;
def when: if . == 0 then $w.today elif . == 1 then $w.tomorrow else "\(.) \($w.short)" end;
(now | day) as $today
| map(._embedded.nextepisode as $next | {
    name, url, unknown, status,
    code: (if $next then (if $next.number then "S\($next.season | two)E\($next.number | two)" else "S\($next.season | two)" end) else null end),
    left: (if ($next.airstamp // "") != "" then [($next.airstamp | sub("[+]00:00$"; "Z") | fromdate | day) - $today, 0] | max else null end)
})
| sort_by(.left == null, .left, .name)
| (map(select(.left != null))[0]) as $first
| {
    title: $w.title, icon: "tv.fill", color: "purple",
    value: (if $first == null then "–" elif $first.left < 2 then ($first.left | when) else $first.left end),
    caption: (if $first == null then $w.none elif $first.left < 2 then $first.name else "\($w.days) \($first.name)" end),
    compact: (if $first == null then "–" else ($first.left | when) end),
    rows: map({ label: .name }
        + (if .unknown then { icon: "questionmark.circle", color: "orange", value: $w.unknown }
            elif .left != null then { icon: "play.circle.fill", value: "\(.code) · \(.left | when)", color: (if .left < 2 then "green" else "purple" end) }
            else { icon: "moon.zzz.fill", color: "white", value: (if .status == "Ended" then $w.ended else $w.wait end) } end)
        + (if .url then { url } else {} end)),
    buttons: [{ title: "TVmaze", url: "https://www.tvmaze.com" }],
    refresh: 3600
}' "$folder"/*.json
