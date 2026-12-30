#!/usr/bin/env bash
# dorks.sh — generador de dorks para OSINT chileno con salida JSON
# uso: ./dorks.sh -n 912345678 [--fetch] [-o salida.json]
#      ./dorks.sh -p "Nombre Apellido" [--fetch]
set -euo pipefail

UA='Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0 Safari/537.36'
MODE='' VALUE='' FETCH=0 OUT='dorks.json'

uso(){ sed -n '2,5p' "$0"; exit 1; }
while [[ $# -gt 0 ]]; do
  case "$1" in
    -n) MODE=phone; VALUE="${2:-}"; shift 2 ;;
    -p) MODE=name;  VALUE="${2:-}"; shift 2 ;;
    --fetch) FETCH=1; shift ;;
    -o) OUT="${2:-}"; shift 2 ;;
    *) uso ;;
  esac
done
[[ -n $MODE && -n $VALUE ]] || uso

# ---------- variantes ----------
VARS=()
if [[ $MODE == phone ]]; then
  D=$(printf '%s' "$VALUE" | tr -cd '0-9')
  [[ ${#D} -eq 11 && ${D:0:2} == 56 ]] && D=${D:2}
  [[ ${#D} -eq 9 ]] || { echo "número inválido: $VALUE" >&2; exit 1; }
  VARS=("$D" "+56$D" "56$D" "${D:0:1} ${D:1:4} ${D:5}")
  SITES=(mercadopublico.cl yapo.cl mercadolibre.cl instagram.com
         facebook.com linkedin.com tiktok.com x.com cl gob.cl
         diariooficial.interior.gob.cl github.com)
else
  VARS=("$VALUE")
  SITES=(diariooficial.interior.gob.cl mercadopublico.cl
         registrodeempresasysociedades.cl infolobby.cl
         instagram.com linkedin.com facebook.com cl gob.cl uchile.cl uc.cl)
fi

# ---------- construcción ----------
BASE=$(jq -n --arg modo "$MODE" --arg valor "$VALUE" '
  {generado:(now|todate), modo:$modo, valor:$valor, consultas:[]}')

CONSULTAS=$(
  for s in "${SITES[@]}"; do
    for v in "${VARS[@]}"; do
      printf '%s\t"%s" site:%s\n' "$s" "$v" "$s"
    done
  done | jq -Rn '[inputs | split("\t") | {sitio:.[0], query:.[1]}]
                | to_entries | map(.value + {id:(.key+1)})'
)
BASE=$(jq --argjson c "$CONSULTAS" '.consultas = $c' <<<"$BASE")

# ---------- ejecución opcional ----------
fetch_urls(){
  curl -sS -A "$UA" --max-time 25 --retry 2 --retry-delay 4 \
    "https://html.duckduckgo.com/html/?q=$(jq -rn --arg q "$1" '$q|@uri')" \
  | grep -oE 'uddg=[^"&]+' | sed 's/^uddg=//' \
  | python3 -c 'import sys,urllib.parse
for l in sys.stdin: print(urllib.parse.unquote(l.strip()))' \
  | awk '!v[$0]++' | head -8
}

if [[ $FETCH -eq 1 ]]; then
  RES=$(
    jq -c '.consultas[]' <<<"$BASE" | while read -r c; do
      q=$(jq -r '.query' <<<"$c")
      sleep "$(awk -v s=$RANDOM 'BEGIN{printf "%.1f", 2+s/32768*2}')"
      u=$(fetch_urls "$q" || true)
      jq -n --argjson c "$c" --arg u "$u" \
        '{consulta:$c, urls:($u|split("\n")|map(select(length>0)))}'
      printf '.' >&2
    done | jq -s '.' )
  echo >&2
  BASE=$(jq --argjson r "$RES" '.resultados = $r' <<<"$BASE")
fi

jq '.' <<<"$BASE" > "$OUT"
echo "escrito: $OUT  ($(jq '.consultas|length' "$OUT") consultas)" >&2


ENGINE=ddg
# en el parser, junto a las demás opciones:
#   --engine) ENGINE="${2:-ddg}"; shift 2 ;;
[[ $ENGINE == cse ]] && { : "${CSE_KEY:?falta CSE_KEY}"; : "${CSE_CX:?falta CSE_CX}"; }

fetch_urls(){
  if [[ $ENGINE == cse ]]; then
    curl -sS --max-time 25 -G 'https://www.googleapis.com/customsearch/v1' \
      --data-urlencode "key=$CSE_KEY" --data-urlencode "cx=$CSE_CX" \
      --data-urlencode "q=$1" --data-urlencode 'num=10' \
    | jq -r '.items[]?.link'
  else
    curl -sS -A "$UA" --max-time 25 --retry 2 --retry-delay 4 \
      "https://html.duckduckgo.com/html/?q=$(jq -rn --arg q "$1" '$q|@uri')" \
    | grep -oE 'uddg=[^"&]+' | sed 's/^uddg=//' \
    | python3 -c 'import sys,urllib.parse
for l in sys.stdin: print(urllib.parse.unquote(l.strip()))'
  fi | awk '!v[$0]++' | head -8
}
