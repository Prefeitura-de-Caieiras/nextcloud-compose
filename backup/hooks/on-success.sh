#!/bin/sh
# Hook do Backrest após snapshot bem-sucedido (CONDITION_SNAPSHOT_SUCCESS). Em ordem:
#   1. desliga a manutenção (idempotente). O Backrest decide a ordem entre este hook e
#      o post-backup.sh; o deploy recria o container do Nextcloud, então a manutenção
#      precisa estar desligada ANTES dele. Se não desligar: nada de push nem deploy;
#   2. confere o dump do Postgres (existe, formato -Fc, de até 24h). Sem ele o snapshot
#      não tem o banco: nada de push nem deploy;
#   3. GET em KUMA_PUSH_URL (heartbeat "backup ok" do push monitor);
#   4. POST em cada URL de PORTAINER_WEBHOOKS (separadas por espaço, na ordem dada):
#      deploy pós-backup. A da stack nextcloud vem primeiro e a da ops por último: quando
#      a ops mudou, o redeploy recria o próprio container do Backrest, que roda este hook.
# Variável ausente/vazia = etapa pulada (sai com 0). Qualquer falha = status != 0.
# Só o host das URLs aparece no log: o token está na própria URL.
set -eu

HOOK_NAME=on-success
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"

if ! maintenance --off; then
  log "NÃO conseguiu desligar a manutenção: push e deploy cancelados (occ maintenance:mode --off)"
  exit 1
fi
log "manutenção desligada"

if ! is_pgdump "$DUMP_FILE"; then
  log "dump do Postgres ausente, vazio ou inválido: push e deploy cancelados"
  exit 1
fi
if [ -z "$(find "$DUMP_FILE" -mmin -1440)" ]; then
  log "dump do Postgres com mais de 24h: push e deploy cancelados"
  exit 1
fi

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
    # --no-check-certificate: o Portainer na LAN usa certificado autoassinado (docs/portainer.md).
    # -T 900: o webhook de stack Git do Portainer pode só responder depois do redeploy
    # (pull das imagens + recriação dos containers); 30s cortaria um deploy válido.
    if wget -q -T 900 -O /dev/null --no-check-certificate --post-data='' "$url" 2>/dev/null; then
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
