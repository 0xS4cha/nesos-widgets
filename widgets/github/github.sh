#!/bin/bash
# Your pull requests, issues, stars and downloads, from https://api.github.com.
# It sends your GitHub name, the repository below and, if you give one, your token to GitHub, and to nothing else.
# Without a token, it only sees what is public. A token that can only read is enough.
LOGIN=${NESOS_OPTION_LOGIN:-}
REPO=${NESOS_OPTION_REPO:-}
TOKEN=${NESOS_OPTION_TOKEN:-}

export LC_ALL=C
case $NESOS_LANGUAGE in
    fr) setup="Ajoute ton nom GitHub dans les options du widget" refused="GitHub refuse ce jeton. Il a peut-être expiré"
        unknown="GitHub ne trouve pas" limit="Trop de demandes à GitHub : ajoute un jeton, ou attends un peu" busy="GitHub ne répond pas pour le moment"
        words='{"stars":"étoiles","star":"étoile","review":"À relire","mine":"Mes PR ouvertes","issues":"Issues ouvertes","downloads":"Téléchargements","latest":"Dernière version"}' ;;
    es) setup="Añade tu nombre de GitHub en las opciones del widget" refused="GitHub rechaza este token. Quizá caducó"
        unknown="GitHub no encuentra" limit="Demasiadas peticiones a GitHub: añade un token o espera un poco" busy="GitHub no responde por ahora"
        words='{"stars":"estrellas","star":"estrella","review":"Por revisar","mine":"Mis PR abiertas","issues":"Issues abiertas","downloads":"Descargas","latest":"Última versión"}' ;;
    *)  setup="Add your GitHub name in the options of the widget" refused="GitHub refused this token. It may have expired"
        unknown="GitHub cannot find" limit="Too many requests to GitHub: add a token, or wait a little" busy="GitHub does not answer for now"
        words='{"stars":"stars","star":"star","review":"To review","mine":"My open PRs","issues":"Open issues","downloads":"Downloads","latest":"Latest release"}' ;;
esac

fail() { echo "$1" >&2; exit 1; }

REPO=${REPO#*github.com/}
REPO=${REPO%/}
[[ $LOGIN =~ ^[A-Za-z0-9-]{1,39}$ ]] || fail "$setup"
[[ -z $REPO || $REPO =~ ^[A-Za-z0-9-]+/[A-Za-z0-9._-]+$ ]] || fail "$unknown $REPO"
[[ -z $TOKEN || $TOKEN =~ ^[A-Za-z0-9_]+$ ]] || fail "$refused"

folder=$(mktemp -d) || exit 1
trap 'rm -rf "$folder"' EXIT

# Writes an answer and its HTTP code in the folder. The token goes through the standard input, out of sight of other programs.
ask() {
    { [[ -z $TOKEN ]] || printf 'header = "Authorization: Bearer %s"' "$TOKEN"; } |
        curl -s --max-time 8 -K - -o "$folder/$1" -w '%{http_code}' "https://api.github.com/$2" > "$folder/$1.code"
}

ask repos "users/$LOGIN/repos?per_page=100&type=owner&sort=pushed" &
ask review "search/issues?per_page=5&q=is:open+is:pr+archived:false+review-requested:$LOGIN" &
ask mine "search/issues?per_page=5&q=is:open+is:pr+archived:false+author:$LOGIN" &
ask issues "search/issues?per_page=1&q=is:open+is:issue+archived:false+user:$LOGIN" &
[[ -z $REPO ]] || ask releases "repos/$REPO/releases?per_page=100" &
wait

for name in repos review mine issues ${REPO:+releases}; do
    case $(< "$folder/$name.code") in
        200) ;;
        401) fail "$refused" ;;
        403 | 429) fail "$limit" ;;
        404 | 422) [[ $name == releases ]] && fail "$unknown $REPO"; fail "$unknown $LOGIN" ;;
        *) fail "$busy" ;;
    esac
done
[[ -n $REPO ]] || echo "[]" > "$folder/releases"

jq -n --argjson w "$words" --arg login "$LOGIN" --arg repo "$REPO" \
    --slurpfile repos "$folder/repos" --slurpfile review "$folder/review" --slurpfile mine "$folder/mine" \
    --slurpfile issues "$folder/issues" --slurpfile releases "$folder/releases" '
def pulls($icon; $color): .items[:3][] | { label: .title[:80], icon: $icon, color: $color, value: (.repository_url | split("/")[-1]), url: .html_url };
# Not the small files that programs read to look for updates.
def downloads: [.assets[]? | select(.name | test("\\.(xml|json|ya?ml|txt|sig|asc|sha256|blockmap)$") | not).download_count] | add // 0;
($repos[0] | map(select(.fork | not))) as $own
| ([$own[].stargazers_count] | add // 0) as $stars
| ($releases[0] | map(select(.draft | not))) as $releases
| {
    title: "GitHub", icon: "chevron.left.forwardslash.chevron.right", color: "purple",
    value: $stars, caption: (if $stars == 1 then $w.star else $w.stars end),
    rows: [
        { label: $w.review, icon: "eye.fill", value: $review[0].total_count, color: (if $review[0].total_count > 0 then "orange" else "white" end), url: "https://github.com/pulls/review-requested" },
        ($review[0] | pulls("arrow.triangle.pull"; "orange")),
        { label: $w.mine, icon: "arrow.triangle.pull", value: $mine[0].total_count, url: "https://github.com/pulls" },
        ($mine[0] | pulls("arrow.turn.down.right"; "white")),
        { label: $w.issues, icon: "smallcircle.filled.circle", value: $issues[0].total_count, url: "https://github.com/issues?q=is%3Aopen+is%3Aissue+user%3A\($login)" },
        (if ($releases | length) > 0 then
            { label: $w.downloads, icon: "arrow.down.circle.fill", color: "green", value: ([$releases[] | downloads] | add), url: "https://github.com/\($repo)/releases" },
            { label: $w.latest, icon: "tag.fill", value: "\($releases[0].tag_name[:20]) · \($releases[0] | downloads)", url: $releases[0].html_url }
        else empty end),
        ($own | sort_by(-.stargazers_count) | .[:5][] | select(.stargazers_count > 0)
            | { label: .name, icon: "star.fill", color: "yellow", value: .stargazers_count, url: .html_url })
    ],
    buttons: [{ title: "GitHub", url: "https://github.com/\($login)" }],
    refresh: 900
}'
