# Arquitetura

Fonte da verdade: `compose.yml`, `compose.ops.yml` e `ops/portainer/compose.yml`. Projeto completo em `docs/superpowers/specs/`.

## Stacks

| Stack | Arquivo | Conteúdo |
|---|---|---|
| (fora do Portainer) | `ops/portainer/compose.yml` | Portainer BE, aplicado à mão |
| `ops` | `compose.ops.yml` | socket-proxy, Backrest, Uptime Kuma; **cria** as redes `proxy` e `ops-internal` |
| `nextcloud` | `compose.yml` | nginx, certbot, Nextcloud, cron, Postgres, Redis, Collabora, Whiteboard, nats, janus, signaling, coturn |

Ordem: **`ops` antes de `nextcloud`**. A `ops` não pode ser removida com a `nextcloud` no ar (as redes são externas para ela).

## Portas

| Porta | Destino | Exposição |
|---|---|---|
| 80, 443 | nginx | pública |
| 3478 tcp+udp, 5349 tcp | coturn (TURN/TURNS) | pública |
| 49160-49200 udp | coturn (relay) | pública |
| 20000-20499 udp | Janus (mídia) | pública |
| 9443, 9898, 3001 | Portainer, Backrest, Uptime Kuma | só `<IP_DO_SERVIDOR>` (LAN) |

Nenhum outro serviço publica porta. Com NAT 1:1, toda porta publicada no host fica exposta à internet: confira com scan externo após mudar o compose.

## Talk (videochamadas)

Componentes separados: **signaling** (`/standalone-signaling/` no vhost do Nextcloud), **NATS** (rede interna), **Janus** (SFU, imagem construída no CI por `janus-image.yml`) e **coturn**.
O coturn anuncia só `external-ip=177.222.28.173`. Portanto, clientes da LAN e o signaling acessam o IP público: **hairpin NAT (ou DNS split) precisa funcionar**.
Pelo mesmo motivo, `NEXTCLOUD_URL` do Whiteboard e `OVERWRITECLIURL` do Nextcloud são a URL pública HTTPS.
O relay do coturn bloqueia faixas privadas, reservadas e multicast (`denied-peer-ip`) e não faz alocações TCP (`no-tcp-relay`). O IP público fica liberado para o relay UDP, porque a mídia do Janus só é anunciada nele.

## Acesso ao Docker

Backrest e certbot não montam o `docker.sock`. Falam com o `wollomatic/socket-proxy`, com allowlist por caminho: `exec` só em `nextcloud` e `postgres`; `restart` só do `coturn`. O resto recebe 403. O Portainer, sim, monta o socket (LAN, usuários nominais, 2FA do admin).

## Backup e deploy

- 01:00: Backrest roda o plano `nextcloud`: `pre-backup.sh` liga a manutenção e grava o dump (`pg_dump -Fc`); snapshot de `/source/data`, `/source/config`, `/source/dumps`; `post-backup.sh` desliga a manutenção.
- `on-success.sh` (só após sucesso): desliga a manutenção, valida o dump (formato, até 24h), faz o push do Kuma e **chama os webhooks do Portainer**. Esse é o único caminho de deploy (polling desligado), por isso deploys acontecem logo após o backup noturno.
- Retenção 7 diários, 4 semanais, 12 mensais. Prune semanal; `check` semanal com leitura de 2,5% dos dados (cerca de 10% por mês). Detalhes: [backrest.md](backrest.md).
- Não existe mais backup `tar.gz`: cada snapshot do restic é completo.
- Destino único: NAS QNAP, mesmo prédio. Defesas: snapshots do QNAP e `check` periódico.

## Monitoramento

Uptime Kuma: HTTPS `status.php` com `"maintenance":false`, Collabora `/hosting/discovery`, signaling, LDAP do AD, coturn, push `backup-diario` (26h, `KUMA_PUSH_URL` obrigatória em produção).

## Atualizações e segurança

- Renovate: patches dos serviços de apoio com automerge; Nextcloud, Postgres e Janus sempre manuais; major do Postgres desligado ([upgrade-postgres.md](upgrade-postgres.md)).
- CI: `lint`, `compose`, `nginx`, `smoke`, `gitleaks`, `trivy`. Exceções do Trivy em `.trivyignore.yaml`, com prazo (ver [upgrade-nextcloud.md](upgrade-nextcloud.md)).
- Segredos só nas variáveis das stacks no Portainer ([segredos.md](segredos.md)).

## Riscos conhecidos

- **Sem cópia externa:** incêndio ou roubo perdem produção e backup. Mitigação: snapshots do QNAP e, opcional, HD rotacionado para fora do prédio.
- **Sem append-only:** root no servidor apaga o repositório restic; a defesa é o snapshot do QNAP.
- **Servidor único** e **mantenedor único**.
- **Dependência do AD:** AD fora do ar = ninguém entra (monitorado).
- **Operator vê segredos** (ver [segredos.md](segredos.md)).
- **Repositório público:** sem IPs internos, segredos ou nomes de usuários.
