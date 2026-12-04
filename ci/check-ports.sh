#!/usr/bin/env bash
# Valida as portas publicadas no host por um ou mais arquivos compose.
# Uso: ci/check-ports.sh <compose-file>...
# Sai com 0 se todas as portas são permitidas; com 1 listando as violações.
#
# Permitido em todas as interfaces: 80, 443, 3478, 5349, 49160-49200, 20000-20499.
# Qualquer outra porta só é aceita presa ao LAN_IP.
set -euo pipefail

if [ "$#" -lt 1 ]; then
  echo "uso: $0 <compose-file>..." >&2
  exit 2
fi

sentinel="10.9.9.9"
args=()
for f in "$@"; do
  args+=(-f "$f")
done

# Variáveis obrigatórias (${VAR:?...}) recebem um valor fictício: aqui só importam as portas.
required=()
while IFS= read -r var; do
  required+=("$var=check-ports")
done < <(grep -ohE '\$\{[A-Z_][A-Z0-9_]*:\?' "$@" | sed -E 's/^\$\{//; s/:\?$//' | sort -u)

json=$(env "${required[@]}" LAN_IP="$sentinel" docker compose "${args[@]}" config --format json)

violations=$(jq -r --arg lan "$sentinel" '
  def allowed($p):
    ($p | IN(80, 443, 3478, 5349))
    or ($p >= 49160 and $p <= 49200)
    or ($p >= 20000 and $p <= 20499);
  def expand:
    if . == null or . == "" then []
    else (tostring | split("-") | map(tonumber)) as $r
      | [range($r[0]; ($r[-1] + 1))]
    end;
  .services | to_entries[] | .key as $svc
  | (.value.ports // [])[]
  | select((.host_ip // "") != $lan)
  | (.published | expand) as $ports
  | if ($ports | length) == 0
    then "\($svc): porta \(.target) publicada sem porta fixa no host"
    else $ports[] | select(allowed(.) | not)
      | "\($svc): porta \(.) fora da allowlist (todas as interfaces)"
    end
' <<<"$json")

if [ -n "$violations" ]; then
  echo "Portas fora da allowlist:" >&2
  echo "$violations" >&2
  exit 1
fi
