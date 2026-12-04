# nextcloud-compose Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Repositório `nextcloud-compose` que declara a stack Nextcloud da Prefeitura de Caieiras (com Talk HPB, backups via Backrest, monitoramento e GitOps pelo Portainer BE), validado por CI no GitHub, e a migração da produção atual para ele.

**Architecture:** Duas stacks Compose aplicadas pelo Portainer BE a partir da `main`: `nextcloud` (app e dependências) e `ops` (Backrest, Uptime Kuma, socket-proxy). O próprio Portainer fica num compose de bootstrap aplicado à mão. O deploy é disparado pelo Backrest, por webhook, **somente após o backup noturno bem-sucedido**, o que resolve ao mesmo tempo o backup pré-deploy e a janela fora do expediente. O CI valida cada PR: estático, segurança e homologação efêmera.

**Tech Stack:**
- Docker Compose v2, nginx, certbot;
- Nextcloud (apache), Postgres 18, Redis 8;
- Collabora CODE, Whiteboard;
- Talk HPB em componentes separados: `strukturag/nextcloud-spreed-signaling`, `nats`, `coturn/coturn` e Janus (imagem própria);
- Portainer BE, Backrest (restic), Uptime Kuma, `tecnativa/docker-socket-proxy`;
- GitHub Actions, Renovate (GitHub App), Trivy, gitleaks, shellcheck, bats.

**Spec:** `docs/superpowers/specs/2026-12-03-nextcloud-compose-design.md`

## Decisões de construção (itens do §11 do spec)

| Item | Decisão |
|---|---|
| Backup antes do deploy + janela | Stacks Git do Portainer com **auto-update por webhook, sem polling**. O hook de sucesso do backup noturno do Backrest chama os webhooks. Sem backup bem-sucedido não há deploy, e o deploy só ocorre de madrugada. |
| Cron do Nextcloud | Serviço `cron` com a mesma imagem do Nextcloud e `entrypoint: /cron.sh` (padrão oficial). O ofelia sai, junto com o acesso dele ao socket. |
| Talk HPB | **Componentes separados**, não `aio-talk`: o mantenedor relatou limites de usuários na família AIO (não confirmados oficialmente para o `aio-talk`), então ela foi evitada. Imagens: `strukturag/nextcloud-spreed-signaling` e `nats` (oficiais); `coturn/coturn` (oficial); Janus construído pelo CI a partir de `docker/janus/Dockerfile` do repo `strukturag/nextcloud-spreed-signaling` e publicado no GHCR. Signaling em `/standalone-signaling/` no vhost do Nextcloud. Portas públicas: 3478 TCP/UDP, 5349 TCP e relay UDP 49160–49200 (coturn), e a faixa UDP de mídia do Janus 20000–20100. |
| certbot | Container `certbot` com `renew` a cada 12h (webroot). O nginx recarrega sozinho a cada 6h. O `deploy-hook` reinicia o `coturn` via socket-proxy. Reaproveita o `/etc/letsencrypt` do host e desativa o timer do certbot do host. |
| Acesso dos hooks ao Docker | `docker-socket-proxy`, só na rede `ops-internal`, com `CONTAINERS=1 EXEC=1 POST=1` e o restante negado. O Backrest usa uma imagem própria (`FROM garethgeorge/backrest` + `docker-cli`), publicada no GHCR pelo CI. |
| Restauração pela equipe | O Backrest restaura em `/mnt/backup/restores`, montado no Nextcloud como **armazenamento externo local, somente para o grupo `TI`**. A equipe entrega o arquivo ao usuário pela interface web. |
| Notificação | E-mail SMTP no Backrest e no Uptime Kuma. Credenciais via UI e variáveis; nada no Git. |
| Cofre de segredos | Banco KeePassXC com duas cópias: a do mantenedor e uma lacrada com a chefia de TI. Documentado em `docs/segredos.md`. |
| pgAdmin | Removido. Usar o console do Portainer com `psql` quando necessário. |
| Versões | **Tags literais no compose** (não em `.env`), para o Renovate detectar. Versões são configuração (D3). |

## Global Constraints

- Nenhum segredo, IP interno ou nome de usuário no Git. Exceção: o IP público e os domínios, que já são públicos. O IP da LAN entra como `${LAN_IP}`.
- Portas publicadas no host em todas as interfaces: `80`, `443`, `3478/tcp+udp`, `5349/tcp`, `49160-49200/udp` (relay do coturn) e `20000-20100/udp` (mídia do Janus). Qualquer outra **somente** com `host_ip: ${LAN_IP}`.
- Toda imagem com tag fixa. Proibido `latest`, `stable` ou ausência de tag.
- Nextcloud e Postgres nunca com automerge. Patches dos serviços de apoio podem ter automerge.
- Imagens: Nextcloud `*-apache`, Postgres `18`, Redis `8`.
- Domínios: `nextcloud.caieiras.sp.gov.br` e `collabora.caieiras.sp.gov.br`. NAT: `177.222.28.173` → `<IP_DO_SERVIDOR>`.
- Dados: `/mnt/nextcloud`. Repositório restic existente: `/mnt/backup/restic`. Volumes existentes externos: `nextcloud_config` e `nextcloud_database` (confirmar na Task 10).
- Retenção: 7 diários, 4 semanais e 12 mensais. `check` semanal; `--read-data-subset=10%` mensal.
- Um backup sem sucesso por mais de 26h dispara alerta. Espaço livre no NAS abaixo de 20% dispara alerta.
- Documentação para a equipe em **português**, sem pressupor terminal.

