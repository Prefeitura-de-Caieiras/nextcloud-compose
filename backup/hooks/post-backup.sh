#!/bin/sh
# Hook do Backrest ao fim do snapshot (CONDITION_SNAPSHOT_END: roda com sucesso ou falha):
# desliga a manutenção do Nextcloud. Idempotente (desligar já desligada é sucesso).
# Sai com status != 0 só se não conseguir desligar, para o Backrest notificar.
set -eu

HOOK_NAME=post-backup
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"

if ! maintenance --off; then
  log "NÃO conseguiu desligar a manutenção: desligue manualmente (occ maintenance:mode --off)"
  exit 1
fi
log "manutenção desligada"
