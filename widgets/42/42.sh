#!/bin/bash
# Your time at school 42, your black hole and what comes next, from https://api.intra.42.fr.
# It sends 42 the UID and the secret of your own API application, your login and the number of your campus.
# Nothing is written to the disk, and the secret never appears in the list of running programs.
LOGIN=${NESOS_OPTION_LOGIN:-}
APP_UID=${NESOS_OPTION_UID:-}
SECRET=${NESOS_OPTION_SECRET:-}
GOAL=${NESOS_OPTION_GOAL:-0}

export LC_ALL=C
case $NESOS_LANGUAGE in
    fr) setup="Ajoute ton login, l'UID et le secret de ton application 42 dans les options du widget"
        refused="42 refuse l'UID ou le secret. Recopie les deux depuis la page de ton application : le secret change de temps en temps"
        nobody="Aucun étudiant avec ce login"
        busy="42 ne répond pas pour le moment"
        words='{"month":"ce mois-ci","today":"aujourd’hui","goal":"Objectif","perDay":"Par jour ouvré","hole":"Trou noir","days":"j","level":"Niveau","points":"Points d’évaluation","project":"En cours"}' ;;
    es) setup="Añade tu login, el UID y el secreto de tu aplicación de 42 en las opciones del widget"
        refused="42 rechaza el UID o el secreto. Copia los dos de nuevo desde la página de tu aplicación: el secreto cambia a veces"
        nobody="Ningún estudiante con este login"
        busy="42 no responde por ahora"
        words='{"month":"este mes","today":"hoy","goal":"Objetivo","perDay":"Por día laborable","hole":"Agujero negro","days":"d","level":"Nivel","points":"Puntos de evaluación","project":"En curso"}' ;;
    *)  setup="Add your login, and the UID and secret of your 42 application, in the options of the widget"
        refused="42 refused the UID or the secret. Copy both again from the page of your application: the secret changes now and then"
        nobody="No student with this login"
        busy="42 does not answer for now"
        words='{"month":"this month","today":"today","goal":"Goal","perDay":"Per working day","hole":"Black hole","days":"d","level":"Level","points":"Evaluation points","project":"In progress"}' ;;
esac

fail() { echo "$1" >&2; exit 1; }

# These go into addresses and headers: nothing but the characters they are made of.
[[ $LOGIN =~ ^[A-Za-z0-9_-]+$ && $APP_UID =~ ^[A-Za-z0-9_-]+$ && $SECRET =~ ^[A-Za-z0-9_-]+$ ]] || fail "$setup"
[[ $GOAL =~ ^[0-9]{1,3}$ ]] || GOAL=0

# curl reads the keys from its input, where other programs cannot see them. 42 allows two requests a second.
token=$(printf 'data = "grant_type=client_credentials&client_id=%s&client_secret=%s"' "$APP_UID" "$SECRET" |
    curl -s --max-time 4 -K - "https://api.intra.42.fr/oauth/token") || fail "$busy"
[[ $token == *invalid_client* ]] && fail "$refused"
token=$(jq -r '.access_token // empty' <<< "$token" 2>/dev/null)
[[ $token =~ ^[A-Za-z0-9._-]+$ ]] || fail "$busy"
# Prints the answer. Returns 4 when 42 does not know what was asked for, 1 for any other trouble.
ask() {
    local answer try
    for try in 1 2; do
        answer=$(printf 'header = "Authorization: Bearer %s"' "$token" |
            curl -s -g --max-time 4 -w '\n%{http_code}' -K - "https://api.intra.42.fr/v2/$1") || return 1
        case ${answer##*$'\n'} in
            200) printf '%s' "${answer%$'\n'*}"; return 0 ;;
            404) return 4 ;;
            429) sleep 1 ;;
            *) return 1 ;;
        esac
    done
    return 1
}