## Review Focus

1. **Falha no meio do backup deixa o Nextcloud em manutenção.** O esperado é que a manutenção seja sempre desligada (teste `post-hook desliga manutenção mesmo após falha` na Task 6).
2. **`pg_dump` falha ou gera um arquivo vazio e o backup segue como "ok".** O esperado é abortar antes do snapshot (teste `pre-hook aborta com dump vazio` na Task 6).
3. **Backup falhou, mas o deploy dispara.** O esperado é que o webhook só seja chamado no hook de sucesso (teste `deploy não dispara sem sucesso` na Task 6).
4. **Alguém adiciona `ports: - "5432:5432"` num PR.** O esperado é o CI reprovar (teste `check-ports rejeita porta fora da allowlist` na Task 2).
5. **Um segredo é commitado no repositório público.** O esperado é o CI reprovar (gitleaks na Task 8, com teste de fixture).

---

### Task 1: Fechar as portas expostas na produção atual (repo antigo, urgente)

**Files:**
- Modify: `/home/dio/repos/nextcloud/compose.yml` (remover `ports:` de `postgres`, `pgadmin`, `nextcloud`, `collabora` e `whiteboard`)

- [ ] **Step 1: Medir a exposição real.** A partir de uma rede externa (4G):
  - Run: `nmap -Pn -p 22,80,443,3002,5432,8080,8090,9980 177.222.28.173`
  - Registrar o resultado no PR.
- [ ] **Step 2: Remover os blocos `ports:`** dos cinco serviços.
  - O nginx já alcança esses serviços pela rede `proxy`.
  - Antes, conferir que `proxy/templates/*.conf.template` usam `http://nextcloud:80`, `collabora:9980` e `whiteboard:3002` (nomes internos, não portas do host).
  - Corrigir `OVERWRITECLIURL` para `https://nextcloud.caieiras.sp.gov.br`, já que a 8080 deixa de existir. O cron e o Whiteboard dependem dele.
- [ ] **Step 3: Aplicar no servidor.**
  - Run: `docker compose up -d`
  - Expected: `https://nextcloud.caieiras.sp.gov.br/status.php` retorna `"installed":true`; Collabora e Whiteboard abrem um documento.
- [ ] **Step 4: Reexecutar o nmap do Step 1.**
  - Expected: só `80` e `443` como `open`, mais `22` se for intencional (avaliar).
- [ ] **Step 5: Commit e PR no repo antigo.** `fix: remove portas publicadas fora do nginx`

---

### Task 2: Esqueleto do repo, stack principal e validação estática no CI

**Files:**
- Create: `.gitignore`, `README.md`, `.env.example`, `.yamllint`
- Create: `compose.yml` (serviços `nginx`, `postgres`, `redis`, `nextcloud`, `cron`, `collabora`, `whiteboard`)
- Create: `proxy/templates/nextcloud.conf.template`, `proxy/templates/collabora.conf.template`, `proxy/snippets/*.conf` (migrados de `/home/dio/repos/nextcloud/proxy/`, sem `pgadmin.conf.template`)
- Create: `ci/check-ports.sh`, `ci/tests/check-ports.bats`, `ci/fixtures/bad-port.compose.yml`
- Create: `.github/workflows/validate.yml`

**Interfaces:**
- Produces:
  - nomes de container fixos (`container_name`): `nginx`, `postgres`, `redis`, `nextcloud`, `nextcloud-cron`, `collabora`, `whiteboard`;
  - redes `proxy` (subnet fixa `172.30.0.0/24`), `backend` e `nextcloud`;
  - volumes externos `nextcloud_config` → `/var/www/html` e `nextcloud_database` → `/var/lib/postgresql`;
  - `ci/check-ports.sh <compose-file>...`: sai com 0 se as portas estão de acordo e com 1 listando as violações. Usado pelas Tasks 3, 4, 5 e 6.

- [ ] **Step 1: `git init`, `main` como branch padrão.** Commitar o spec e o plano já existentes.
- [ ] **Step 2: Escrever os testes do check de portas** em `ci/tests/check-ports.bats`:
  - `check-ports aceita as portas públicas permitidas` → status 0 para `compose.yml`;
  - `check-ports rejeita porta fora da allowlist` → status 1 para `ci/fixtures/bad-port.compose.yml` (`postgres` com `"5432:5432"`); a saída contém `postgres` e `5432`;
  - `check-ports aceita porta presa a LAN_IP` → fixture com `"${LAN_IP}:9443:9443"` dá status 0.
- [ ] **Step 3: Rodar e ver falhar.** Run: `bats ci/tests/check-ports.bats` → Expected: FAIL (script inexistente).
- [ ] **Step 4: Implementar `ci/check-ports.sh`.**
  - Executa `LAN_IP=10.9.9.9 docker compose -f "$@" config --format json` e itera com `jq` sobre `.services[].ports[]`.
  - Permitido: `published ∈ {80,443,3478,5349}` ou dentro de `49160-49200`/`20000-20100` com qualquer `host_ip`, ou `host_ip == 10.9.9.9`. Faixas publicadas (`target` com intervalo) são checadas porta a porta.
