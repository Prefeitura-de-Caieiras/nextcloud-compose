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

# Cada check: "descrição|função". Acrescente novos checks aqui.
checks=(
  "status.php installed|check_status"
  "WebDAV PROPFIND 207|check_dav"
  "Collabora discovery|check_discovery"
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
