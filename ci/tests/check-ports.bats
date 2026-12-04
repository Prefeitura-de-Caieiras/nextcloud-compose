#!/usr/bin/env bats

setup() {
  cd "$BATS_TEST_DIRNAME/../.."
}

@test "check-ports aceita as portas públicas permitidas" {
  run ci/check-ports.sh compose.yml
  [ "$status" -eq 0 ]
}

@test "check-ports rejeita porta fora da allowlist" {
  run ci/check-ports.sh ci/fixtures/bad-port.compose.yml
  [ "$status" -eq 1 ]
  [[ "$output" == *postgres* ]]
  [[ "$output" == *5432* ]]
}

@test "check-ports aceita porta presa a LAN_IP" {
  run ci/check-ports.sh ci/fixtures/lan-port.compose.yml
  [ "$status" -eq 0 ]
}

@test "check-ports rejeita faixa que ultrapassa a allowlist" {
  run ci/check-ports.sh ci/fixtures/bad-range.compose.yml
  [ "$status" -eq 1 ]
  [[ "$output" == *49201* ]]
}

@test "check-ports aceita compose.ops.yml (portas presas a LAN_IP)" {
  run ci/check-ports.sh compose.ops.yml
  [ "$status" -eq 0 ]
}