- [ ] **Step 5: Escrever `compose.yml`.** Pontos que o implementador precisa respeitar:
  - **Tags literais:**
    - `nginx:1.27-alpine` ou a estável atual;
    - `postgres:18`;
    - `redis:8`;
    - `nextcloud:<versão exata em produção>-apache`. Usar um valor provisório e marcar `# TODO Task 10`; o Renovate atualiza;
    - `collabora/code:26.04.1.4.1`;
    - `ghcr.io/nextcloud-releases/whiteboard:<versão fixa>`.
  - **Postgres:** sem `ports`.
  - **Nextcloud:**
    - variáveis do `.env.example` atual, exceto as de pgAdmin, backup e `*_TAG`;
    - `TRUSTED_PROXIES=172.30.0.0/24`;
    - `OVERWRITEPROTOCOL=https`;
    - `OVERWRITECLIURL=https://nextcloud.caieiras.sp.gov.br`;
    - `PHP_MEMORY_LIMIT=1G`;
    - `PHP_UPLOAD_LIMIT=16G`;
    - volumes `nextcloud_config:/var/www/html`, `/mnt/nextcloud:/var/www/html/data` e `/mnt/backup/restores:/mnt/restores:ro`.
  - **`cron`:** mesma imagem, `entrypoint: /cron.sh`, mesmos volumes, `depends_on: nextcloud`.
  - **nginx:** portas `80:80` e `443:443`; recarrega a cada 6h: `command: /bin/sh -c 'while :; do sleep 6h; nginx -s reload; done & exec /docker-entrypoint.sh nginx -g "daemon off;"'`.
  - **Healthchecks:**
    - postgres: `pg_isready`;
    - redis: `redis-cli ping`;
    - nextcloud: `curl -fsS http://localhost/status.php`.
- [ ] **Step 6: `.env.example`.** Só nomes, com valor vazio ou default não secreto; um comentário por variável. Incluir `LAN_IP=`.
- [ ] **Step 7: `.github/workflows/validate.yml`** (em `pull_request` e em `push` para `main`):
  - job `lint`: `yamllint .`, `shellcheck ci/*.sh backup/hooks/*.sh` (glob tolerante a vazio), `bats ci/tests backup/tests`;
  - job `compose`: `cp .env.example .env && docker compose -f compose.yml config -q` e `ci/check-ports.sh compose.yml`;
  - job `nginx`: renderizar os templates com `envsubst` usando os valores de `.env.example` e rodar `nginx -t` num container `nginx:<mesma tag>` com certificados autoassinados gerados em `/etc/letsencrypt/live/<dominio>/`.
- [ ] **Step 8: Rodar localmente.**
  - Run: `bats ci/tests && docker compose config -q && ci/check-ports.sh compose.yml`
  - Expected: tudo PASS, sem saída de erro.
- [ ] **Step 9: Commit.** `feat: stack principal e validação estática`

---

### Task 3: Homologação efêmera no CI

**Files:**
- Create: `compose.ci.yml` (override: troca volumes externos e bind mounts de `/mnt` por volumes locais; certificados autoassinados)
- Create: `ci/gen-certs.sh`, `ci/smoke.sh`
- Modify: `.github/workflows/validate.yml` (job `smoke`, depende de `compose`)

**Interfaces:**
- Consumes: os nomes de container e serviços da Task 2.
- Produces: `ci/smoke.sh`, que sai com 0 quando todos os checks passam e imprime `FAIL: <check>` no primeiro que falhar. A Task 4 acrescenta checks.

- [ ] **Step 1: Escrever `ci/smoke.sh`** com os checks, todos via nginx usando `curl --resolve nextcloud.caieiras.sp.gov.br:443:127.0.0.1 -k`:
  - `status.php` retorna `"installed":true`;
  - `PROPFIND /remote.php/dav/files/ci-admin/` com `ci-admin:<senha gerada>` retorna `207`;
  - `/hosting/discovery` contém `<wopi-discovery`.
  - Tentar até 5 minutos antes de falhar.
- [ ] **Step 2: Rodar contra uma stack sem instalar e ver falhar.**
  - Run: `docker compose -f compose.yml -f compose.ci.yml up -d && ci/smoke.sh`
  - Expected: `FAIL: status.php installed`.
- [ ] **Step 3: Instalação automática no override.**
  - Em `compose.ci.yml`, definir `NEXTCLOUD_ADMIN_USER=ci-admin` e `NEXTCLOUD_ADMIN_PASSWORD` (gerada no job), além de `NEXTCLOUD_TRUSTED_DOMAINS`.
  - `ci/gen-certs.sh` gera certificados autoassinados para os dois domínios.
- [ ] **Step 4: Rodar e ver passar.** Run: o comando do Step 2. Expected: `ok` nos 3 checks.
- [ ] **Step 5: Job `smoke` no workflow.** Ao falhar, coletar `docker compose logs`. Sempre rodar `docker compose down -v`.
- [ ] **Step 6: Commit.** `feat: homologação efêmera no CI`

