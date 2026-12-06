# Segredos

> **Sem a senha do restic, nenhum backup pode ser restaurado.** Guarde-a no cofre, em 2 cópias.

## Onde ficam

- **Cofre:** Bitwarden, numa **organização/coleção compartilhada** com a TI (não só no cofre pessoal do mantenedor), mais um **export criptografado** guardado em local separado.
- **Produção:** variáveis das stacks no Portainer (somente o admin edita). Nunca no Git, nunca em log. O `.env.example` só lista nomes.
- **Backrest:** a senha do restic fica no `config.json` do volume `backrest-config`.

## Lista (rotação: somente mantenedor)

| Segredo | Onde vive | Como rotacionar |
|---|---|---|
| Senha do restic | cofre; repositório no NAS; `config.json` do Backrest | `restic key add`, trocar no Backrest, `restic key remove <antigo>` |
| Senha do Backrest | cofre; `config.json` | gerar novo bcrypt (ver [backrest.md](backrest.md)) |
| `POSTGRES_PASSWORD` | stack `nextcloud` | `ALTER USER` no Postgres, variável, `dbpassword` no `config.php`, reaplicar |
| `REDIS_PASSWORD` | stack `nextcloud` | trocar a variável e reaplicar (redis, Nextcloud e cron são recriados juntos; usuários logados precisam entrar de novo) |
| `COLLABORA_PASSWORD` | stack `nextcloud` | trocar a variável e reaplicar |
| `WHITEBOARD_JWT_SECRET_KEY` | stack `nextcloud` | trocar a variável e atualizar no app Whiteboard do Nextcloud |
| `TALK_TURN_SECRET` | stack `nextcloud` | trocar a variável e rodar `occ talk:turn` com o novo segredo |
| `TALK_SIGNALING_SECRET` | stack `nextcloud` | trocar a variável e atualizar o signaling nas configurações do Talk |
| `TALK_HASHKEY`, `TALK_BLOCKKEY`, `TALK_INTERNAL_SECRET` | stack `nextcloud` | trocar a variável e reaplicar (sessões de chamada em andamento caem) |
| `PORTAINER_WEBHOOKS` | stack `ops` | recriar o webhook na stack (nova URL) e atualizar a variável |
| `KUMA_PUSH_URL` | stack `ops` | gerar novo token no push monitor e atualizar a variável |
| Admin e senhas do Portainer; licença BE | cofre | trocar pela interface |

Gerar valores: `openssl rand -hex 16`. Depois de editar variáveis, aplicar com **Update the stack**.

## Quem vê o quê

O papel **Operator** (time `TI`) não edita variáveis, mas **vê o ambiente dos containers** (console e Inspect): senhas, segredos do Talk e as URLs de webhook (com token). Risco aceito (decisão R16), portanto:

- membros do time `TI` precisam ser pessoas de confiança, com usuário nominal;
- **quando alguém sair do time, rotacione todos os segredos da lista acima** e remova o usuário do Portainer.
