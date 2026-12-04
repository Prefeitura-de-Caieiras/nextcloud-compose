#!/bin/sh
# Gera, num diretório temporário, o fixture do teste de detecção do gitleaks.
# Os valores são falsos e aleatórios a cada execução, e montados em tempo de
# execução para que nenhum texto parecido com segredo fique no repositório
# (o push protection do GitHub bloqueia chaves com formato real, mesmo falsas).
# Uso: ci/make-leak-fixture.sh <diretório>
set -eu

dir=${1:?uso: ci/make-leak-fixture.sh <diretório>}
mkdir -p "$dir"

rand() { # rand <conjunto> <tamanho>
  LC_ALL=C tr -dc "$1" </dev/urandom | head -c "$2"
}

prefix="AK""IA"
key_id="${prefix}$(rand 'A-Z2-7' 16)"
secret="$(rand 'A-Za-z0-9' 40)"
password="$(rand 'A-Za-z0-9' 24)"

cat >"$dir/fake.env" <<FIM
# Fixture gerado pelo CI: valores falsos e aleatórios, não são segredos reais.
POSTGRES_PASSWORD=${password}
AWS_ACCESS_KEY_ID=${key_id}
aws_secret_access_key = ${secret}
FIM