---

### Task 4: Talk High-Performance Backend (componentes separados)

**Files:**
- Modify: `compose.yml` (serviços `signaling`, `nats`, `janus` e `coturn`), `.env.example`, `proxy/templates/nextcloud.conf.template`, `ci/smoke.sh`, `compose.ci.yml`
- Create: `talk/signaling/server.conf.template` (ou configuração por env, se a imagem suportar), `talk/coturn/turnserver.conf.template`, `talk/janus/` (configs mínimas)
- Create: `.github/workflows/janus-image.yml` (build de `docker/janus/Dockerfile` do repo `strukturag/nextcloud-spreed-signaling` numa tag fixa → `ghcr.io/<org>/janus:<versão>`)

**Interfaces:**
- Produces:
  - containers `signaling`, `nats`, `janus` e `coturn`;
  - variáveis `TALK_TURN_SECRET`, `TALK_SIGNALING_SECRET` (segredo do backend Nextcloud), `TALK_HASHKEY`, `TALK_BLOCKKEY` e `TALK_INTERNAL_SECRET`;
  - rota nginx `/standalone-signaling/` → `http://signaling:8080/`.

- [ ] **Step 1: Check de signaling no `ci/smoke.sh`.**
  - `GET /standalone-signaling/api/v1/welcome` retorna JSON com `"nextcloud-spreed-signaling"`.
  - Run e ver falhar: Expected `FAIL: signaling welcome`.
- [ ] **Step 2: Check de coturn no `ci/smoke.sh`.**
  - O `turnserver.conf` renderizado no container `coturn` contém `denied-peer-ip=10.0.0.0-10.255.255.255`, `172.16.0.0-172.31.255.255`, `192.168.0.0-192.168.255.255`, `127.0.0.0-127.255.255.255`, além de `no-cli`, `use-auth-secret` e `external-ip=`.
  - Run e ver falhar.
- [ ] **Step 3: Serviço `nats`.** Imagem `nats:<tag fixa>-alpine`, só na rede interna `talk`.
- [ ] **Step 4: Serviço `janus`.**
  - Imagem do GHCR.
  - `network_mode: host` **não** é usado: publicar `20000-20100:20000-20100/udp` e configurar `rtp_port_range = "20000-20100"` e `nat_1_1_mapping = "177.222.28.173"`.
  - Rede `talk`. API WebSocket (8188) só interna.
- [ ] **Step 5: Serviço `signaling`.**
  - Imagem `strukturag/nextcloud-spreed-signaling:<tag fixa>`.
  - Backend único: `https://nextcloud.caieiras.sp.gov.br` com `TALK_SIGNALING_SECRET`.
  - `nats://nats:4222`, `janus ws://janus:8188`.
  - Redes `talk` e `proxy`.
- [ ] **Step 6: Serviço `coturn`.**
  - Imagem `coturn/coturn:<tag fixa>`.
  - Portas: `3478:3478/tcp`, `3478:3478/udp`, `5349:5349/tcp` e `49160-49200:49160-49200/udp`.
  - Configuração conforme spec §9.5: `static-auth-secret`, `external-ip=177.222.28.173/<IP_DO_SERVIDOR>` (o IP interno vem de `${LAN_IP}`), `denied-peer-ip` das faixas privadas, `no-cli`, `min-port=49160`, `max-port=49200`.
  - Certificados de `/etc/letsencrypt/live/nextcloud.caieiras.sp.gov.br/` (`:ro`).
  - Renderizar o template no entrypoint com `envsubst`. Os segredos nunca vão para o Git.
- [ ] **Step 7: Rota nginx com WebSocket** (`include snippets/websocket-support.conf`, `proxy_read_timeout 3600s`).
- [ ] **Step 8: Workflow `janus-image.yml`.** Constrói e publica a imagem; o Renovate acompanha a tag do repo de origem.
- [ ] **Step 9: Rodar o smoke.** Expected: PASS em todos os checks, incluindo os dois novos.
- [ ] **Step 10: `ci/check-ports.sh compose.yml`.** Expected: PASS.
- [ ] **Step 11: Commit.** `feat: Talk High-Performance Backend`

---

### Task 5: Certificados (certbot em container)

**Files:**
- Modify: `compose.yml` (serviço `certbot`; volume `acme-webroot` compartilhado com o nginx)
- Modify: `proxy/templates/*.conf.template` (bloco `server` na porta 80 com `location /.well-known/acme-challenge/ { root /var/www/acme; }` e redirect para https no restante)
- Create: `certbot/deploy-hook.sh`, `certbot/tests/deploy-hook.bats`

**Interfaces:**
- Consumes: o `socket-proxy` da Task 6, em `http://socket-proxy:2375`, na rede `ops-internal`, declarada `external` nesta stack.
- Produces: `certbot/deploy-hook.sh`, que executa `POST /containers/coturn/restart` e sai com 0. Em caso de falha, sai com status ≠ 0 e a mensagem `deploy-hook: restart coturn falhou`.

