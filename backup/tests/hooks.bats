#!/usr/bin/env bats
# Testa os hooks do Backrest (backup/hooks) com docker e wget falsos na frente do PATH.

setup() {
  hooks="$BATS_TEST_DIRNAME/../hooks"
  work=$(mktemp -d)
  export STUB_LOG="$work/calls"
  export DUMP_DIR="$work/dumps"
  mkdir -p "$DUMP_DIR"
  : >"$STUB_LOG"
  export PATH="$BATS_TEST_DIRNAME/stubs:$PATH"
  export POSTGRES_USER=oc_admin POSTGRES_DB=nextcloud_db
  unset STUB_FAIL_ON STUB_EMPTY_DUMP PORTAINER_WEBHOOKS KUMA_PUSH_URL
}

# Dump válido e recente, como o pre-backup.sh deixa.
make_dump() {
  printf 'PGDMP dump falso\n' >"$DUMP_DIR/nextcloud.dump"
}

teardown() {
  rm -rf "${work:?}"
}

@test "pre-hook liga manutenção e gera dump" {
  run sh "$hooks/pre-backup.sh"
  [ "$status" -eq 0 ]
  grep -qF 'exec -u www-data nextcloud php occ maintenance:mode --on' "$STUB_LOG"
  grep -qF 'pg_dump' "$STUB_LOG"
  [ -s "$DUMP_DIR/nextcloud.dump" ]
  [ ! -e "$DUMP_DIR/nextcloud.dump.tmp" ]
  # Sucesso: a manutenção continua ligada até o post-hook.
  ! grep -qF 'maintenance:mode --off' "$STUB_LOG"
}

@test "pre-hook aborta com dump vazio" {
  export STUB_EMPTY_DUMP=1
  run sh "$hooks/pre-backup.sh"
  [ "$status" -ne 0 ]
  grep -qF 'maintenance:mode --off' "$STUB_LOG"
  [ ! -e "$DUMP_DIR/nextcloud.dump" ]
  [ ! -e "$DUMP_DIR/nextcloud.dump.tmp" ]
}

@test "pre-hook aborta se pg_dump falha" {
  export STUB_FAIL_ON=pg_dump
  echo "dump antigo" >"$DUMP_DIR/nextcloud.dump"
  run sh "$hooks/pre-backup.sh"
  [ "$status" -ne 0 ]
  grep -qF 'exec -u www-data nextcloud php occ maintenance:mode --off' "$STUB_LOG"
  [ -z "$(ls -A "$DUMP_DIR")" ]
}

@test "pre-hook aborta se a manutenção não liga" {
  export STUB_FAIL_ON='maintenance:mode --on'
  run sh "$hooks/pre-backup.sh"
  [ "$status" -ne 0 ]
  grep -qF 'maintenance:mode --off' "$STUB_LOG"
  ! grep -qF 'pg_dump' "$STUB_LOG"
}

@test "pre-hook aborta sem POSTGRES_USER e não liga a manutenção" {
  unset POSTGRES_USER
  run sh "$hooks/pre-backup.sh"
  [ "$status" -ne 0 ]
  ! grep -qF 'maintenance:mode --on' "$STUB_LOG"
  [[ "$output" == *POSTGRES_USER* ]]
}

@test "pre-hook rejeita dump que não é formato custom" {
  printf '#!/bin/sh\nprintf "docker %%s\\n" "$*" >>"$STUB_LOG"\n' >"$work/docker"
  printf 'case "$*" in *pg_dump*) echo "erro qualquer" ;; esac\n' >>"$work/docker"
  chmod +x "$work/docker"
  PATH="$work:$PATH" run sh "$hooks/pre-backup.sh"
  [ "$status" -ne 0 ]
  grep -qF 'maintenance:mode --off' "$STUB_LOG"
  [ -z "$(ls -A "$DUMP_DIR")" ]
}

