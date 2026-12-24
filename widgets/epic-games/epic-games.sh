#!/bin/bash
# The games to get for free on the Epic Games Store, and the next ones. Not made by Epic Games.
# It sends the store your country and your language, as offers depend on them, and nothing else.
COUNTRY=${NESOS_OPTION_COUNTRY:-auto}

export LC_ALL=C
case $NESOS_LANGUAGE in
    fr) locale=fr words='{"title":"Jeux gratuits","get":"pour prendre","next":"avant","none":"Aucun jeu gratuit en ce moment","d":"j","new":"Gratuit sur Epic","mystery":"Jeu mystère"}' ;;
    es) locale=es-ES words='{"title":"Juegos gratis","get":"para conseguir","next":"para","none":"Ningún juego gratis ahora","d":"d","new":"Gratis en Epic","mystery":"Juego misterioso"}' ;;
    *)  locale=en-US words='{"title":"Free games","get":"left to get","next":"until","none":"No free game right now","d":"d","new":"Free on Epic","mystery":"Mystery game"}' ;;
esac
# "fr_FR" gives FR: the region of this Mac.
[ "$COUNTRY" = auto ] && COUNTRY=$(defaults read -g AppleLocale 2>/dev/null | sed -nE 's/^[A-Za-z-]+_([A-Z]{2}).*/\1/p')
[[ $COUNTRY =~ ^[A-Z]{2}$ ]] || COUNTRY=US

data=$(curl -fsS --compressed --max-time 8 --get "https://store-site-backend-static.ak.epicgames.com/freeGamesPromotions" \
    -d "locale=$locale" -d "country=$COUNTRY" -d "allowCountries=$COUNTRY") || exit 1

jq --argjson w "$words" --arg locale "$locale" '
def time: sub("\\.[0-9]+Z$"; "Z") | fromdateiso8601;
def left: (. - now) as $s | if $s >= 172800 then "\($s / 86400 | floor) \($w.d)" elif $s >= 3600 then "\($s / 3600 | floor) h" else "\([$s / 60, 1] | max | floor) min" end;
def offers($kind): [.promotions[$kind][]?.promotionalOffers[]? | select(.discountSetting.discountPercentage == 0) | { start: (.startDate | time), end: (.endDate | time) }];
def page: ([.catalogNs.mappings[]?, .offerMappings[]? | .pageSlug] + [.productSlug // empty]
    | map(select(type == "string" and test("^[A-Za-z0-9/_-]+$")) | sub("/home$"; "")) | first) as $slug
    | if $slug then "p/\($slug)" else "free-games" end;
# Their server makes the cover small.
def image: [.keyImages[]? | select(.type == "OfferImageWide" or .type == "DieselStoreFrontWide") | .url | select(startswith("https://cdn1.epicgames.com/"))][0]
    | if . then "\(split("?")[0])?h=180&w=320&resize=1" else null end;
def name: if .title | test("mystery"; "i") then $w.mystery else .title end;
[.data.Catalog.searchStore.elements[]? | select(.promotions != null)] as $games
| [$games[] | . as $game | offers("promotionalOffers", "upcomingPromotionalOffers")[] | . + ($game | { name: name, url: "https://store.epicgames.com/\($locale)/\(page)", image: image })] | unique as $all
| ($all | map(select(.start <= now and .end > now)) | sort_by(.end)) as $free
| ($all | map(select(.start > now)) | sort_by(.start)) as $next
| ($free[0].end // $next[0].start) as $change
| {
    title: $w.title, icon: "gift.fill", color: "purple",
    caption: (if $free[0] then "\($w.get) \($free[0].name)" elif $next[0] then "\($w.next) \($next[0].name)" else $w.none end),
    rows: ([
        ($free[] | { label: .name, value: (.end | left), until: .end, color: "green", url, image }),
        ($next[] | { label: .name, value: "+\(.start | left)", url, image })
    ] | map(if .image then . else del(.image) end) | .[:20]),
    alerts: ($free | map({ id: "\(.name) \(.start)", title: .name, text: $w.new })),
    refresh: (if $change then [[$change - now + 60, 60] | max, 3600] | min | floor else 3600 end)
} + (if $change then { value: ($change | left), until: $change } else {} end)' <<< "$data"