- [ ] **Step 1: Teste bats** com um `wget` falso no `PATH`:
  - `deploy-hook reinicia coturn` → o `wget` falso recebe a URL `http://socket-proxy:2375/containers/coturn/restart` com `--post-data`;
  - `deploy-hook falha visível` → com o `wget` falso saindo 1, o hook sai ≠ 0 com a mensagem esperada.
- [ ] **Step 2: Rodar e ver falhar.** Run: `bats certbot/tests` → Expected: FAIL.
- [ ] **Step 3: Implementar `certbot/deploy-hook.sh`** (POSIX `sh`, `set -eu`, BusyBox `wget`).
- [ ] **Step 4: Rodar e ver passar.**
- [ ] **Step 5: Serviço `certbot`.**
  - Imagem: `certbot/certbot:<tag fixa>`.
  - `entrypoint: /bin/sh -c 'trap exit TERM; while :; do certbot renew --webroot -w /var/www/acme --deploy-hook /hooks/deploy-hook.sh; sleep 12h & wait $!; done'`.
  - Volumes: `/etc/letsencrypt:/etc/letsencrypt` e `acme-webroot:/var/www/acme`.
  - Redes: `proxy` e `ops-internal`.
- [ ] **Step 6: CI.**
  - O job `nginx` continua passando.
  - Em `compose.ci.yml`, desativar o `certbot` (`profiles: [never]`) e criar localmente a rede `ops-internal`.
- [ ] **Step 7: Commit.** `feat: renovação de certificados em container`

---

### Task 6: Stack de operação: socket-proxy, Backrest com hooks e Uptime Kuma

**Files:**
- Create: `compose.ops.yml`
- Create: `backup/Dockerfile` (`FROM garethgeorge/backrest:<tag fixa>`; `RUN apk add --no-cache docker-cli`)
- Create: `backup/hooks/lib.sh`, `backup/hooks/pre-backup.sh`, `backup/hooks/post-backup.sh`, `backup/hooks/on-success.sh`
- Create: `backup/tests/hooks.bats`, `backup/tests/stubs/docker`, `backup/tests/stubs/wget`
- Create: `.github/workflows/backrest-image.yml` (build e push para `ghcr.io/<org>/nextcloud-backrest` quando `backup/Dockerfile` muda na `main`)

**Interfaces:**
- Consumes: os containers `nextcloud` e `postgres` (Task 2) e as variáveis `POSTGRES_USER` e `POSTGRES_DB`.
- Produces:
  - rede `ops-internal`; serviço `socket-proxy` (`tecnativa/docker-socket-proxy:<tag>`, `CONTAINERS=1 EXEC=1 POST=1`, socket montado `:ro`);
  - `pre-backup.sh`: liga a manutenção, grava `/dumps/nextcloud.dump` (`pg_dump -Fc`) e sai ≠ 0 em qualquer falha, desligando a manutenção antes de sair;
  - `post-backup.sh`: desliga a manutenção. É idempotente e roda sempre, com sucesso ou falha;
  - `on-success.sh`: faz `wget` POST em cada URL de `PORTAINER_WEBHOOKS` (separadas por espaço) e um GET em `KUMA_PUSH_URL`.
  - Variáveis de ambiente do Backrest: `DOCKER_HOST=tcp://socket-proxy:2375`, `PORTAINER_WEBHOOKS`, `KUMA_PUSH_URL`, `POSTGRES_USER`, `POSTGRES_DB`.

- [ ] **Step 1: Stubs.** O `stubs/docker` registra os argumentos em `$STUB_LOG` e simula falhas por variáveis (`STUB_FAIL_ON=pg_dump`, `STUB_EMPTY_DUMP=1`). O `stubs/wget` também registra em `$STUB_LOG`.
- [ ] **Step 2: Testes em `backup/tests/hooks.bats`:**
  - `pre-hook liga manutenção e gera dump` → o log contém `exec -u www-data nextcloud php occ maintenance:mode --on` e `pg_dump`; `/dumps/nextcloud.dump` não está vazio; status 0;
  - `pre-hook aborta com dump vazio` → com `STUB_EMPTY_DUMP=1`: status ≠ 0, o log contém `maintenance:mode --off`;
  - `pre-hook aborta se pg_dump falha` → com `STUB_FAIL_ON=pg_dump`: status ≠ 0, manutenção desligada, sem dump parcial em `/dumps` (gravar em `.tmp` e renomear);
  - `post-hook desliga manutenção mesmo após falha` → status 0 e `--off` no log, inclusive quando o `--off` anterior já rodou;
  - `deploy não dispara sem sucesso` → executar `pre` com falha seguido de `post` não gera nenhuma chamada ao `wget` no log;
  - `on-success chama todos os webhooks e o push` → com `PORTAINER_WEBHOOKS="http://a http://b"`: o log tem 2 POSTs e 1 GET em `KUMA_PUSH_URL`;
  - `nenhum hook imprime o ambiente` → `grep -E 'env|printenv|set -x' backup/hooks/*.sh` sem resultado.
