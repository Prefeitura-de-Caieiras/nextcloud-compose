# Backrest: configuração do backup

Guia do mantenedor para o Backrest da stack de operação (`compose.ops.yml`). O plano e os hooks
ficam na configuração do próprio Backrest (volume `backrest-config`, arquivo `/config/config.json`),
não no compose. Este documento é a fonte da verdade dessa configuração: ao mudar algo na interface,
atualize aqui também.

## Como as peças se encaixam

- **Backrest** (`backrest`): roda o restic. A imagem é a oficial com `docker-cli` (`backup/Dockerfile`).
- **Hooks** (`backup/hooks`): chamam `occ` e `pg_dump` nos containers `nextcloud` e
  `postgres` via `DOCKER_HOST=tcp://socket-proxy:2375`. O Backrest os lê em `/hooks`, que é
  o volume `backrest-hooks`, não um bind da pasta. A cada deploy o one-shot `hooks-sync` copia
  `backup/hooks` para esse volume. Motivo: o Portainer apaga e clona de novo a pasta da stack
  em todo deploy, e um bind direto deixaria o Backrest (que só é recriado quando muda) preso à
  pasta antiga, vazia. O backup de 2026-12-07 falhou assim (ver [portainer.md](portainer.md) §5).
- **socket-proxy** (`wollomatic/socket-proxy`): só aceita conexões dos containers `backrest`,
  `certbot` e `post-deploy`, e só libera:
  - `exec` em `nextcloud` e `postgres`;
  - restart do `coturn` (hook de deploy do certbot);
  - restart de `nginx`, `certbot`, `coturn` e `janus` (one-shot `post-deploy`, a cada deploy);
  - `_ping`, `version` e a leitura (`GET .../json`) de `nextcloud`, `postgres` e dos execs.

  Todo o resto (criar container, imagens, volumes, outros containers) recebe 403. Se um hook
  novo precisar de outro endpoint, a allowlist em `compose.ops.yml` tem de mudar junto.
- **Uptime Kuma** recebe o push de "backup ok" e alerta se ele faltar por mais de 26h.

O que entra no snapshot:

| Caminho no Backrest | Origem |
|---|---|
| `/source/data` | `/mnt/nextcloud` (dados dos usuários), somente leitura |
| `/source/config` | volume `nextcloud_config`, somente leitura |
| `/source/dumps` | volume `backrest-dumps` (o `nextcloud.dump` gerado pelo `pre-backup.sh`) |

O repositório restic fica em `/repo` (`/mnt/backup/backup_incremental`, share SMB/CIFS do QNAP). As restaurações vão
para `/restores` (`/mnt/backup/restores`), que o Nextcloud enxerga, somente leitura, em `/mnt/restores`.

## Variáveis da stack (Portainer)

| Variável | Obrigatória | Uso |
|---|---|---|
| `LAN_IP` | sim | portas 9898 (Backrest) e 3001 (Uptime Kuma) só na LAN |
| `DOCKER_GID` | sim | GID do dono do `/var/run/docker.sock` (`stat -c %g /var/run/docker.sock`) |
| `POSTGRES_USER`, `POSTGRES_DB` | sim | as mesmas da stack principal (`pg_dump`) |
| `KUMA_PUSH_URL` | **sim, em produção** | push monitor do Uptime Kuma; é ele que dispara o alerta de 26h sem backup |
| `PORTAINER_WEBHOOKS` | não | webhooks das stacks a reaplicar após o backup, separados por espaço: **`nextcloud` primeiro, `ops` por último** ([portainer.md](portainer.md) §5.3) |

As URLs de `KUMA_PUSH_URL` e `PORTAINER_WEBHOOKS` contêm token: são segredos. Os hooks só
registram o host delas. `KUMA_PUSH_URL` é obrigatória: o `compose.ops.yml` recusa subir sem ela (`:?`). O `on-success.sh` ainda
pula o push se ela estiver vazia, como defesa extra.

## Primeira subida: autenticação ANTES de a interface ficar acessível

Sem usuário configurado, o Backrest sobe **sem autenticação**: a API responde a qualquer um na
LAN, inclusive para criar hooks, que são comandos arbitrários. Testado: `GetConfig` responde 200
sem login. Então crie o `config.json` com o usuário **antes** do primeiro `up` da stack:

