# Backrest com o cliente docker, para os hooks (backup/hooks) chamarem occ e pg_dump
# nos containers da stack principal via socket-proxy (DOCKER_HOST).
# A tag padrão do Backrest é a variante Alpine (mesmo digest de v1.14.1-alpine).
# Publicada pelo workflow backrest-image.yml, que lê a versão desta linha FROM; ao mudar
# a tag, atualizar também a imagem do serviço backrest em compose.ops.yml.
# Os hooks não entram na imagem: são montados de ./backup/hooks.
FROM garethgeorge/backrest:v1.15.1

RUN apk upgrade --no-cache && apk add --no-cache docker-cli
