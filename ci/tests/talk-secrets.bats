#!/usr/bin/env bats
# Os segredos do Talk HPB são obrigatórios: com qualquer um vazio, o compose recusa a config.

secrets=(TALK_HASHKEY TALK_BLOCKKEY TALK_INTERNAL_SECRET TALK_SIGNALING_SECRET TALK_TURN_SECRET)

setup() {
  cd "$BATS_TEST_DIRNAME/../.."
  # .env completo e válido; cada teste esvazia um segredo pelo ambiente (que tem precedência).
  envfile=$(mktemp)
  ci/fake-env.sh "$envfile"
}

teardown() {
  rm -f "$envfile"
}

@test "compose aceita a config com todos os segredos do Talk definidos" {
  run docker compose --env-file "$envfile" -f compose.yml config -q
  [ "$status" -eq 0 ]
}

@test "compose recusa TALK_INTERNAL_SECRET vazio e cita a variável" {
  TALK_INTERNAL_SECRET= run docker compose --env-file "$envfile" -f compose.yml config -q
  [ "$status" -ne 0 ]
  [[ "$output" == *TALK_INTERNAL_SECRET* ]]
}

@test "compose recusa cada segredo do Talk vazio e cita a variável" {
  for s in "${secrets[@]}"; do
    run env "$s=" docker compose --env-file "$envfile" -f compose.yml config -q
    [ "$status" -ne 0 ] || { echo "aceitou $s vazio"; return 1; }
    [[ "$output" == *"$s"* ]] || { echo "erro não cita $s: $output"; return 1; }
  done
}