- [ ] **Step 3: Rodar e ver falhar.** Run: `bats backup/tests` → Expected: FAIL.
- [ ] **Step 4: Implementar os hooks** (POSIX `sh`, `set -eu`, `trap` para desligar a manutenção no `pre-backup.sh`, mensagens de log sem valores de variáveis).
- [ ] **Step 5: Rodar e ver passar.** Run: `bats backup/tests && shellcheck backup/hooks/*.sh` → Expected: PASS.
- [ ] **Step 6: Escrever `compose.ops.yml`.**
  - **`socket-proxy`:** rede `ops-internal`, sem portas.
  - **`backrest`:**
    - imagem `ghcr.io/<org>/nextcloud-backrest:<tag>`;
    - porta `${LAN_IP}:9898:9898`;
    - volumes:
      - `/mnt/nextcloud:/source/data:ro`;
      - `nextcloud_config:/source/config:ro` (external);
      - `backrest-dumps:/dumps` (também montado como `/source/dumps`);
      - `/mnt/backup/restic:/repo`;
      - `/mnt/backup/restores:/restores`;
      - `./backup/hooks:/hooks:ro`;
      - `backrest-data:/data`, `backrest-config:/config`, `backrest-cache:/cache`;
    - redes `ops-internal` e `ops`.
  - **`uptime-kuma`:** `louislam/uptime-kuma:<tag fixa>`, porta `${LAN_IP}:3001:3001`, volume `kuma-data`, rede `ops` e a rede `proxy` (external) para checar os serviços internos.
- [ ] **Step 7: CI.**
  - Incluir `compose.ops.yml` nos jobs `compose` (`config -q`) e `check-ports`.
  - Run: `ci/check-ports.sh compose.ops.yml` → Expected: PASS (portas presas a `LAN_IP`).
- [ ] **Step 8: Workflow `backrest-image.yml`.** Usa `GITHUB_TOKEN` com `packages: write` e gera tags `sha-<curto>` e a versão do Backrest.
- [ ] **Step 9: Commit.** `feat: stack de operação e hooks de backup`

---

### Task 7: Bootstrap do Portainer BE

**Files:**
- Create: `ops/portainer/compose.yml`, `docs/portainer.md`

**Interfaces:**
- Produces:
  - Portainer em `https://${LAN_IP}:9443`;
  - stacks Git:
    - `nextcloud`: `compose.yml`, com o diretório de bind mounts relativos em `/opt/portainer/compose`;
    - `ops`: `compose.ops.yml`;
  - as duas com GitOps por **webhook** e polling desligado;
  - as URLs de webhook, que vão para `PORTAINER_WEBHOOKS` (Task 6).

- [ ] **Step 1: Escrever `ops/portainer/compose.yml`.**
  - Imagem `portainer/portainer-ee:<tag fixa>`.
  - Portas `${LAN_IP}:9443:9443`.
  - Volumes: socket do Docker, `portainer-data` e `/opt/portainer/compose:/opt/portainer/compose`.
  - Este compose **não** é gerenciado pelo Portainer: é aplicado à mão, com runbook.
- [ ] **Step 2: Validar.** Run: `docker compose -f ops/portainer/compose.yml config -q && ci/check-ports.sh ops/portainer/compose.yml` → Expected: PASS. Adicionar o arquivo aos jobs do CI.
- [ ] **Step 3: `docs/portainer.md`** (para o mantenedor):
  - instalação e licença gratuita;
  - criação das duas stacks Git com "relative path volumes";
  - variáveis de ambiente de cada stack (lista = `.env.example`);
  - habilitar webhook e copiar as URLs;
  - criar o time `TI` com o papel **Operator** no ambiente local;
  - 2FA para o admin;
  - como atualizar o próprio Portainer.
- [ ] **Step 4: Commit.** `feat: bootstrap do Portainer BE`

---

### Task 8: Renovate, Trivy e gitleaks

**Files:**
- Create: `renovate.json`, `.github/workflows/security.yml`, `.gitleaks.toml`, `ci/fixtures/leak/fake.env`

- [ ] **Step 1: Teste do gitleaks.**
  - `ci/fixtures/leak/fake.env` contém `POSTGRES_PASSWORD=Sup3rS3cr3tValue!` mais uma chave AWS de exemplo.
  - Run: `gitleaks detect --no-git --source ci/fixtures/leak` → Expected: leaks encontrados (exit 1).
  - Em seguida, `.gitleaks.toml` ignora **apenas** `ci/fixtures/leak/`.
  - Run: `gitleaks detect --no-git --source .` → Expected: exit 0.
- [ ] **Step 2: `security.yml`.**
  - Jobs `gitleaks` (repo inteiro, com histórico) e `trivy`.
  - O job `trivy` extrai as imagens com `docker compose -f compose.yml -f compose.ops.yml -f ops/portainer/compose.yml config --images`, mais a imagem do Backrest construída no job.
  - Configuração do Trivy: `trivy image --severity CRITICAL --ignore-unfixed --exit-code 1`.
  - Roda em PRs e semanalmente (`schedule`).
