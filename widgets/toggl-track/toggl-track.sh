#!/bin/bash
# Your time in Toggl Track, from https://api.track.toggl.com. A click starts or stops a timer there.
# It sends Toggl your API token and what you start or stop, and nothing to anyone else.
# Toggl allows 30 requests an hour: the last 7 days are kept in ~/Library/Caches, and asked for every 4 minutes at most.
TOKEN=${NESOS_OPTION_TOKEN:-}
GOAL=${NESOS_OPTION_GOAL:-0}
CACHE="$HOME/Library/Caches/nesos-toggl-track.json"
API="https://api.track.toggl.com/api/v9"

export LC_ALL=en_US.UTF-8
case $NESOS_LANGUAGE in
    fr) setup="Ajoute ton jeton Toggl Track dans les options du widget" refused="Toggl refuse ce jeton, ou cette action"
        shape="Ce jeton n'a pas la bonne forme : recopie-le depuis ton profil Toggl Track"
        other="C'est une clé de Toggl 2.0 : il faut celle de Toggl Track, en bas de track.toggl.com/profile"
        limit="Trop de demandes à Toggl cette heure-ci : réessaie un peu plus tard" busy="Toggl ne répond pas pour le moment"
        words='{"today":"aujourd’hui","week":"sem.","none":"Sans description","stop":"Arrêter","ask":"Sur quoi travailles-tu ?"}' ;;
    es) setup="Añade tu token de Toggl Track en las opciones del widget" refused="Toggl rechaza este token, o esta acción"
        shape="Este token no tiene la forma correcta: cópialo de nuevo desde tu perfil de Toggl Track"
        other="Es una clave de Toggl 2.0: hace falta la de Toggl Track, al final de track.toggl.com/profile"
        limit="Demasiadas peticiones a Toggl esta hora: inténtalo más tarde" busy="Toggl no responde por ahora"
        words='{"today":"hoy","week":"semana","none":"Sin descripción","stop":"Parar","ask":"¿En qué trabajas?"}' ;;
    *)  setup="Add your Toggl Track token in the options of the widget" refused="Toggl refused this token, or this action"
        shape="This token does not look right: copy it again from your Toggl Track profile"
        other="This is a Toggl 2.0 key: the one of Toggl Track is needed, at the bottom of track.toggl.com/profile"
        limit="Too many requests to Toggl this hour: try again a little later" busy="Toggl does not answer for now"
        words='{"today":"today","week":"week","none":"No description","stop":"Stop","ask":"What are you working on?"}' ;;
esac

fail() { echo "$1" >&2; exit 1; }

TOKEN=${TOKEN//[[:space:]]/}
[[ -n $TOKEN ]] || fail "$setup"
[[ $TOKEN != toggl_sk_* ]] || fail "$other"
[[ $TOKEN =~ ^[A-Za-z0-9_-]+$ ]] || fail "$shape"
GOAL=${GOAL/,/.}
[[ $GOAL =~ ^[0-9]{1,2}([.][0-9]{1,2})?$ ]] || GOAL=0

umask 077
now=$(date +%s)
# The last 7 midnights and the next one, oldest first. The week starts on Monday.
days=$(for i in 6 5 4 3 2 1 0; do date -v-${i}d -v0H -v0M -v0S +%s; done; date -v+1d -v0H -v0M -v0S +%s)
monday=$((7 - $(date +%u)))
owner=$(printf '%s' "$TOKEN" | shasum -a 256 | cut -c1-16)

# Leaves the answer in $answer and its HTTP code in $code. curl reads the token out of sight of other programs.
ask() {
    answer=$(curl -s --max-time 3 -K <(printf 'user = "%s:api_token"' "$TOKEN") -H "Content-Type: application/json" -w '\n%{http_code}' "$@")
    code=${answer##*$'\n'}
    answer=${answer%$'\n'*}
}

explain() {
    case $code in
        401 | 403) fail "$refused" ;;
        402 | 429) fail "$limit" ;;
        *) fail "$busy" ;;
    esac
}

save() { printf '%s\n' "$cache" > "$CACHE.$$" && mv -f "$CACHE.$$" "$CACHE"; }

# Changes the copy kept here, without asking Toggl for everything again.
change() {
    cache=$(jq -c --argjson now "$now" --argjson answer "${answer:-null}" "$1" <<< "$cache") && save
}

