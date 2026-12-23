#!/bin/bash
# Whether your sites answer, and how fast. It opens each address below, and calls nothing else.
SITES=${NESOS_OPTION_SITES-"wikipedia.org
github.com"}
EVERY=${NESOS_OPTION_EVERY:-5}

export LC_ALL=C
case $NESOS_LANGUAGE in
    fr) missing="Ajoute un site dans les options du widget"
        words='{"title":"Mes sites","fine":"Tout répond","trouble":"avec un souci","down":"Hors ligne","silent":"ne répond plus","offline":"Aucune réponse : ce Mac a-t-il Internet ?"}' ;;
    es) missing="Añade un sitio en las opciones del widget"
        words='{"title":"Mis sitios","fine":"Todo responde","trouble":"con problemas","down":"Caído","silent":"no responde","offline":"Sin respuesta: ¿este Mac tiene Internet?"}' ;;
    *)  missing="Add a site in the options of the widget"
        words='{"title":"My sites","fine":"All answer","trouble":"in trouble","down":"Down","silent":"does not answer","offline":"No answer: is this Mac online?"}' ;;
esac
[[ $EVERY =~ ^(1|5|15)$ ]] || EVERY=5

# Prints a line of JSON: the place in the list, the address, the HTTP code (0 without an answer) and the time in ms.
check() {
    local url=$2 answer try
    [[ $url =~ ^https?:// ]] || url="https://$url"
    # Twice before saying that a site is down: one lost request is not a failure.
    for try in 1 2; do
        answer=$(curl -gsL --proto '=http,https' --max-redirs 5 --max-time 4 -o /dev/null -w '%{http_code} %{time_starttransfer}' --url "$url")
        [[ $answer =~ ^[1-4] ]] && break
    done
    jq -nc --argjson place "$1" --arg url "$url" --arg answer "$answer" '($answer | split(" ") | map(tonumber? // 0)) as [$code, $time]
        | { place: $place, url: $url, code: ($code // 0), time: (($time // 0) * 1000 | round) }'
}

sites=$(jq -Rrn '[inputs | gsub("^\\s+|\\s+$"; "") | select(. != "")] | .[:12][]' <<< "$SITES")
[ -n "$sites" ] || { echo "$missing" >&2; exit 1; }

# All at once: one slow site must not hold the others.
results=$(n=0; while IFS= read -r site; do n=$((n + 1)); check $n "$site" & done <<< "$sites"; wait)

# Without a network, silence says nothing about the sites: no alert.
/sbin/route -n get default >/dev/null 2>&1 && online=true || online=false

jq -s --argjson w "$words" --argjson every "$EVERY" --argjson online "$online" '
def rank: if .code == 0 or .code >= 500 then 0 elif .code >= 400 then 1 else 2 end;
def name: sub("^https?://"; "") | sub("^[^/@]*@"; "") | sub("[?#].*$"; "") | sub("/$"; "") | .[:60];
sort_by(rank, .place) as $all
| ($all | map(select(rank < 2)) | length) as $bad
| {
    title: $w.title, icon: "globe", color: (if $bad == 0 then "green" elif any($all[]; rank == 0) then "red" else "orange" end),
    value: "\(($all | length) - $bad)/\($all | length)",
    caption: (if $bad == 0 then $w.fine elif all($all[]; .code == 0) and ($all | length) > 1 then $w.offline else "\($bad) \($w.trouble)" end),
    rows: ($all | map({
        label: (.url | name), color: (["red", "orange", "green"][rank]),
        value: (if .code == 0 then $w.down elif .code >= 400 then "\(.code)" else "\(.time) ms" end)
    } + (if .url | test("^https?://[^/@]*@") then {} else { url } end))),
    alerts: (if ($online | not) or (all($all[]; .code == 0) and ($all | length) > 1) then [] else
        [$all[] | select(rank == 0) | { id: .url, title: "\(.url | name) \($w.silent)", text: (if .code > 0 then "\(.code)" else null end), icon: "exclamationmark.triangle.fill", color: "red" }]
    end),
    refresh: ($every * 60)
}' <<< "$results"