- [ ] **Step 3: `renovate.json`.**
  - `extends: ["config:recommended"]`, `timezone: "America/Sao_Paulo"`, `dockerfile` e `docker-compose` habilitados.
  - `packageRules`:
    - `nextcloud` e `postgres`: `automerge: false`, `labels: ["revisão-manual"]`;
    - `postgres` major: `enabled: false` (upgrade só por runbook);
    - `nextcloud` major: `separateMultipleMajor: true`;
    - patches de `nginx`, `redis`, `collabora/code`, `whiteboard`, `nextcloud-spreed-signaling`, `nats`, `coturn`, `backrest`, `uptime-kuma`, `docker-socket-proxy`, `certbot` e `portainer-ee`: `automerge: true`, `automergeType: "pr"`.
  - `platformAutomerge: true`.
- [ ] **Step 4: Validar.** Run: `npx --yes --package renovate renovate-config-validator renovate.json` → Expected: `Config validated successfully`.
- [ ] **Step 5: Commit.** `feat: atualizações automáticas e varredura de segurança`

---

### Task 9: Documentação e runbooks

**Files:**
- Create: `README.md` (reescrito): visão geral, diagrama, fluxo de mudança
- Create: `docs/arquitetura.md`, `docs/migracao.md` (roteiro da Task 10), `docs/recuperacao-desastre.md`, `docs/segredos.md`, `docs/upgrade-nextcloud.md`, `docs/upgrade-postgres.md`
- Create em `docs/runbooks/`:
  - `servico-caiu.md`
  - `usuario-nao-entra.md`
  - `videochamada.md`
  - `reiniciar-collabora-whiteboard.md`
  - `restaurar-arquivo.md`
  - `manutencao-liga-desliga.md`
  - `alerta-backup.md`
  - `pedir-mudanca.md`
  - `rollback-deploy.md`

- [ ] **Step 1: Escrever os runbooks.**
  - Formato fixo: **Quando usar**, **Antes de começar**, passos numerados apenas com cliques no Portainer, Backrest, Uptime Kuma ou Nextcloud, **Como saber que deu certo** e **Se não der certo, chame:**.
  - Placeholders `![captura](img/...)` para as capturas da Task 11.
  - Nenhum runbook da equipe pede terminal.
- [ ] **Step 2: Conferir o restaurar-arquivo.** O `restaurar-arquivo.md` precisa usar o fluxo Backrest → `/restores` → armazenamento externo "Restaurações" (grupo `TI`) → copiar para o usuário.
- [ ] **Step 3: Conferir o rollback.** O `rollback-deploy.md` (mantenedor) segue: `git revert` → PR → merge → disparar o webhook manualmente no Portainer. Na mesma noite, se houver urgência, é possível disparar logo após um backup manual no Backrest.
- [ ] **Step 4: `docs/segredos.md`.**
  - Lista de segredos, onde vivem (variáveis da stack no Portainer) e como rotacionar.
  - Cofre KeePassXC com 2 cópias.
  - Aviso em destaque: **sem a senha do restic, nenhum backup pode ser restaurado.**
- [ ] **Step 5: Verificar terminal.** Run: `grep -nE '\$ |docker |sudo ' docs/runbooks/*.md` → Expected: vazio, exceto em `rollback-deploy.md`, que é para o mantenedor.
- [ ] **Step 6: Commit.** `docs: arquitetura, migração e runbooks`

---

### Task 10: Preparação do backup e do servidor (manual, no servidor; ainda sem migração)

Executada pelo mantenedor. Registrar as saídas em `docs/migracao.md` (seção "Registro"), **sem segredos**.

- [ ] **Step 1: Montar o NFS do QNAP.**
  - Adicionar no `/etc/fstab`: `<IP_DO_NAS>:/<share> /mnt/backup nfs4 _netdev,hard 0 0`, com o share de backup exportado só para `<IP_DO_SERVIDOR>`.
  - Run: `findmnt /mnt/backup` → Expected: `nfs4`.
- [ ] **Step 2: Snapshots no QNAP.**
  - Agendar snapshots diários do volume ou da pasta de backup com retenção de 14, no Storage & Snapshots.
  - Se não houver suporte, registrar como risco no spec §9.8.
- [ ] **Step 3: Verificação completa do repositório.**
  - Run: `restic -r /mnt/backup/restic check --read-data`
  - Expected: `no errors were found`. Em fim de semana: ~1 TB.
- [ ] **Step 4: Rotação da senha do restic.**
  - Run: `restic key add`, depois `restic key list`, depois `restic key remove <id antigo>`.
  - Guardar a senha nova no KeePassXC.
  - Expected: `key list` mostra uma única chave.
- [ ] **Step 5: Coletar os fatos da produção.**
  - Run: `docker exec -u www-data nextcloud php occ status` → anotar a `versionstring`.
  - Run: `docker volume ls | grep -E 'config|database'` → anotar os nomes reais dos volumes.
  - Atualizar `compose.yml` com a tag exata do Nextcloud e os nomes de volume (PR).
- [ ] **Step 6: Logs vazados.**
  - Localizar logs do nxctl (`journalctl`, arquivos de cron, `~/*.log`) e apagá-los.
  - Rotacionar `POSTGRES_PASSWORD`: `ALTER USER` + variável + `config.php` `dbpassword`.
- [ ] **Step 7: LDAP.**
  - Run: `docker exec -u www-data nextcloud php occ ldap:show-config`
  - Se `ldapHost` não for `ldaps://` ou `ldapTLS` estiver 0, planejar a troca para LDAPS 636 com a equipe do AD e testar com `occ ldap:test-config`.