sync() {
    ask "$API/me/time_entries?meta=true&start_date=$(date -u -r "${days%%$'\n'*}" +%Y-%m-%dT%H:%M:%SZ)&end_date=$(date -u -r "${days##*$'\n'}" +%Y-%m-%dT%H:%M:%SZ)"
    if [[ $code == 200 ]]; then
        # Times become seconds. What is not shown or needed to start again is not kept.
        cache=$(jq -c --argjson now "$now" --arg owner "$owner" '
            def seconds: (.[:19] + "Z" | fromdate) - ((capture("(?<sign>[+-])(?<h>[0-9]{2}):?(?<m>[0-9]{2})$")
                | ((.h | tonumber) * 3600 + (.m | tonumber) * 60) * (if .sign == "-" then -1 else 1 end)) // 0);
            { owner: $owner, at: $now, next: ($now + 240), entries: [.[]? | select(.server_deleted_at == null)
                | { id, workspace_id, project_id, project_name, task_id, billable, tags, description, start: (.start | seconds), duration }] }' <<< "$answer") || fail "$busy"
        save
    elif [[ -n $cache && $code != 401 && $code != 403 ]] && ((now - $(jq .at <<< "$cache") < 3600)); then
        # The copy is still good for a while: the running time does not need Toggl.
        answer=null
        change '.next = $now + 240'
    else
        explain
    fi
}

cache=$(jq -c --arg owner "$owner" 'select(.owner == $owner and (.entries | type) == "array")' "$CACHE" 2>/dev/null)
[[ -n $cache ]] && ((now < $(jq .next <<< "$cache"))) || sync

case $1 in
    stop)
        path=$(jq -r 'first(.entries[] | select(.duration < 0)) | "\(.workspace_id)/time_entries/\(.id)"' <<< "$cache")
        if [[ -n $path ]]; then
            ask -X PATCH "$API/workspaces/$path/stop"
            case $code in
                200) change '(.entries[] | select(.duration < 0)).duration |= $answer.duration' ;;
                404 | 409) sync ;; # Already stopped or deleted elsewhere.
                *) explain ;;
            esac
        fi ;;
    start:* | new)
        workspace=$(jq '.entries | max_by(.start) | .workspace_id // empty' <<< "$cache")
        if [[ $1 == new && -z $workspace ]]; then
            ask "$API/me"
            [[ $code == 200 ]] || explain
            workspace=$(jq '.default_workspace_id // empty' <<< "$answer")
        fi
        entry=$(jq -c --arg action "$1" --arg text "${2:-}" --argjson workspace "${workspace:-null}" --argjson now "$now" '
            (if $action == "new" then { workspace_id: $workspace, description: $text } | select($text | test("\\S"))
             else first(.entries[] | select("start:\(.id)" == $action)) | { workspace_id, project_id, task_id, billable, tags, description } end)
            | select(.workspace_id) | with_entries(select(.value != null and .value != false and .value != []))
            | . + { created_with: "Nesos", start: ($now | todate), duration: -1 }' <<< "$cache")
        if [[ -n $entry ]]; then
            ask --data-binary @- "$API/workspaces/$(jq .workspace_id <<< "$entry")/time_entries?meta=true" <<< "$entry"
            [[ $code == 200 ]] || explain
            # Toggl stops the timer that was running. The next run reads it all again.
            change '.next = $now + 30 | (.entries[] | select(.duration < 0)) |= (.duration = $now - .start)
                | .entries += [$answer | { id, workspace_id, project_id, project_name, task_id, billable, tags, description, start: $now, duration: -1 }]'
        fi ;;
esac

jq --argjson w "$words" --argjson now "$now" --argjson goal "$GOAL" --argjson monday "$monday" --argjson days "[${days//$'\n'/,}]" '
def clock: (. / 60 | floor) | if . < 60 then "\(.) min" else "\(. / 60 | floor) h \(. % 60 | if . < 10 then "0\(.)" else . end)" end;
def finish: if .duration < 0 then $now else .start + .duration end;
# An entry that goes past midnight counts on both days.
def within($from; $to): map([([finish, $to] | min) - ([.start, $from] | max), 0] | max) | add // 0;
def name: if (.description // "") != "" then .description else .project_name // $w.none end;
def task: [.description // "", .project_id, .task_id, .workspace_id];
.entries as $all
| first($all[] | select(.duration < 0)) // null | . as $running
| [range(7) as $i | $all | within($days[$i]; $days[$i + 1])] as $spent
| {
    title: "Toggl Track", icon: "stopwatch.fill", color: "pink",
    value: ($spent[6] | clock), caption: "\($w.today) · \($w.week) \($spent[$monday:] | add | clock)",
    compact: ((if $running then $now - $running.start else $spent[6] end) | [., 0] | max | "\(. / 3600 | floor):\(. / 60 % 60 | if . < 10 then "0\(.)" else . end)"),
    chart: ($spent | map(. / 36 | round / 100)),
    rows: ([
        ($running // empty | { label: (name | .[:80]), icon: "stop.circle.fill", color: "red", value: ([$now - .start, 0] | max | clock), action: "stop" }),
        # What was done lately, once each, to start it again.
        ([$all | sort_by(-.start)[] | select(.duration >= 0 and ($running == null or task != ($running | task)))]
            | reduce .[] as $e ([]; if any(.[]; task == ($e | task)) then . else . + [$e] end) | .[:6][]
            | task as $task | ([$all[] | select(task == $task)] | within($days[6]; $days[7])) as $time
            | { label: (name | .[:80]), icon: "play.circle.fill", color: "pink", action: "start:\(.id)",
                value: ([(if (.description // "") != "" then .project_name // empty | .[:24] else empty end), (if $time > 0 then $time | clock else empty end)] | join(" · ")) }
            | if .value == "" then del(.value) else . end)
    ]),
    input: { action: "new", placeholder: $w.ask },
    buttons: [(if $running then { title: $w.stop, action: "stop" } else empty end), { title: "Toggl Track", url: "https://track.toggl.com/timer" }],
    refresh: 60
} + (if $goal > 0 then { progress: ([$spent[6] / $goal / 3600, 1] | min) } else {} end)' <<< "$cache"