user=$(ask "users/$LOGIN")
case $? in 0) ;; 4) fail "$nobody" ;; *) fail "$busy" ;; esac
# From the start of the month, or two weeks ago if that is earlier.
from=$(date +%Y-%m-01)
[[ $(date -v-13d +%Y-%m-%d) < $from ]] && from=$(date -v-13d +%Y-%m-%d)
hours=$(ask "users/$LOGIN/locations_stats?begin_at=$from&end_at=$(date -v+1d +%Y-%m-%d)") || fail "$busy"
campus=$(jq -r '(first(.campus_users[]? | select(.is_primary)) // .campus_users[0]?).campus_id // empty' <<< "$user")
events="[]"
if [[ $campus =~ ^[0-9]+$ ]]; then
    now=$(date -u +%Y-%m-%dT%H:%M:%SZ)
    events=$(ask "campus/$campus/events?sort=begin_at&range[begin_at]=$now,$(date -u -v+14d +%Y-%m-%dT%H:%M:%SZ)&page[size]=1") || events="[]"
fi

printf '%s\n' "$user" "$hours" "$events" | jq -s --argjson w "$words" --argjson goal "$GOAL" --arg today "$(date +%Y-%m-%d)" '
def noon: . + "T12:00:00Z" | fromdate;
def day: strftime("%Y-%m-%d");
def hours: split(":") | map(tonumber) | .[0] + .[1] / 60 + .[2] / 3600;
def clock: (. * 60 | round) | "\(. / 60 | floor) h \(. % 60 | if . < 10 then "0\(.)" else . end)";
def date: sub("\\.[0-9]+Z$"; "Z") | fromdate;
.[0] as $user | (.[1] | if type == "object" then map_values(hours) else {} end) as $spent | .[2] as $events
| ($today | noon) as $now
| ([$spent | to_entries[] | select(.key[:7] == $today[:7]).value] | add // 0) as $month
| ([range(0; 31) | $now + . * 86400 | select((day)[:7] == $today[:7]) | strftime("%u") | select(tonumber < 6)] | length) as $open
# The main cursus, or else the last one started, such as a piscine.
| ([$user.cursus_users[]? | select(.cursus.slug == "42cursus")][0] // ([$user.cursus_users[]?] | sort_by(.begin_at) | last)) as $cursus
| [$user.projects_users[]? | select(.status == "in_progress" and .project.parent_id == null)] as $projects
| {
    title: "42", icon: "graduationcap.fill", color: "teal",
    value: ($month | clock), caption: "\($w.month) · \($spent[$today] // 0 | clock) \($w.today)",
    chart: [range(13; -1; -1) | $spent[$now - . * 86400 | day] // 0 | . * 10 | round / 10],
    rows: ([
        (if $goal > 0 then
            { label: $w.goal, icon: "target", value: "\($month / $goal * 100 | floor) %", progress: ([$month / $goal, 1] | min),
              color: (if $month >= $goal then "green" else "teal" end) },
            (if $month < $goal and $open > 0 then
                (($goal - $month) / $open | { label: $w.perDay, icon: "clock", value: clock,
                    color: (if . > 10 then "red" elif . > 7 then "orange" else "white" end) })
            else empty end)
        else empty end),
        ($cursus.blackholed_at // empty | (date - now) / 86400 | floor | select(. >= 0) | {
            label: $w.hole, icon: "circle.dashed", value: "\(.) \($w.days)",
            color: (if . < 14 then "red" elif . < 45 then "orange" else "green" end)
        }),
        ($projects[:3][] | {
            label: .project.name, icon: "hammer.fill", value: $w.project,
            url: "https://projects.intra.42.fr/projects/\(.project.slug | @uri)/mine"
        }),
        ($events[0]? // empty | {
            label: .name, icon: "calendar", value: (.begin_at | date | strflocaltime("%d/%m %H:%M")),
            url: "https://profile.intra.42.fr/events/\(.id)"
        }),
        ($cursus.level // empty | { label: $w.level, icon: "chart.bar.fill", value: "\(. * 100 | round / 100)" }),
        { label: $w.points, icon: "person.2.fill", value: "\($user.correction_point // 0)", color: (if ($user.correction_point // 0) < 1 then "orange" else "white" end) }
    ]),
    buttons: [{ title: "Intra", url: "https://profile.intra.42.fr" }],
    refresh: 900
}'
