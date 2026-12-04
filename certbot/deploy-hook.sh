#!/bin/sh
# Hook de deploy do certbot: reinicia o coturn (ele lê a chave TLS só ao iniciar)
# pela API do docker-socket-proxy (rede ops-internal). Roda na imagem Alpine (wget BusyBox).
set -eu

url="http://socket-proxy:2375/containers/coturn/restart"

if ! wget -q -O /dev/null --post-data='' "$url"; then
  echo "deploy-hook: restart coturn falhou" >&2
  exit 1
fi
echo "deploy-hook: coturn reiniciado"