1. Gere o hash bcrypt da senha e codifique em base64 (o campo `passwordBcrypt` é o base64 do hash):

   ```sh
   htpasswd -nbBC 10 admin 'SENHA-FORTE' | cut -d: -f2 | tr -d '\n' | base64 -w0
   ```

2. Escreva o `config.json` no volume `backrest-config`. O nome do volume tem o prefixo da stack
   no Portainer, ex.: `ops_backrest-config`. Use o exemplo abaixo, com `auth` preenchido e o
   repositório e o plano ainda sem senha, se preferir cadastrá-los pela interface:

   ```sh
   docker run --rm -i -v ops_backrest-config:/config alpine:3 sh -c 'cat > /config/config.json' < config.json
   ```

3. Só então suba a stack. Confira que a interface pede login.

A senha do Backrest e a do restic ficam no cofre de segredos, nunca no Git.

## Repositório

- **Tipo:** repositório local, URI `/repo`. É o repositório restic existente: **não** use
  `autoInitialize`.
- **GUID:** obrigatório quando não se usa `autoInitialize`; sem ele o Backrest não carrega a
  configuração e reinicia em loop (`guid is required`). É o campo `"id"` de
  `restic -r /mnt/backup/backup_incremental cat config` (não é segredo).
- **Senha:** a do restic, já trocada com `restic key add`/`key remove` (spec §9.4).
- **Prune:** semanal, domingo 05:00 (`0 5 * * 0`), `maxUnusedPercent` 10.
- **Check:** semanal, domingo 06:00 (`0 6 * * 0`), com leitura de dados: `readDataSubsetPercent: 2.5`
  (amostra sorteada de 2,5% dos dados por semana, cerca de 10% por mês). É automático (decisão R13):
  nenhuma etapa manual mensal.

## Plano `nextcloud`

- **Caminhos:** `/source/data`, `/source/config`, `/source/dumps`.
- **Agenda:** diária à 01:00, horário local (`0 1 * * *`, `CLOCK_LOCAL`; o container usa
  `TZ=America/Sao_Paulo`).
- **Retenção:** por tempo, 7 diários, 4 semanais e 12 mensais.
- **Primeiro snapshot completo** (~1 TB): rodar manualmente num fim de semana.

### Hooks (a ordem importa: cadastre nesta ordem)

| # | Condições | Ação | Em caso de erro |
|---|---|---|---|
| 0 | `CONDITION_SNAPSHOT_START` | `/hooks/pre-backup.sh` | `ON_ERROR_CANCEL` |
| 1 | `CONDITION_SNAPSHOT_END`, `CONDITION_SNAPSHOT_ERROR` | `/hooks/post-backup.sh` | `ON_ERROR_FATAL` |
| 2 | `CONDITION_SNAPSHOT_SUCCESS` | `/hooks/on-success.sh` | `ON_ERROR_FATAL` |
| 3 | `CONDITION_ANY_ERROR` | notificação da equipe (ex.: Shoutrrr/e-mail) | — |

- **0, `pre-backup.sh`:** liga a manutenção e grava `/dumps/nextcloud.dump` (`pg_dump -Fc`, em
  `.tmp` e renomeado no fim). Em qualquer falha, apaga o dump, desliga a manutenção e sai com
  erro. `ON_ERROR_CANCEL` é obrigatório: sem ele, o snapshot rodaria sem o banco.
- **1, `post-backup.sh`:** desliga a manutenção. É idempotente e roda com sucesso ou falha.
  Só falha se não conseguir desligar; aí o `ON_ERROR_FATAL` marca o backup como falho e o hook 3 notifica.
- **2, `on-success.sh`:**
  - desliga a manutenção de novo, porque o deploy recria o container do Nextcloud e o Backrest
    decide a ordem dos hooks;
  - confere se o dump existe, é `-Fc` e tem menos de 24h;
  - faz o push do Uptime Kuma;
  - chama os webhooks do Portainer, na ordem de `PORTAINER_WEBHOOKS` (`nextcloud` primeiro, `ops` por último: quando a `ops` mudou, o redeploy recria o próprio Backrest e pode cortar o fim do log da operação), esperando até 900 s por cada um.

  Se a manutenção não desligar ou o dump não servir, **não** há push nem deploy, e o hook sai
  com erro (notificação). O Uptime Kuma também alerta quando o push não chega.
- **3, notificação:** ligada ao canal da equipe. O canal ainda está a definir (spec §11).

Comportamento verificado com o Backrest v1.14.1 real, o socket-proxy, um `postgres:18` e um
Nextcloud falso:

