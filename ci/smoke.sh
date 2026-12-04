#!/usr/bin/env bash
# Smoke test da stack efêmera, sempre via nginx (443 local).
# Uso: CI_ADMIN_PASSWORD=... ci/smoke.sh   (tenta por até SMOKE_TIMEOUT s, padrão 300)
# Sai com 0 se todos os checks passam; senão imprime "FAIL: <check>" no primeiro que falhar.
set -uo pipefail

domain=${DOMAIN:-caieiras.sp.gov.br}
host="nextcloud.$domain"
admin_user=${CI_ADMIN_USER:-ci-admin}
admin_pass=${CI_ADMIN_PASSWORD:?defina CI_ADMIN_PASSWORD}
timeout=${SMOKE_TIMEOUT:-300}

req() { curl -sk --max-time 20 --resolve "$host:443:127.0.0.1" "$@"; }

check_status() { req "https://$host/status.php" | grep -q '"installed":true'; }
check_dav() {
  [ "$(req -o /dev/null -w '%{http_code}' -X PROPFIND -u "$admin_user:$admin_pass" \
    "https://$host/remote.php/dav/files/$admin_user/")" = 207 ]
}
check_discovery() { req "https://$host/hosting/discovery" | grep -q '<wopi-discovery'; }
check_signaling() {
  req "https://$host/standalone-signaling/api/v1/welcome" | grep -q '"nextcloud-spreed-signaling"'
}
# O turnserver.conf é renderizado no entrypoint do coturn; confere as travas de segurança
# sem imprimir o arquivo (ele contém o static-auth-secret).
check_coturn_conf() {
  local conf line
  conf=$(docker exec coturn cat /tmp/turnserver.conf 2>/dev/null) || return 1
  for line in \
    denied-peer-ip=10.0.0.0-10.255.255.255 \
    denied-peer-ip=172.16.0.0-172.31.255.255 \
    denied-peer-ip=192.168.0.0-192.168.255.255 \
    denied-peer-ip=127.0.0.0-127.255.255.255 \
    denied-peer-ip=198.18.0.0-198.19.255.255 \
    no-tcp-relay no-cli use-auth-secret; do
    grep -qxF "$line" <<<"$conf" || return 1
  done
  grep -q '^external-ip=' <<<"$conf"
}
# O container parte como root só para ler a chave; o turnserver tem de rodar sem root.
check_coturn_user() {
  local ids
  ids=$(docker exec coturn sh -c 'grep -E "^(Uid|Gid):" /proc/$(pidof turnserver)/status' 2>/dev/null) || return 1
  [ -n "$ids" ] && ! grep -qwE '0' <<<"$ids"
}
# TURNS (5349) serve o certificado do vhost do Nextcloud.
check_turns() {
  echo | openssl s_client -connect 127.0.0.1:5349 -servername "$host" 2>/dev/null \
    | openssl x509 -noout -subject 2>/dev/null | grep -qF "$host"
}

# Cada check: "descrição|função". Acrescente novos checks aqui.
checks=(
  "status.php installed|check_status"
  "WebDAV PROPFIND 207|check_dav"
  "Collabora discovery|check_discovery"
  "signaling welcome|check_signaling"
  "coturn turnserver.conf|check_coturn_conf"
  "coturn sem root|check_coturn_user"
  "coturn TURNS 5349|check_turns"
)

deadline=$((SECONDS + timeout))
for c in "${checks[@]}"; do
  name=${c%%|*}
  fn=${c##*|}
  until "$fn"; do
    if [ "$SECONDS" -ge "$deadline" ]; then
      echo "FAIL: $name"
      exit 1
    fi
    sleep 5
  done
  echo "ok: $name"
done
