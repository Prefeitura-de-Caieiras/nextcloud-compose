#!/bin/sh
# Hook do Backrest após snapshot bem-sucedido (CONDITION_SNAPSHOT_SUCCESS).
# Deve vir DEPOIS do post-backup.sh na lista de hooks do plano: o deploy recria
# containers e não pode correr junto com o desligamento da manutenção.
#   1. GET em KUMA_PUSH_URL (heartbeat "backup ok" do push monitor);
#   2. POST em cada URL de PORTAINER_WEBHOOKS (separadas por espaço): deploy pós-backup.
# Variável ausente/vazia = etapa pulada (sai com 0). Falha de alguma chamada = status != 0.
# Só o host das URLs aparece no log: o token está na própria URL.
set -eu

HOOK_NAME=on-success
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"

failed=0

if [ -n "${KUMA_PUSH_URL:-}" ]; then
  host=$(url_host "$KUMA_PUSH_URL")
  if wget -q -T 30 -O /dev/null "$KUMA_PUSH_URL" 2>/dev/null; then
    log "push do Uptime Kuma feito ($host)"
  else
    log "push do Uptime Kuma falhou ($host)"
    failed=1
  fi
else
  log "KUMA_PUSH_URL não definida; push pulado"
fi

if [ -n "${PORTAINER_WEBHOOKS:-}" ]; then
  set -f
  for url in $PORTAINER_WEBHOOKS; do
    host=$(url_host "$url")
    if wget -q -T 30 -O /dev/null --post-data='' "$url" 2>/dev/null; then
      log "webhook de deploy chamado ($host)"
    else
      log "webhook de deploy falhou ($host)"
      failed=1
    fi
  done
  set +f
else
  log "PORTAINER_WEBHOOKS não definida; deploy pulado"
fi

if [ "$failed" -ne 0 ]; then
  log "uma ou mais chamadas falharam"
  exit 1
fi
