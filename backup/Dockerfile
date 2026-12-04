# Backrest com o cliente docker, para os hooks (backup/hooks) chamarem occ e pg_dump
# nos containers da stack principal via docker-socket-proxy (DOCKER_HOST).
# A tag padrão do Backrest é a variante Alpine (mesmo digest de v1.14.1-alpine).
# Publicada pelo workflow backrest-image.yml; ao mudar a tag, atualizar BACKREST_VERSION
# lá e a imagem do serviço backrest em compose.ops.yml.
FROM garethgeorge/backrest:v1.14.1

RUN apk add --no-cache docker-cli
