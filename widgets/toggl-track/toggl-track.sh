#!/bin/bash
# Your time in Toggl, from https://api.track.toggl.com, or https://focus.toggl.com with a Toggl 2.0 key (toggl_sk_…).
# A click starts or stops a timer there. It sends Toggl your key and what you start or stop, and nothing to anyone else.
# Toggl allows 30 requests an hour: the last 7 days are kept in ~/Library/Caches, and asked for every 4 minutes at most.
TOKEN=${NESOS_OPTION_TOKEN:-}
GOAL=${NESOS_OPTION_GOAL:-0}
CACHE="$HOME/Library/Caches/nesos-toggl-track.json"
TRACK="https://api.track.toggl.com/api/v9"
TWO="https://focus.toggl.com/api" # Toggl 2.0: only the current workspace is read there, and its last 100 entries.

export LC_ALL=en_US.UTF-8
case $NESOS_LANGUAGE in
    fr) setup="Ajoute ton jeton Toggl dans les options du widget" refused="Toggl refuse ce jeton, ou cette action"
        shape="Ce jeton n'a pas la bonne forme : recopie-le depuis ton profil Toggl"
        limit="Trop de demandes à Toggl cette heure-ci : réessaie un peu plus tard" busy="Toggl ne répond pas pour le moment"
        words='{"today":"aujourd’hui","short":"auj.","week":"sem.","none":"Sans description","stop":"Arrêter","ask":"Sur quoi travailles-tu ?"}' ;;
    es) setup="Añade tu token de Toggl en las opciones del widget" refused="Toggl rechaza este token, o esta acción"
        shape="Este token no tiene la forma correcta: cópialo de nuevo desde tu perfil de Toggl"
        limit="Demasiadas peticiones a Toggl esta hora: inténtalo más tarde" busy="Toggl no responde por ahora"
        words='{"today":"hoy","short":"hoy","week":"semana","none":"Sin descripción","stop":"Parar","ask":"¿En qué trabajas?"}' ;;
    *)  setup="Add your Toggl token in the options of the widget" refused="Toggl refused this token, or this action"
        shape="This token does not look right: copy it again from your Toggl profile"
        limit="Too many requests to Toggl this hour: try again a little later" busy="Toggl does not answer for now"
        words='{"today":"today","short":"today","week":"week","none":"No description","stop":"Stop","ask":"What are you working on?"}' ;;
esac

fail() { echo "$1" >&2; exit 1; }