- **Sucesso:** a sequência foi `--on` → snapshot → `--off` (hook 1) → `--off` (hook 2) → push → webhook.
- **`pg_dump` falhando:** o hook 0 cancelou o backup (nenhum snapshot novo), o hook 1 desligou a
  manutenção, o hook 2 não rodou e `/dumps` ficou vazio.

### Exemplo de `config.json`

Mesmo formato que o Backrest grava (`version` 6). Substitua os valores entre `<>`. Não versione
o arquivo preenchido: ele contém a senha do restic e o hash da senha do Backrest.

```json
{
  "modno": 1,
  "version": 6,
  "instance": "nextcloud-caieiras",
  "auth": {
    "disabled": false,
    "users": [{"name": "admin", "passwordBcrypt": "<base64 do hash bcrypt>"}]
  },
  "repos": [
    {
      "id": "restic-qnap",
      "uri": "/repo",
      "guid": "<id do repositório: campo \"id\" de restic cat config>",
      "password": "<senha do restic>",
      "prunePolicy": {
        "schedule": {"cron": "0 5 * * 0", "clock": "CLOCK_LOCAL"},
        "maxUnusedPercent": 10
      },
      "checkPolicy": {
        "schedule": {"cron": "0 6 * * 0", "clock": "CLOCK_LOCAL"},
        "readDataSubsetPercent": 2.5
      }
    }
  ],
  "plans": [
    {
      "id": "nextcloud",
      "repo": "restic-qnap",
      "paths": ["/source/data", "/source/config", "/source/dumps"],
      "schedule": {"cron": "0 1 * * *", "clock": "CLOCK_LOCAL"},
      "retention": {"policyTimeBucketed": {"daily": 7, "weekly": 4, "monthly": 12}},
      "hooks": [
        {
          "conditions": ["CONDITION_SNAPSHOT_START"],
          "onError": "ON_ERROR_CANCEL",
          "actionCommand": {"command": "/hooks/pre-backup.sh"}
        },
        {
          "conditions": ["CONDITION_SNAPSHOT_END", "CONDITION_SNAPSHOT_ERROR"],
          "onError": "ON_ERROR_FATAL",
          "actionCommand": {"command": "/hooks/post-backup.sh"}
        },
        {
          "conditions": ["CONDITION_SNAPSHOT_SUCCESS"],
          "onError": "ON_ERROR_FATAL",
          "actionCommand": {"command": "/hooks/on-success.sh"}
        },
        {
          "conditions": ["CONDITION_ANY_ERROR"],
          "actionShoutrrr": {
            "shoutrrrUrl": "<URL Shoutrrr do canal da equipe, ex.: smtp://...>",
            "template": "Backrest: {{ .Summary }}"
          }
        }
      ]
    },
    {
      "id": "desligar-manutencao",
      "repo": "restic-qnap",
      "paths": ["/hooks"],
      "retention": {"policyKeepLastN": 1},
      "hooks": [
        {
          "conditions": ["CONDITION_SNAPSHOT_START"],
          "onError": "ON_ERROR_CANCEL",
          "actionCommand": {"command": "/hooks/post-backup.sh"}
        }
      ]
    }
  ]
}
```

## Plano `desligar-manutencao` (para a equipe de TI)

Existe para a equipe desligar uma manutenção presa **sem terminal** (runbook `desligar-manutencao.md`).
Não use o plano `nextcloud` para isso: o `on-success.sh` dele chamaria os webhooks e causaria um deploy em horário de expediente (spec D7).

- **Sem agenda** (só manual); **caminho:** `/hooks` (existe no container, somente leitura, minúsculo).
- **Retenção:** manter só o último (`policyKeepLastN: 1`).
- **Único hook:** `CONDITION_SNAPSHOT_START` → `/hooks/post-backup.sh` (desliga a manutenção, idempotente). **Sem** `on-success.sh`, sem push, sem webhooks.

## Uptime Kuma

- **Push monitor `backup-diario`:** intervalo de heartbeat de 26h (93600 s). A URL de push gerada
  vai em `KUMA_PUSH_URL`, com o nome do container: `http://uptime-kuma:3001/api/push/<token>?status=up`.
- **Recomendado:** um monitor HTTP com palavra-chave em `status.php` do Nextcloud, esperando
  `"maintenance":false`. Ele alerta se a manutenção ficar presa por qualquer motivo, por exemplo
  se o container do Backrest morrer no meio do backup.
