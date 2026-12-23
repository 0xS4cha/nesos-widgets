#!/bin/bash
# Prices from https://www.tradingview.com, often 15 minutes late. Not made by TradingView.
# It receives the symbols below, and nothing else. The first one is the big number.
# TradingView gives no past prices here: the chart is made of those seen so far, kept in ~/Library/Caches.
SYMBOLS=${NESOS_OPTION_SYMBOLS-"NASDAQ:IXIC
SP:SPX
EURONEXT:PX1
NASDAQ:AAPL"}
HISTORY="$HOME/Library/Caches/nesos-tradingview.json"

export LC_ALL=C
case $NESOS_LANGUAGE in
    fr) missing="Aucun symbole trouvé" space=" " point="," ;;
    es) missing="No se encontró ningún símbolo" space="." point="," ;;
    *) missing="No symbol found" space="," point="." ;;
esac

query=$(printf '%s\n' "$SYMBOLS" | jq -Rnc '{
    symbols: { tickers: [inputs | gsub("\\s"; "") | ascii_upcase | select(. != "")][:20] },
    columns: ["description", "close", "change"]
}')
data=$(curl -fsS --max-time 8 -H "Content-Type: application/json" --data "$query" "https://scanner.tradingview.com/global/scan") || exit 1

# In the order asked for, without the symbols that do not exist.
quotes=$(printf '%s' "$data" | jq -c --argjson query "$query" '
    (.data // []) as $found | [$query.symbols.tickers[] as $symbol | $found[] | select(.s == $symbol and .d[1] != null)
    | { symbol: .s, name: (.d[0] | sub(",? (Composite Index|Index|Inc\\.|Corporation|Corp\\.)$"; "")), price: .d[1], change: (.d[2] // 0) }]')
if [ "$(printf '%s' "$quotes" | jq length)" = 0 ]; then
    echo "$missing" >&2
    exit 1
fi

# A price that has not moved, at night for example, adds nothing.
past=$(jq -c . "$HISTORY" 2>/dev/null)
history=$(printf '%s' "$quotes" | jq -c --argjson past "${past:-null}" '.[0] as $first
    | (if $past.symbol? == $first.symbol then $past.prices else [] end) as $prices
    | { symbol: $first.symbol, prices: (if $prices[-1:] == [$first.price] then $prices else ($prices + [$first.price])[-120:] end) }')
printf '%s\n' "$history" > "$HISTORY"

printf '%s' "$quotes" | jq --argjson history "$history" --arg space "$space" --arg point "$point" '
def digits($n): pow(10; $n) as $p | (. * $p | round) as $all | ($all / $p | floor | tostring) as $whole
    | ($whole | [while(. != ""; .[:-3]) | .[-3:]] | reverse | join($space))
    + (if $n > 0 then $point + (("0000" + ($all % $p | tostring))[-$n:]) else "" end);
def price: if . >= 10000 then digits(0) elif . >= 10 then digits(2) else digits(4) end;
def change: (if . < 0 then "-" else "+" end) + (fabs | digits(2)) + "%";
def color: if . < 0 then "red" else "green" end;
{
  title: "TradingView", icon: "chart.line.uptrend.xyaxis", color: (.[0].change | color),
  value: (.[0].price | price), caption: "\(.[0].name)  \(.[0].change | change)",
  rows: map({
    label: .name, value: (.change | change), color: (.change | color),
    url: "https://www.tradingview.com/symbols/\(.symbol | sub(":"; "-") | @uri)/"
  }),
  refresh: 300,
  # The chart needs a point now and then, seen or not.
  background: true
} + (if ($history.prices | length) > 1 then { chart: $history.prices } else {} end)'