TOKEN=${TOKEN//[[:space:]]/}
[[ -n $TOKEN ]] || fail "$setup"
[[ $TOKEN =~ ^[A-Za-z0-9_-]+$ ]] || fail "$shape"
GOAL=${GOAL/,/.}
[[ $GOAL =~ ^[0-9]{1,2}([.][0-9]{1,2})?$ ]] || GOAL=0

umask 077
now=$(date +%s)
# The last 7 midnights and the next one, oldest first. The week starts on Monday.
days=$(for i in 6 5 4 3 2 1 0; do date -v-${i}d -v0H -v0M -v0S +%s; done; date -v+1d -v0H -v0M -v0S +%s)
monday=$((7 - $(date +%u)))
[[ $TOKEN == toggl_sk_* ]] && two=1 || two=
owner=$(printf '%s' "$TOKEN" | shasum -a 256 | cut -c1-16)

# Leaves the answer in $answer and its HTTP code in $code. curl reads the key out of sight of other programs.
ask() {
    if [[ -n $two ]]; then login="header = \"Authorization: Bearer $TOKEN\""; else login="user = \"$TOKEN:api_token\""; fi
    answer=$(curl -s --max-time 3 -K <(printf '%s' "$login") -H "Content-Type: application/json" -w '\n%{http_code}' "$@")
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

# Where the current workspace of Toggl 2.0 is. Asked for once a day.
locate() {
    place=$(jq -c --argjson now "$now" '.place | select(.at > $now - 86400)' <<< "${cache:-null}" 2>/dev/null)
    [[ -z $place ]] || return 0
    ask "$TWO/users/me/settings"
    [[ $code == 200 ]] || return 1
    local current=$(jq '.current_workspace_id // 0' <<< "$answer")
    ask "$TWO/workspaces"
    [[ $code == 200 ]] || return 1
    place=$(jq -c --argjson now "$now" --argjson current "$current" '(first(.[] | select(.id == $current)) // .[0] // empty)
        | { at: $now, workspace: .id, path: "organizations/\(.organization_id)/workspaces/\(.id)" }' <<< "$answer")
    [[ -n $place ]] || { code=403; return 1; }
}

# Leaves the entries of the last 7 days in $answer.
entries() {
    local from=$(date -u -r "${days%%$'\n'*}" +%Y-%m-%dT%H:%M:%SZ) to=$(date -u -r "${days##*$'\n'}" +%Y-%m-%dT%H:%M:%SZ)
    if [[ -z $two ]]; then
        ask "$TRACK/me/time_entries?meta=true&start_date=$from&end_date=$to"
    elif locate; then
        ask "$TWO/$(jq -r .path <<< "$place")/time-entries?date_from=$from&date_to=$to&include_taskless=true&tracked_only=true&order_by=-start&per_page=100"
    fi
}

sync() {
    entries
    if [[ $code == 200 ]]; then
        # Times become seconds. What is not shown or needed to start again is not kept.
        cache=$(jq -c --argjson now "$now" --arg owner "$owner" --argjson place "${place:-null}" '
            def seconds: (.[:19] + "Z" | fromdate) - ((capture("(?<sign>[+-])(?<h>[0-9]{2}):?(?<m>[0-9]{2})$")
                | ((.h | tonumber) * 3600 + (.m | tonumber) * 60) * (if .sign == "-" then -1 else 1 end)) // 0);
            { owner: $owner, at: $now, next: ($now + 240), place: $place, entries: [(if $place then .data else . end)[]?
                | select(.start and .type != "break" and (.server_deleted_at // .deleted_at) == null)
                | { id, workspace_id, project_id, project_name: (.project_name // .project.name), task_id, task_name: (.task_name // .task.name),
                    billable, tags: (if $place then null else .tags end), tag_ids: (if $place then .tag_ids else null end),
                    description, start: (.start | seconds), duration: (.duration // -1) }] }' <<< "$answer") || fail "$busy"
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
        running=$(jq -c 'first(.entries[] | select(.duration < 0))' <<< "$cache")
        if [[ -n $running ]]; then
            if [[ -n $two ]]; then
                ask -d "{\"end\":\"$(date -u -r "$now" +%Y-%m-%dT%H:%M:%SZ)\"}" "$TWO/$(jq -r .place.path <<< "$cache")/tracking/stop"
            else
                ask -X PATCH "$TRACK/workspaces/$(jq -r '"\(.workspace_id)/time_entries/\(.id)"' <<< "$running")/stop"
            fi
            case $code in
                200) change '(.entries[] | select(.duration < 0)) |= (.duration = ($answer.duration // $now - .start))' ;;
                400 | 404 | 409) sync ;; # Already stopped or deleted elsewhere.
                *) explain ;;
            esac
        fi ;;
    start:* | new)
        workspace=$(jq '.place.workspace // (.entries | max_by(.start) | .workspace_id) // empty' <<< "$cache")
        if [[ $1 == new && -z $workspace ]]; then
            ask "$TRACK/me"
            [[ $code == 200 ]] || explain
            workspace=$(jq '.default_workspace_id // empty' <<< "$answer")
        fi
        entry=$(jq -c --arg action "$1" --arg text "${2:-}" --argjson workspace "${workspace:-null}" '
            if $action == "new" then { workspace_id: $workspace, description: $text } | select($text | test("\\S"))
            else first(.entries[] | select("start:\(.id)" == $action)) end | select(.workspace_id)' <<< "$cache")
        if [[ -n $entry ]]; then
            body=$(jq -c --arg two "$two" --argjson now "$now" '
                { description, task_id, billable, tags, tag_ids, project_id: (if $two != "" and .task_id then null else .project_id end) }
                | with_entries(select(.value != null and .value != false and .value != [] and .value != "")) + { start: ($now | todate) }
                + (if $two != "" then { type: "activity" } else { created_with: "Nesos", duration: -1, workspace_id: $workspace } end)' \
                --argjson workspace "$(jq .workspace_id <<< "$entry")" <<< "$entry")
            if [[ -n $two ]]; then url="$TWO/$(jq -r .place.path <<< "$cache")/tracking/start"
            else url="$TRACK/workspaces/$(jq .workspace_id <<< "$entry")/time_entries"; fi
            ask --data-binary @- "$url" <<< "$body"
            [[ $code == 200 ]] || explain
            # Toggl stops the timer that was running. The next run reads it all again.
            answer=$(jq -c --argjson new "$answer" '. + { id: $new.id }' <<< "$entry")
            change '.next = $now + 30 | (.entries[] | select(.duration < 0)) |= (.duration = $now - .start)
                | .entries += [$answer + { start: $now, duration: -1 }]'
        fi ;;
esac

jq --argjson w "$words" --argjson now "$now" --argjson goal "$GOAL" --argjson monday "$monday" --arg two "$two" --argjson days "[${days//$'\n'/,}]" '
def clock: (. / 60 | floor) | if . < 60 then "\(.) min" else "\(. / 60 | floor) h \(. % 60 | if . < 10 then "0\(.)" else . end)" end;
def finish: if .duration < 0 then $now else .start + .duration end;
# An entry that goes past midnight counts on both days.
def within($from; $to): map([([finish, $to] | min) - ([.start, $from] | max), 0] | max) | add // 0;
def name: if (.description // "") != "" then .description else .task_name // .project_name // $w.none end;
def task: [.description // "", .project_id, .task_id, .workspace_id];
.entries as $all
| first($all[] | select(.duration < 0)) // null | . as $running
| [range(7) as $i | $all | within($days[$i]; $days[$i + 1])] as $spent
| {
    title: "Toggl Track", icon: "stopwatch.fill", color: "pink",
    # The running timer comes first, and Nesos counts it by itself. Before 0.18.0, it shows its value.
    value: ((if $running then [$now - $running.start, 0] | max else $spent[6] end) | clock),
    caption: "\(if $running then "\($w.short) \($spent[6] | clock)" else $w.today end) · \($w.week) \($spent[$monday:] | add | clock)",
    chart: ($spent | map(. / 36 | round / 100)),
    rows: ([
        ($running // empty | { label: (name | .[:80]), icon: "stop.circle.fill", color: "red", value: ([$now - .start, 0] | max | clock), since: .start, action: "stop" }),
        # What was done lately, once each, to start it again.
        ([$all | sort_by(-.start)[] | select(.duration >= 0 and ($running == null or task != ($running | task)))]
            | reduce .[] as $e ([]; if any(.[]; task == ($e | task)) then . else . + [$e] end) | .[:6][]
            | task as $task | ([$all[] | select(task == $task)] | within($days[6]; $days[7])) as $time
            | { label: (name | .[:80]), icon: "play.circle.fill", color: "pink", action: "start:\(.id)",
                value: ([(if (.description // .task_name // "") != "" then .project_name // empty | .[:24] else empty end), (if $time > 0 then $time | clock else empty end)] | join(" · ")) }
            | if .value == "" then del(.value) else . end)
    ]),
    input: { action: "new", placeholder: $w.ask },
    buttons: [(if $running then { title: $w.stop, action: "stop" } else empty end), (if $two != "" then { title: "Toggl", url: "https://focus.toggl.com" } else { title: "Toggl", url: "https://track.toggl.com/timer" } end)],
    refresh: 60
} + (if $running then { since: $running.start } else {} end) + (if $goal > 0 then { progress: ([$spent[6] / $goal / 3600, 1] | min) } else {} end)' <<< "$cache"
