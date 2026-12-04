#!/bin/sh
# Renderiza o turnserver.conf a partir do template (substitui só ${TALK_TURN_SECRET})
# num tmpfs e inicia o coturn. Roda como root apenas para ler a chave TLS do certbot;
# o turnserver troca para nobody (proc-user) depois de carregar config e certificados.
set -eu

: "${TALK_TURN_SECRET:?defina TALK_TURN_SECRET}"

template=/opt/coturn/turnserver.conf.template
conf=/tmp/turnserver.conf

umask 077
# awk com index/substr (e não gsub) para que caracteres do segredo, como & e \,
# sejam copiados literalmente.
awk -v key='${TALK_TURN_SECRET}' '{
  out = ""
  line = $0
  while ((i = index(line, key)) > 0) {
    out = out substr(line, 1, i - 1) ENVIRON["TALK_TURN_SECRET"]
    line = substr(line, i + length(key))
  }
  print out line
}' "$template" >"$conf"

exec turnserver -c "$conf"
