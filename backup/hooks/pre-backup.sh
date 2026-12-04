#!/bin/sh
# Hook do Backrest antes do snapshot (CONDITION_SNAPSHOT_START, erro = cancelar):
# liga a manutenção do Nextcloud e grava o dump do Postgres em $DUMP_DIR/nextcloud.dump.
# Em qualquer falha: apaga o dump, desliga a manutenção e sai com status != 0.
# Sucesso: a manutenção fica ligada; o post-backup.sh a desliga ao fim do snapshot.
set -eu

HOOK_NAME=pre-backup
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"

dump_dir=${DUMP_DIR:-/dumps}
dump="$dump_dir/nextcloud.dump"
tmp="$dump.tmp"
# Container do Postgres (container_name em compose.yml).
POSTGRES_CONTAINER=postgres
done_ok=0

on_exit() {
  rc=$?
  [ "$done_ok" -eq 1 ] && exit 0
  [ "$rc" -ne 0 ] || rc=1
  rm -f "$tmp" "$dump"
  if maintenance --off; then
    log "falhou; dump removido e manutenção desligada"
  else
    log "falhou e NÃO conseguiu desligar a manutenção: desligue manualmente (occ maintenance:mode --off)"
  fi
  exit "$rc"
}
trap on_exit EXIT
trap 'exit 1' HUP INT TERM

if [ -z "${POSTGRES_USER:-}" ] || [ -z "${POSTGRES_DB:-}" ]; then
  log "POSTGRES_USER e POSTGRES_DB são obrigatórias"
  exit 1
fi

# Um dump antigo nunca pode entrar no snapshot como se fosse o atual.
rm -f "$tmp" "$dump"

if ! maintenance --on; then
  log "não conseguiu ligar a manutenção"
  exit 1
fi
log "manutenção ligada"

if ! docker exec "$POSTGRES_CONTAINER" pg_dump -U "$POSTGRES_USER" -Fc "$POSTGRES_DB" >"$tmp"; then
  log "pg_dump falhou"
  exit 1
fi
if [ ! -s "$tmp" ]; then
  log "pg_dump gerou dump vazio"
  exit 1
fi
# Formato custom (-Fc) começa com a assinatura PGDMP.
if [ "$(dd if="$tmp" bs=5 count=1 2>/dev/null)" != PGDMP ]; then
  log "dump sem a assinatura PGDMP"
  exit 1
fi

mv -f "$tmp" "$dump"
done_ok=1
log "dump gravado; manutenção segue ligada até o fim do snapshot"
