#!/bin/bash
# Whether the services you count on work, from their public status pages.
# For Cfx.re, which has no such page for scripts, it checks that the FiveM server list answers.
# It sends them nothing. Each page is only called when its service is in the list below.
SERVICES=${NESOS_OPTION_SERVICES-"GitHub
Discord
Claude
Cfx.re"}

export LC_ALL=C
case $NESOS_LANGUAGE in
    fr) missing="Ajoute des services dans les options du widget"
        words='{"fine":"Tout va bien","trouble":"avec un souci","none":"OK","minor":"Perturbé","major":"En panne","critical":"En panne","maintenance":"Maintenance","silent":"Pas de réponse"}' ;;
    es) missing="Añade servicios en las opciones del widget"
        words='{"fine":"Todo va bien","trouble":"con problemas","none":"OK","minor":"Alterado","major":"Caído","critical":"Caído","maintenance":"Mantenimiento","silent":"Sin respuesta"}' ;;
    *)  missing="Add services in the options of the widget"
        words='{"fine":"All is well","trouble":"in trouble","none":"OK","minor":"Disrupted","major":"Down","critical":"Down","maintenance":"Maintenance","silent":"No answer"}' ;;
esac

# Prints one line of JSON: the name, the link, the state and the incidents of a service.
check() {
    local page answer
    case $1 in
        GitHub) page=https://www.githubstatus.com ;;
        Discord) page=https://discordstatus.com ;;
        Claude) page=https://status.claude.com ;;
        OpenAI) page=https://status.openai.com ;;
        Cloudflare) page=https://www.cloudflarestatus.com ;;
        npm) page=https://status.npmjs.org ;;
        Docker) page=https://www.dockerstatus.com ;;
        Vercel) page=https://www.vercel-status.com ;;
        Netlify) page=https://www.netlifystatus.com ;;
        Supabase) page=https://status.supabase.com ;;
        Figma) page=https://status.figma.com ;;
        Twitch) page=https://status.twitch.com ;;
        Reddit) page=https://www.redditstatus.com ;;
        Cfx.re)
            # No server has this code: "not found" is the answer of a service that works.
            answer=$(curl -sL -o /dev/null --max-time 7 -w '%{http_code}' https://frontend.cfx-services.net/api/servers/single/000000)
            case $answer in 200 | 404) answer=none ;; 5*) answer=major ;; *) answer=silent ;; esac
            jq -nc --arg state "$answer" '{ name: "Cfx.re", url: "https://support.rockstargames.com/servicestatus", state: $state, incidents: [] }'
            return ;;
        *) return ;;
    esac
    answer=$(curl -sfL --max-time 7 "$page/api/v2/summary.json" |
        jq -c --arg name "$1" --arg page "$page" '{ name: $name, url: $page, state: .status.indicator,
            incidents: [.incidents[]? | { name: .name[:80], url: (.shortlink // $page) }][:2] }' 2>/dev/null)
    [[ -n $answer ]] || answer=$(jq -nc --arg name "$1" --arg page "$page" '{ name: $name, url: $page, state: "silent", incidents: [] }')
    echo "$answer"
}

# All at once: one slow page must not hold the others.
results=$(while IFS= read -r name; do check "$name" & done <<< "$SERVICES"; wait)
[[ -n $results ]] || { echo "$missing" >&2; exit 1; }

jq -s --argjson w "$words" --arg order "$SERVICES" '
def rank: { critical: 0, major: 0, minor: 1, silent: 2, maintenance: 3 }[.state] // 4;
def tint: { critical: "red", major: "red", minor: "orange", none: "green", maintenance: "blue" }[.state] // "white";
($order | split("\n")) as $order
| sort_by(rank, (.name as $name | $order | index($name)))
| ([.[] | select(rank < 2)] | length) as $bad
| {
    title: "Services", icon: "antenna.radiowaves.left.and.right",
    color: (if $bad == 0 then "green" elif any(.[]; rank == 0) then "red" else "orange" end),
    value: "\(length - $bad)/\(length)",
    caption: (if $bad > 0 then "\($bad) \($w.trouble)" elif any(.[]; .state == "silent") then $w.silent else $w.fine end),
    rows: ([.[] | { label: .name, icon: "circle.fill", color: tint, value: ($w[.state] // .state), url },
        (.incidents[] | { label: .name, icon: "exclamationmark.bubble.fill", url: .url })] | .[:20]),
    refresh: (if $bad > 0 then 120 else 300 end)
}' <<< "$results"
