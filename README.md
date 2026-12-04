# nextcloud-compose

Stack Docker Compose do Nextcloud da Prefeitura de Caieiras (nginx, Postgres, Redis, Nextcloud, cron, Collabora e Whiteboard).

- `compose.yml`: stack principal. Versões das imagens são literais.
- `.env.example`: nomes das variáveis (sem segredos).
- `proxy/`: templates e snippets do nginx.
- `ci/`: validações estáticas (`ci/check-ports.sh`, `ci/nginx-test.sh`) e seus testes (`ci/tests`).

Detalhes de projeto em `docs/superpowers/specs/`.

## Validação local

    cp .env.example .env
    docker compose config -q
    ci/check-ports.sh compose.yml
    bats ci/tests
    ci/nginx-test.sh