---

### Task 11: Migração (janela de fim de semana)

Segue `docs/migracao.md`. Rollback a qualquer momento: `docker compose down` da nova stack e `docker compose up -d` no diretório antigo.

- [ ] **Step 1: Backup final com a stack antiga** (manutenção ligada) e `restic snapshots` → anotar o ID.
- [ ] **Step 2: Parar a stack antiga.**
  - Run: `docker compose down` em `/home/.../nextcloud`. Sem `-v`.
  - Desativar o cron do `backup_semanal.sh` e o timer do certbot do host.
- [ ] **Step 3: Subir o Portainer** (`ops/portainer/compose.yml`) e configurar conforme `docs/portainer.md`:
  - stack `ops` primeiro;
  - depois `nextcloud`, com as variáveis da produção.
- [ ] **Step 4: Validar.**
  - `https://nextcloud.caieiras.sp.gov.br/status.php` mostra a mesma `versionstring`.
  - Login de um usuário do AD.
  - Abrir um `.docx` no Collabora e um quadro no Whiteboard.
  - `occ` sem avisos novos em "Visão geral" do admin.
- [ ] **Step 5: Talk.**
  - Run: `occ talk:signaling:add https://nextcloud.caieiras.sp.gov.br/standalone-signaling/ <SIGNALING_SECRET> --verify`
  - Run: `occ talk:turn:add turn nextcloud.caieiras.sp.gov.br:3478 udp,tcp --secret=<TURN_SECRET>`
  - Run: `occ talk:stun:add nextcloud.caieiras.sp.gov.br:3478`
  - Expected: chamada entre um celular em 4G e um PC da rede interna.
- [ ] **Step 6: Armazenamento externo "Restaurações".**
  - Local `/mnt/restores`, somente para o grupo `TI` (`occ files_external:create` + `files_external:applicable --add-group=TI`).
- [ ] **Step 7: Configurar o Backrest.**
  - Adotar o repositório `/repo` com a senha nova.
  - Plano `nextcloud-diario`:
    - origem: `/source/data`, `/source/config` e `/source/dumps`;
    - horário: 01:00;
    - retenção 7/4/12;
    - hooks: `CONDITION_SNAPSHOT_START` → `/hooks/pre-backup.sh` (cancelar em caso de erro); `CONDITION_SNAPSHOT_END` → `/hooks/post-backup.sh`; `CONDITION_SNAPSHOT_SUCCESS` → `/hooks/on-success.sh`; `CONDITION_SNAPSHOT_ERROR` → e-mail.
  - Agendar `check` semanal e prune mensal.
  - Disparar um backup manual → Expected: sucesso; manutenção desligada no fim; webhooks do Portainer chamados (ver "Activity" da stack).
- [ ] **Step 8: Configurar o Uptime Kuma.** Monitores:
  - HTTPS `status.php` com a palavra-chave `"maintenance":false`;
  - Collabora `/hosting/discovery`;
  - signaling `/standalone-signaling/api/v1/welcome`;
  - TCP `<IP_DO_AD>:636` (ou 389);
  - TCP `coturn:3478`;
  - push `backup-diário` com intervalo de 26h;
  - espaço do NAS: monitor do Backrest/API, ou alerta de capacidade do próprio QNAP para 80%.
  - Notificação por e-mail SMTP.

---

### Task 12: Pós-migração e critérios de sucesso

- [ ] **Step 1: GitHub.**
  - Repo público.
  - Proteção da `main` com os checks obrigatórios `lint`, `compose`, `nginx`, `smoke`, `gitleaks` e `trivy`, e PR obrigatório.
  - Instalar o Renovate (GitHub App).
- [ ] **Step 2: Scan externo.**
  - Run: `nmap -Pn -p- 177.222.28.173` e `nmap -sU -p 3478 177.222.28.173`
  - Expected: abertos apenas `80`, `443`, `3478` (TCP/UDP), `5349` e as faixas UDP do coturn e do Janus.
- [ ] **Step 3: Restauração ensaiada.**
  - Numa VM, restaurar o snapshot mais recente: dados, config e `pg_restore` do dump.
  - Subir a stack com `compose.yml` e fazer login com um admin local.
  - Registrar o tempo total em `docs/recuperacao-desastre.md`.
- [ ] **Step 4: Ciclo completo.**
  - Fazer merge de um PR de patch do Renovate.
  - Na manhã seguinte, a stack mostra a versão nova e o push do Kuma está verde.
- [ ] **Step 5: Teste de chamada.**
  - Reunião com 8 a 10 participantes por 15 minutos, sem quedas.
  - Depois, anunciar o recurso.
- [ ] **Step 6: Equipe de TI.**
  - Executar com a equipe 3 runbooks: restaurar arquivo, reiniciar o Collabora e ligar/desligar a manutenção.
  - Ajustar o texto e inserir as capturas.
- [ ] **Step 7: Limpeza, após 30 dias estáveis.**
  - Apagar os `tar.gz` semanais antigos do NAS.
  - Arquivar `Prefeitura-de-Caieiras/nextcloud` no GitHub.