@test "post-hook desliga manutenção mesmo após falha" {
  export STUB_FAIL_ON=pg_dump
  run sh "$hooks/pre-backup.sh"
  [ "$status" -ne 0 ]
  unset STUB_FAIL_ON
  run sh "$hooks/post-backup.sh"
  [ "$status" -eq 0 ]
  [ "$(grep -cF 'exec -u www-data nextcloud php occ maintenance:mode --off' "$STUB_LOG")" -eq 2 ]
  # Idempotente: rodar de novo continua dando certo.
  run sh "$hooks/post-backup.sh"
  [ "$status" -eq 0 ]
}

@test "post-hook falha visível se não consegue desligar a manutenção" {
  export STUB_FAIL_ON='maintenance:mode --off'
  run sh "$hooks/post-backup.sh"
  [ "$status" -ne 0 ]
  [[ "$output" == *"manutenção"* ]]
}

@test "deploy não dispara sem sucesso" {
  export PORTAINER_WEBHOOKS="http://a http://b" KUMA_PUSH_URL="http://kuma/api/push/x"
  export STUB_FAIL_ON=pg_dump
  run sh "$hooks/pre-backup.sh"
  [ "$status" -ne 0 ]
  run sh "$hooks/post-backup.sh"
  ! grep -q '^wget' "$STUB_LOG"
}

@test "on-success chama todos os webhooks e o push" {
  make_dump
  export PORTAINER_WEBHOOKS="http://a http://b" KUMA_PUSH_URL="http://kuma/api/push/x"
  run sh "$hooks/on-success.sh"
  [ "$status" -eq 0 ]
  [ "$(grep -c -- '--post-data' "$STUB_LOG")" -eq 2 ]
  grep -- '--post-data' "$STUB_LOG" | grep -qF 'http://a'
  grep -- '--post-data' "$STUB_LOG" | grep -qF 'http://b'
  [ "$(grep -v -- '--post-data' "$STUB_LOG" | grep -cF 'http://kuma/api/push/x')" -eq 1 ]
  # Portainer na LAN usa certificado autoassinado: só o webhook ignora a validação.
  [ "$(grep -- '--post-data' "$STUB_LOG" | grep -c -- '--no-check-certificate')" -eq 2 ]
  ! grep -v -- '--post-data' "$STUB_LOG" | grep -q -- '--no-check-certificate'
}

@test "on-success sem webhooks nem push só registra e sai com 0" {
  make_dump
  run sh "$hooks/on-success.sh"
  [ "$status" -eq 0 ]
  ! grep -q '^wget' "$STUB_LOG"
  grep -qF 'maintenance:mode --off' "$STUB_LOG"
  [[ "$output" == *PORTAINER_WEBHOOKS* ]]
  [[ "$output" == *KUMA_PUSH_URL* ]]
}

@test "on-success falha visível se um webhook falha" {
  make_dump
  export PORTAINER_WEBHOOKS="http://a/api/webhooks/tok-a http://b/api/webhooks/tok-b"
  export KUMA_PUSH_URL="http://kuma/api/push/tok-k" STUB_FAIL_ON=tok-a
  run sh "$hooks/on-success.sh"
  [ "$status" -ne 0 ]
  [[ "$output" == *"webhook"* ]]
  # Os demais continuam sendo chamados.
  grep -qF 'tok-b' "$STUB_LOG"
  grep -qF 'tok-k' "$STUB_LOG"
}

@test "on-success não imprime os tokens das URLs" {
  make_dump
  export PORTAINER_WEBHOOKS="https://portainer.lan:9443/api/stacks/webhooks/SEGREDO1"
  export KUMA_PUSH_URL="http://uptime-kuma:3001/api/push/SEGREDO2?status=up"
  run sh "$hooks/on-success.sh"
  [ "$status" -eq 0 ]
  [[ "$output" != *SEGREDO* ]]
  [[ "$output" == *portainer.lan* ]]
  export STUB_FAIL_ON=SEGREDO
  run sh "$hooks/on-success.sh"
  [ "$status" -ne 0 ]
  [[ "$output" != *SEGREDO* ]]
}

