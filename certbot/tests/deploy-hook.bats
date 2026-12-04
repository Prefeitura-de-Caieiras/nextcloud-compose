#!/usr/bin/env bats
# Testa certbot/deploy-hook.sh com um wget falso na frente do PATH.

setup() {
  hook="$BATS_TEST_DIRNAME/../deploy-hook.sh"
  bin=$(mktemp -d)
  export CALLS="$bin/calls"
  export PATH="$bin:$PATH"
}

teardown() {
  rm -rf "${bin:?}"
}

fake_wget() { # $1 = status de saída
  printf '#!/bin/sh\necho "$@" >> "%s"\nexit %s\n' "$CALLS" "$1" >"$bin/wget"
  chmod +x "$bin/wget"
}

@test "deploy-hook reinicia coturn" {
  fake_wget 0
  run sh "$hook"
  [ "$status" -eq 0 ]
  grep -q -- '--post-data' "$CALLS"
  grep -qF 'http://socket-proxy:2375/containers/coturn/restart' "$CALLS"
}

@test "deploy-hook falha visível" {
  fake_wget 1
  run sh "$hook"
  [ "$status" -ne 0 ]
  [[ "$output" == *"deploy-hook: restart coturn falhou"* ]]
}
