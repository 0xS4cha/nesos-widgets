#!/bin/bash
# Converts money. Type "120 usd", "120 usd eur" or "50 €".
# Daily rates of central banks, from https://frankfurter.dev. It receives the currencies, never the amount.
FROM=${NESOS_OPTION_FROM:-USD}
TO=${NESOS_OPTION_TO-"EUR
GBP
CHF
JPY"}

export LC_ALL=en_US.UTF-8
case $NESOS_LANGUAGE in
    fr) busy="Frankfurter ne répond pas pour le moment"
        words='{"title":"Convertisseur","for":"pour","hint":"120 usd, 50 € chf…","unknown":"Devise inconnue","thousands":" ","decimal":","}' ;;
    es) busy="Frankfurter no responde por ahora"
        words='{"title":"Conversor","for":"por","hint":"120 usd, 50 € chf…","unknown":"Divisa desconocida","thousands":".","decimal":","}' ;;
    *)  busy="Frankfurter does not answer for now"
        words='{"title":"Converter","for":"for","hint":"120 usd, 50 € chf…","unknown":"Unknown currency","thousands":",","decimal":"."}' ;;
esac

fail() { echo "$1" >&2; exit 1; }

typed=""
[[ $1 == convert ]] && typed=$2

# The amount, the currency it is in, then the ones to convert it to.
query=$(jq -nr --argjson w "$words" --arg typed "$typed" --arg from "$FROM" --arg to "$TO" '
# "1,200.50", "1 200,50" and "1.5" all work. A lone separator before 3 digits follows the language.
def amount:
    gsub("[^0-9.,]"; "") | sub("[.,]+$"; "")
    | if test("[.].*,") then gsub("[.]"; "") | sub(","; ".")
      elif test(",.*[.]") then gsub(","; "")
      elif test("([.,]).*[.,]") then gsub("[.,]"; "")
      elif test("^[1-9][0-9]{0,2}[.,][0-9]{3}$") and (test("[" + $w.thousands + "]")) then gsub("[.,]"; "")
      else sub(","; ".") end
    | tonumber? // 1;
($typed | ascii_upcase) as $text
| ([$text | match("[0-9][0-9.,\\s]*").string][0] // "1") as $number
| ($text | sub("[0-9][0-9.,\\s]*"; " ")
    | gsub("€|\\bEUROS?\\b"; " EUR ") | gsub("[$]|\\bDOLLARS?\\b"; " USD ") | gsub("£|\\bPOUNDS?\\b|\\bLIVRES?\\b"; " GBP ") | gsub("¥|\\bYENS?\\b"; " JPY ")
    | [scan("\\b[A-Z]{3}\\b")]) as $codes
| ($codes[0] // $from) as $base
| ($codes[1:] + ($to | ascii_upcase | [scan("\\b[A-Z]{3}\\b")])) as $targets
| (reduce ($targets[], "EUR", "USD") as $c ([]; if $c == $base or index($c) then . else . + [$c] end)) as $unique
# The two last ones are only there in case nothing else is left.
| ($unique | if ($targets - [$base]) == [] then .[:1] else map(select(. as $c | $targets | index($c))) end) as $list
| "\($number | amount) \($base) \($list[:12] | join(","))"') || exit 1
read -r amount base targets <<< "$query"

start=$(date -v-30d +%Y-%m-%d)
data=$(curl -s --max-time 8 -w '\n%{http_code}' "https://api.frankfurter.dev/v1/$start..?base=$base&symbols=$targets") || fail "$busy"
case ${data##*$'\n'} in
    200) data=${data%$'\n'*} ;;
    # The line to type in stays there, to correct it.
    400 | 404 | 422) data='{"rates":{}}' ;;
    *) fail "$busy" ;;
esac

jq --argjson w "$words" --argjson amount "$amount" --arg base "$base" --arg targets "$targets" '
def grouped: if length > 3 then (.[:-3] | grouped) + $w.thousands + .[-3:] else . end;
def fixed($n): . * pow(10; $n) | round | tostring | if $n == 0 then grouped
    else ("0" * ([$n + 1 - length, 0] | max) // "") + . | (.[:-$n] | grouped) + $w.decimal + .[-$n:] end;
def money($code): fixed(if ($code | IN("JPY", "KRW", "IDR")) and . >= 10 then 0 elif . >= 1 or . == 0 then 2 else 4 end);
def short: if . == floor then tostring | grouped else fixed(2) end;
(.rates | to_entries | sort_by(.key)) as $days
| ($days[-1].value // {}) as $rates
| ($targets | split(",")) as $asked | ($asked | map(select($rates[.]))) as $list
| { title: $w.title, icon: "arrow.left.arrow.right.circle.fill", input: { action: "convert", placeholder: $w.hint }, refresh: 21600 }
+ if $rates[$asked[0]] == null then { color: "orange", value: "–", caption: "\($w.unknown) (\(if $list == [] then $base else $asked[0] end))" }
  else $list[0] as $main | {
    color: "green",
    value: "\($amount * $rates[$main] | money($main)) \($main)",
    compact: ($amount * $rates[$main] | money($main)),
    caption: "\($w.for) \($amount | short) \($base) · \($days[-1].key)",
    chart: [$days[].value[$main] | numbers],
    rows: ($list[1:] | map({ label: ., value: (. as $code | $amount * $rates[$code] | money($code)), icon: "banknote.fill" }))
  } end' <<< "$data"
