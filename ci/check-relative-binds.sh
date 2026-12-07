#!/usr/bin/env bash
# Garante que todo bind de arquivo do repositório (./...) sobrevive ao deploy do Portainer.
# A cada deploy o Portainer apaga e clona de novo a pasta da stack; um container que não é
# recriado fica preso à pasta antiga, já apagada. Por isso, um serviço com bind de ./ tem
# de ser:
#   - um one-shot (restart: "no"), que o compose inicia de novo em todo `up`; ou
#   - em compose.yml, um dos serviços que o post-deploy reinicia (lista "for c in ...").
# Uso: ci/check-relative-binds.sh   (sai com != 0 e lista os serviços fora da regra)
set -euo pipefail

root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
env_file=$(mktemp)
trap 'rm -f "$env_file"' EXIT
"$root/ci/fake-env.sh" "$env_file"

restarted=$(sed -n 's/^ *for c in \(.*\); do$/\1/p' "$root/compose.yml")
if [ -z "$restarted" ]; then
  echo "check-relative-binds: lista do post-deploy (for c in ...) não encontrada em compose.yml" >&2
  exit 1
fi

fail=0
for file in compose.yml compose.ops.yml; do
  binds=$(
    docker compose --env-file "$env_file" -f "$root/$file" config --format json |
      jq -r --arg root "$root/" '.services | to_entries[]
        | select(any(.value.volumes[]?; .type == "bind" and (.source | startswith($root))))
        | [.key, (.value.restart // "")] | @tsv'
  )
  while IFS=$'\t' read -r svc restart; do
    [ -n "$svc" ] || continue
    [ "$restart" = no ] && continue
    if [ "$file" = compose.yml ]; then
      case " $restarted " in *" $svc "*) continue ;; esac
    fi
    echo "check-relative-binds: $file: '$svc' monta arquivo do repositório, mas não é one-shot" \
      "nem é reiniciado pelo post-deploy (ver comentário do post-deploy em compose.yml)" >&2
    fail=1
  done <<<"$binds"
done

if [ "$fail" -eq 0 ]; then
  echo "check-relative-binds: ok (reiniciados pelo post-deploy: $restarted)"
fi
exit "$fail"
