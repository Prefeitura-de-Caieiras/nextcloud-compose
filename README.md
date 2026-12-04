# nextcloud-compose

Nextcloud da Prefeitura de Caieiras (`https://nextcloud.caieiras.sp.gov.br`), declarado em Docker Compose
e operado por interfaces web. **A equipe de TI opera pelos painéis; a configuração muda só por PR neste repositório.**

## Visão geral

```
Internet --80/443--> nginx --> Nextcloud --> Postgres, Redis
   |                   |--> Collabora, Whiteboard, signaling (Talk)
   |--3478, 5349, UDP 49160-49200--> coturn          (TURN do Talk)
   |--UDP 20000-20499--------------> Janus           (mídia do Talk)

LAN: Portainer :9443 | Backrest :9898 | Uptime Kuma :3001
Backup: Backrest (restic) --> NAS QNAP (SMB/CIFS em /mnt/backup)
```

| Painel (só na LAN) | Para quê | Quem |
|---|---|---|
| Portainer `https://<IP_DO_SERVIDOR>:9443` | ver status e logs, reiniciar containers | TI (papel Operator) |
| Backrest `http://<IP_DO_SERVIDOR>:9898` | backup, snapshots, restaurar | TI |
| Uptime Kuma `http://<IP_DO_SERVIDOR>:3001` | monitoramento e alertas | TI |

## Fluxo de mudança

1. O Renovate abre um PR de versão, ou o mantenedor abre um PR.
2. O GitHub Actions valida: `lint`, `compose`, `nginx`, `smoke` (stack completa com dados fictícios), `gitleaks` e `trivy`.
3. Merge na `main` (PR e checks obrigatórios). Patches dos serviços de apoio entram sozinhos; Nextcloud e Postgres sempre passam pelo mantenedor.
4. **Nada é aplicado na hora.** À 01:00 o Backrest faz o backup; se ele terminar bem (manutenção desligada, dump válido), chama os webhooks do Portainer e a stack é reaplicada.
5. O Uptime Kuma confirma a saúde. Problema: [rollback](docs/runbooks/rollback-deploy.md).

## Documentação

| Para quem | Documento |
|---|---|
| Equipe de TI | [runbooks](docs/runbooks/) (abaixo) |
| Mantenedor | [arquitetura](docs/arquitetura.md), [migração](docs/migracao.md), [recuperação de desastre](docs/recuperacao-desastre.md), [segredos](docs/segredos.md), [upgrade do Nextcloud](docs/upgrade-nextcloud.md), [upgrade do Postgres](docs/upgrade-postgres.md), [Portainer](docs/portainer.md), [Backrest](docs/backrest.md) |

Runbooks (`docs/runbooks/`): [o serviço caiu](docs/runbooks/servico-caiu.md), [usuário não entra](docs/runbooks/usuario-nao-entra.md),
[videochamada](docs/runbooks/videochamada.md), [reiniciar Collabora/Whiteboard](docs/runbooks/reiniciar-collabora-whiteboard.md),
[restaurar arquivo](docs/runbooks/restaurar-arquivo.md), [desligar a manutenção](docs/runbooks/desligar-manutencao.md),
[alerta de backup](docs/runbooks/alerta-backup.md), [pedir mudança](docs/runbooks/pedir-mudanca.md), [rollback de deploy](docs/runbooks/rollback-deploy.md).

## Estrutura do repositório

- `compose.yml`: stack `nextcloud` (nginx, certbot, Nextcloud, cron, Postgres, Redis, Collabora, Whiteboard, Talk HPB, coturn).
- `compose.ops.yml`: stack `ops` (socket-proxy, Backrest, Uptime Kuma). Sobe antes da `nextcloud`.
- `ops/portainer/compose.yml`: Portainer, aplicado à mão no servidor.
- `backup/`: imagem e hooks do Backrest. `certbot/`, `talk/`, `proxy/`: configs montadas nos containers.
- `.env.example`: nomes das variáveis (sem valores). Valores reais só nas variáveis da stack no Portainer.
- `ci/`, `.github/workflows/`: validações. `renovate.json`, `.trivyignore.yaml`: atualização e segurança.
- `docs/superpowers/`: spec e plano do projeto.

## Validação local

Gera um `.env` com segredos falsos (precisa de `openssl`) e roda as mesmas checagens do CI:

    ci/fake-env.sh
    docker compose -f compose.yml config -q && ci/check-ports.sh compose.yml
    docker compose -f compose.ops.yml config -q && ci/check-ports.sh compose.ops.yml
    docker compose --env-file .env -f ops/portainer/compose.yml config -q
    bats ci/tests backup/tests certbot/tests
    ci/nginx-test.sh

O smoke test completo (stack com dados falsos) está no job `smoke` de `.github/workflows/validate.yml`.

## Domínio fixo

`DOMAIN` existe em `.env.example`, mas na prática o projeto é **fixo em `caieiras.sp.gov.br`**: vários
valores estão escritos por extenso (`OVERWRITECLIURL`, `aliasgroup1` do Collabora, URLs do Whiteboard e
do signaling em `compose.yml`, `realm`, certificados e `external-ip` em `talk/coturn/turnserver.conf.template`).
Trocar o domínio exige um PR que altere todos esses pontos (`git grep caieiras.sp.gov.br`), não só a variável.