@test "on-success: webhooks com timeout longo (900s), na ordem dada; push com timeout curto" {
  make_dump
  export PORTAINER_WEBHOOKS="http://a/api/webhooks/primeiro http://b/api/webhooks/ultimo"
  export KUMA_PUSH_URL="http://kuma/api/push/x"
  run sh "$hooks/on-success.sh"
  [ "$status" -eq 0 ]
  posts=$(grep -c -- '--post-data' "$STUB_LOG")
  posts_900=$(grep -- '--post-data' "$STUB_LOG" | grep -cF -- '-T 900' || true)
  [ "$posts" -eq 2 ]
  [ "$posts_900" -eq "$posts" ]
  push_30=$(grep -F 'api/push/x' "$STUB_LOG" | grep -cF -- '-T 30' || true)
  [ "$push_30" -eq 1 ]
  first=$(grep -nF 'primeiro' "$STUB_LOG" | cut -d: -f1)
  last=$(grep -nF 'ultimo' "$STUB_LOG" | cut -d: -f1)
  [ "$first" -lt "$last" ]
}

@test "on-success desliga a manutenção antes do deploy" {
  make_dump
  export PORTAINER_WEBHOOKS="http://a http://b" KUMA_PUSH_URL="http://kuma/api/push/x"
  run sh "$hooks/on-success.sh"
  [ "$status" -eq 0 ]
  off=$(grep -nF 'exec -u www-data nextcloud php occ maintenance:mode --off' "$STUB_LOG" | head -1 | cut -d: -f1)
  first_post=$(grep -n -- '--post-data' "$STUB_LOG" | head -1 | cut -d: -f1)
  [ -n "$off" ] && [ -n "$first_post" ]
  [ "$off" -lt "$first_post" ]
}

@test "on-success não faz deploy nem push se a manutenção não desliga" {
  make_dump
  export PORTAINER_WEBHOOKS="http://a http://b" KUMA_PUSH_URL="http://kuma/api/push/x"
  export STUB_FAIL_ON='maintenance:mode --off'
  run sh "$hooks/on-success.sh"
  [ "$status" -ne 0 ]
  ! grep -q '^wget' "$STUB_LOG"
  [[ "$output" == *"manutenção"* ]]
}

@test "on-success recusa deploy e push sem dump" {
  export PORTAINER_WEBHOOKS="http://a" KUMA_PUSH_URL="http://kuma/api/push/x"
  run sh "$hooks/on-success.sh"
  [ "$status" -ne 0 ]
  ! grep -q '^wget' "$STUB_LOG"
  [[ "$output" == *"dump"* ]]
}

@test "on-success recusa deploy e push com dump vazio" {
  : >"$DUMP_DIR/nextcloud.dump"
  export PORTAINER_WEBHOOKS="http://a" KUMA_PUSH_URL="http://kuma/api/push/x"
  run sh "$hooks/on-success.sh"
  [ "$status" -ne 0 ]
  ! grep -q '^wget' "$STUB_LOG"
  [[ "$output" == *"dump"* ]]
}

@test "on-success recusa deploy e push com dump inválido" {
  echo "pg_dump: error" >"$DUMP_DIR/nextcloud.dump"
  export PORTAINER_WEBHOOKS="http://a" KUMA_PUSH_URL="http://kuma/api/push/x"
  run sh "$hooks/on-success.sh"
  [ "$status" -ne 0 ]
  ! grep -q '^wget' "$STUB_LOG"
}

@test "on-success recusa deploy e push com dump de mais de 24h" {
  make_dump
  touch -t 202001010000 "$DUMP_DIR/nextcloud.dump"
  export PORTAINER_WEBHOOKS="http://a" KUMA_PUSH_URL="http://kuma/api/push/x"
  run sh "$hooks/on-success.sh"
  [ "$status" -ne 0 ]
  ! grep -q '^wget' "$STUB_LOG"
  [[ "$output" == *"24h"* ]]
}

@test "nenhum hook imprime o ambiente" {
  run grep -wE 'env|printenv|set -x' "$hooks"/*.sh
  [ "$status" -eq 1 ]
  [ -z "$output" ]
}
