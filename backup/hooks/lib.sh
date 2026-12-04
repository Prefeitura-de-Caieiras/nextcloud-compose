#!/bin/sh
# Funções comuns aos hooks do Backrest. Carregado com "." pelos hooks.
# Regra: nunca imprimir valores de variáveis nem URLs completas (os webhooks
# do Portainer e o push do Uptime Kuma levam o token na URL).

# Container do Nextcloud (container_name em compose.yml).
NEXTCLOUD_CONTAINER=nextcloud
# Dump do Postgres gravado pelo pre-backup.sh (DUMP_DIR só muda nos testes).
# shellcheck disable=SC2034 # usado pelo pre-backup.sh e pelo on-success.sh
DUMP_FILE="${DUMP_DIR:-/dumps}/nextcloud.dump"

log() {
  printf '%s: %s\n' "$HOOK_NAME" "$*" >&2
}

# Liga/desliga a manutenção pelo occ, como www-data (via DOCKER_HOST = socket-proxy).
maintenance() { # $1 = --on | --off
  docker exec -u www-data "$NEXTCLOUD_CONTAINER" php occ maintenance:mode "$1" >/dev/null
}

# Verdadeiro se $1 é um dump pg_dump -Fc: não vazio e com a assinatura PGDMP.
is_pgdump() {
  [ -s "$1" ] && [ "$(dd if="$1" bs=5 count=1 2>/dev/null)" = PGDMP ]
}

# Só o host da URL (sem esquema, credenciais, caminho, query nem token).
url_host() {
  _h=${1#*://}
  _h=${_h%%/*}
  _h=${_h%%\?*}
  _h=${_h##*@}
  printf '%s' "$_h"
}
