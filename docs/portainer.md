# Portainer BE: instalação e operação

Guia do mantenedor para o Portainer Business Edition (licença gratuita), que gerencia as duas
stacks Git do projeto:

| Stack | Arquivo no repositório | Observação |
|---|---|---|
| `ops` | `compose.ops.yml` | socket-proxy, Backrest e Uptime Kuma. Define a rede `ops-internal`. |
| `nextcloud` | `compose.yml` | Nextcloud, Postgres, nginx, Talk, Collabora, certbot. |

O próprio Portainer **não** é uma stack gerenciada por ele: é o `ops/portainer/compose.yml`,
aplicado à mão no host.

Princípios (spec D3, D6, D7):

- Deploys só acontecem pelo **webhook** chamado pelo Backrest após um backup bem-sucedido.
  O polling do GitOps fica **desligado**.
- A equipe de TI usa o papel **Operator**: vê status e logs, reinicia containers e usa o console;
  não edita stacks nem variáveis.
- O Portainer só é acessível na LAN (`https://<LAN_IP>:9443`, certificado autoassinado).

## 1. Instalar o Portainer

No host, como root ou usuário do grupo `docker`:

```bash
git clone https://github.com/Prefeitura-de-Caieiras/nextcloud-compose /opt/nextcloud-compose
sudo mkdir -p /opt/portainer/compose
cd /opt/nextcloud-compose/ops/portainer
echo "LAN_IP=<ip-do-servidor-na-lan>" > .env
docker compose up -d
```

O `.env` aqui só tem o `LAN_IP` e fica fora do Git. O diretório `/opt/portainer/compose` é onde
o Portainer grava o clone das stacks Git; ele é montado com o mesmo caminho no host e no
container, requisito dos "relative path volumes".

Acesse `https://<LAN_IP>:9443` e **crie o usuário admin nos primeiros minutos**: o Portainer
bloqueia a instalação se ninguém o fizer a tempo (nesse caso, `docker compose restart portainer`).
Use uma senha longa do cofre de senhas da prefeitura.

## 2. Licença gratuita (BE)

1. Em <https://www.portainer.io/take-3> peça a licença gratuita do Business Edition (3 nós) e
   guarde a chave no cofre de senhas.
2. No Portainer: **Settings > Licenses > Add license** e cole a chave. O banner de licença
   some quando ela é aceita.

## 3. 2FA do admin

**My account > Two-factor authentication** (ou **Settings > Authentication**, conforme a versão),
habilite o TOTP no usuário admin, se a versão instalada oferecer, e guarde os códigos de
recuperação no cofre. Use o admin só para mudanças; o dia a dia da TI é com o time `TI`
(seção 6).

## 4. Pré-requisitos das stacks

Ordem obrigatória: **`ops` primeiro**, depois `nextcloud`. A `ops` cria a rede `ops-internal`,
que o `compose.yml` declara como externa.

A `ops` também é dona da rede `proxy` (sub-rede `172.30.0.0/24`), que a `nextcloud` declara
como externa: com a ordem `ops` > `nextcloud` não é preciso criar nenhuma rede à mão.
Por isso, a stack `ops` **não pode ser removida enquanto a `nextcloud` estiver no ar**.

Já os volumes externos e os diretórios do host precisam existir antes da primeira subida.
Num host novo:

```bash
docker volume create nextcloud_config      # declarado como externo nas duas stacks
docker volume create nextcloud_database    # externo na stack nextcloud
sudo mkdir -p /mnt/nextcloud /mnt/backup/backup_incremental /mnt/backup/restores
```

(Em produção os volumes e o `/mnt/...` já existem; os dois primeiros diretórios `/mnt` são
o armazenamento dos dados e o repositório do restic.)

Descubra o GID do grupo `docker` do host (vai em `DOCKER_GID`):

```bash
getent group docker | cut -d: -f3        # ou: stat -c %g /var/run/docker.sock
```

O socket-proxy roda sem root (`65534`) e precisa desse GID para ler o `docker.sock`. O valor
muda de host para host: nunca copie de outro servidor.

### 4.1 Imagens próprias no GHCR publicadas e legíveis

Duas imagens da stack são construídas por este repositório e publicadas no GHCR:
`ghcr.io/prefeitura-de-caieiras/janus` (stack `nextcloud`) e
`ghcr.io/prefeitura-de-caieiras/nextcloud-backrest` (stack `ops`). O primeiro deploy **falha**
se alguma delas não existir ou não puder ser baixada:

1. No GitHub, **Actions**: rode `janus-image` e `backrest-image` na `main` (**Run workflow**) e
   espere os dois terminarem com sucesso.
2. Pacotes novos no GHCR nascem **privados**, e o Portainer não tem credencial do GHCR. Em
   **Organização > Packages > `janus` > Package settings > Change visibility**, torne o pacote
   **público**; repita para `nextcloud-backrest`. (Alternativa: em **Registries > Add registry**
   no Portainer, cadastre o `ghcr.io` com um token **só de leitura** de pacotes, `read:packages`.)
3. Confira do host: `docker pull ghcr.io/prefeitura-de-caieiras/nextcloud-backrest:<tag>` e
   `docker pull ghcr.io/prefeitura-de-caieiras/janus:<tag>`, com as tags do `compose.ops.yml` e
   do `compose.yml`.

### 4.2 Autenticação do Backrest ANTES do primeiro deploy da `ops`

Sem `config.json`, o Backrest sobe **sem autenticação**, e a API dele aceita hooks (comandos
arbitrários) de qualquer um na LAN. Por isso o `config.json` com o usuário vai para o volume
**antes** do primeiro deploy da stack `ops`, nunca depois:

```bash
docker volume create ops_backrest-config   # nome = <stack>_backrest-config
# config.json preparado conforme docs/backrest.md (seção "Primeira subida"), com "auth" preenchido
docker run --rm -i -v ops_backrest-config:/config alpine:3 sh -c 'cat > /config/config.json' < config.json
shred -u config.json   # o arquivo local tem o hash da senha (e a senha do restic, se incluída)
```

O Portainer cria a stack com o nome `ops`, então o Compose usa o volume `ops_backrest-config`
já existente. Depois do deploy, abra `http://<LAN_IP>:9898`: a interface **tem de pedir login**.
Se não pedir, derrube a stack `ops` e refaça este passo.

## 5. Criar as stacks Git

Para cada stack: **Stacks > Add stack > Repository**.

Campos comuns:

- **Repository URL**: `https://github.com/Prefeitura-de-Caieiras/nextcloud-compose`
- **Repository reference**: `refs/heads/main`
- **Authentication**: desligada se o repositório for público; senão, um token só de leitura.
- **Enable relative path volumes**: **ligado**, com **Local filesystem path** =
  `/opt/portainer/compose`. O `compose.yml` usa `./proxy`, `./talk`, `./certbot` e o
  `compose.ops.yml` usa `./backup/hooks`.

  **Atenção: a cada deploy o Portainer apaga e clona de novo a pasta da stack** (em
  `/opt/portainer/compose/portainer-compose-unpacker/stacks/<stack>/`). O compose só recria
  os containers cuja configuração mudou. Os outros continuam rodando presos à pasta antiga,
  já apagada: veem uma pasta vazia e nunca recebem a config nova. Foi assim que o backup de
  2026-12-07 falhou (o Backrest ficou sem hooks) e que o nginx parou de recarregar. Por isso:
  - **stack `nextcloud`:** o one-shot `post-deploy` reinicia `nginx`, `certbot`, `coturn` e
    `janus` em todo deploy. O restart refaz os binds pelo caminho, que já aponta para o clone
    novo. Isso também vale para o **Pull and redeploy** manual: o nginx fica alguns segundos
    fora do ar;
  - **stack `ops`:** o one-shot `hooks-sync` copia os hooks para o volume `backrest-hooks`,
    que é o que o Backrest monta;
  - **bind novo de `./`:** o serviço tem de ser one-shot ou entrar na lista do `post-deploy`.
    O CI barra o resto (`ci/check-relative-binds.sh`).

  Para conferir se algum container ficou preso a uma pasta apagada (deve imprimir nada):

  ```bash
  for c in $(docker ps --format '{{.Names}}'); do
    for d in $(docker inspect "$c" --format '{{range .Mounts}}{{if eq .Type "bind"}}{{.Destination}} {{end}}{{end}}'); do
      [ "$(docker exec "$c" stat -c %h "$d" 2>/dev/null)" = 0 ] && echo "preso: $c $d"
    done
  done
  ```

  Se aparecer algum, `docker restart <container>` resolve na hora.
- **GitOps updates**: ligado, mecanismo **Webhook**. **Polling (Fetch interval) desligado.**
  Em **Re-pull image** e **Force redeployment** deixe como o padrão, a menos que se queira
  forçar o pull das imagens a cada deploy.

### 5.1 Stack `ops` (primeiro)

Pré-requisitos: seções 4.1 (imagem `nextcloud-backrest` publicada e legível) e 4.2
(`config.json` do Backrest com autenticação já no volume).

- **Name**: `ops` (o nome define o prefixo dos volumes, ex.: `ops_backrest-config`)
- **Compose path**: `compose.ops.yml`
- **Environment variables** (todas as que o `compose.ops.yml` usa):

  | Variável | Valor |
  |---|---|
  | `LAN_IP` | IP do servidor na LAN (portas 9898 e 3001 só nele) |
  | `DOCKER_GID` | GID do grupo dono do `docker.sock` (seção 4) |
  | `POSTGRES_USER`, `POSTGRES_DB` | os **mesmos** valores da stack `nextcloud` (usados no `pg_dump`) |
  | `KUMA_PUSH_URL` | no primeiro deploy, o valor provisório `http://uptime-kuma:3001/api/push/pendente` (ver abaixo) |
  | `PORTAINER_WEBHOOKS` | vazio por enquanto; preenchido em 5.3 |

  As demais variáveis do `.env.example` (senhas, `TALK_*`, Collabora, Whiteboard) **não** vão
  na `ops`.

Clique em **Deploy the stack**. Depois, abra a stack, copie a **URL do webhook** (seção
GitOps updates) e guarde-a.

**Por que `KUMA_PUSH_URL` provisória:** a variável é obrigatória (`:?`), mas o token do push só
existe depois que o Uptime Kuma, que está nesta mesma stack, é configurado. Então:

1. Faça o primeiro deploy com `KUMA_PUSH_URL=http://uptime-kuma:3001/api/push/pendente`.
2. **Imediatamente** abra `http://<LAN_IP>:3001` e crie o usuário admin do Uptime Kuma: até
   isso ser feito, quem chegar primeiro na LAN cria o admin. Senha longa, guardada no cofre.
3. Crie o push monitor `backup-diario` ([backrest.md](backrest.md), seção Uptime Kuma) e copie a
   URL de push (`http://uptime-kuma:3001/api/push/<token>?status=up`).
4. Edite a stack `ops`, troque `KUMA_PUSH_URL` pela URL real e clique em **Update the stack**.

Enquanto a URL provisória estiver lá, um backup que der certo termina com o `on-success.sh` em
erro (o push para `.../pendente` falha): não rode backups antes do passo 4.

### 5.2 Stack `nextcloud`

- **Name**: `nextcloud`
- **Compose path**: `compose.yml`
- **Environment variables**: todas as do `.env.example`, na seção da stack principal:
  `DOMAIN`, `LAN_IP`, `POSTGRES_USER`, `POSTGRES_PASSWORD`, `POSTGRES_DB`, `REDIS_PASSWORD`,
  `COLLABORA_USERNAME`, `COLLABORA_PASSWORD`, `COLLABORA_EXTRA_PARAMS`, `WHITEBOARD_JWT_SECRET_KEY` e as cinco
  `TALK_*` (`TALK_TURN_SECRET`, `TALK_SIGNALING_SECRET`, `TALK_HASHKEY`, `TALK_BLOCKKEY`,
  `TALK_INTERNAL_SECRET`). Gere cada segredo com `openssl rand -hex 16`.
  Use o modo **Advanced mode** para colar tudo de uma vez como `NOME=valor`.

Os valores reais ficam só no Portainer (e no cofre de senhas); nunca no Git.

### 5.3 Webhooks no `PORTAINER_WEBHOOKS`

1. Na stack `nextcloud` copie a URL do webhook (**GitOps updates**, campo do webhook).
2. Edite a stack `ops` e defina a variável `PORTAINER_WEBHOOKS` com as duas URLs separadas por
   espaço, **primeiro a da `nextcloud` e por último a da `ops`**, no formato
   `https://<LAN_IP>:9443/api/stacks/webhooks/<token>`.
3. Clique em **Update the stack** na `ops` para o Backrest receber o valor.

A ordem importa (decisão R20): o `on-success.sh` roda **dentro** do container do Backrest, e o
redeploy da `ops` recria esse container. Com a `ops` por último, o deploy da `nextcloud` já foi
chamado (e concluído) antes. Mesmo assim, quando o redeploy da `ops` recria o Backrest, o log
da operação no Backrest pode ficar **cortado** no fim (sem a linha do último webhook) e a
operação pode aparecer como interrompida: confira o resultado em **Stacks** (data do último
deploy) e no Uptime Kuma, não só no log do Backrest.

O webhook de stack Git do Portainer pode só responder **depois** de concluir o redeploy (pull
das imagens e recriação dos containers). Por isso o hook espera até 900 s por webhook.

As URLs contêm token: tratam-se como segredo.
O Portainer usa certificado autoassinado na LAN; por isso o hook chama os webhooks com
`wget --no-check-certificate`, de propósito (rede interna, sem exposição externa). O hook `on-success.sh` faz um POST em cada uma
após o backup. Teste uma vez, manualmente, com **Backrest > Backup now** e confira o resultado
em **Stacks** (data do último deploy).

Se o webhook falhar, o hook `on-success` termina com erro e registra só o host da URL (o token
não vai para o log): veja o log do hook no histórico da operação no Backrest. Para um teste
manual único, a partir do container do Backrest, sem colar o token em logs compartilhados:

```bash
docker exec -it backrest sh -c 'for u in $PORTAINER_WEBHOOKS; do wget -q -T 900 -O /dev/null --no-check-certificate --post-data="" "$u"; echo "rc=$?"; done'
```

`rc=0` é sucesso (o Portainer redeploya a stack); outro valor aponta para rede, certificado ou
token inválido.

## 6. Time `TI` com papel Operator

1. **Users > Add user**: crie um usuário nominal para cada pessoa da TI (nunca o admin).
2. **Users > Teams > Add team**: nome `TI`, e adicione os usuários como membros.
3. **Environments > local**: aba **Manage access** (ou **Environments > local > Access**) >
   **Add access**, escolha o time `TI` e o papel **Operator**.

O que o Operator **pode** fazer: ver status e logs, reiniciar containers e abrir o console.
O que **não** pode: criar ou editar stacks, nem alterar variáveis pela interface.

Mas atenção, isto **não esconde os segredos**: quem abre o console de um container ou o
**Inspect** dele enxerga o ambiente do container (por exemplo `POSTGRES_PASSWORD`,
`WHITEBOARD_JWT_SECRET_KEY`, os `TALK_*`) e, no container do Backrest, as URLs de webhook em
`PORTAINER_WEBHOOKS`, que contêm token. Risco **aceito** (decisão R16): os membros do time `TI`
precisam ser pessoas de confiança, com acesso nominal, e a saída de alguém do time exige
rotacionar os segredos que ele pôde ver. Confirme o papel entrando com um usuário do time.

## 7. Atualizar o próprio Portainer

Fora do fluxo de webhook; é manual e raro.

1. Rode um backup manual no Backrest (**Backup now**) e confirme que terminou com sucesso.
2. Veja as notas de versão da nova versão e escolha uma tag fixa (`portainer/portainer-ee:<tag>`).
3. Edite a `image:` em `ops/portainer/compose.yml`, faça commit no repositório e atualize o
   clone do host:

   ```bash
   cd /opt/nextcloud-compose && git pull
   cd ops/portainer
   docker compose pull && docker compose up -d
   ```

4. Entre em `https://<LAN_IP>:9443` e confira que as stacks e a licença seguem íntegras.

Os dados ficam no volume `portainer-data`, que o `up -d` preserva.

## 8. Log do Portainer sem segredos

No nível de log padrão (INFO), **cada deploy por Git grava no log do container todas as
variáveis da stack em texto puro**: senhas, segredos do Talk e as URLs com token
(`PORTAINER_WEBHOOKS`, `KUMA_PUSH_URL`). Quem lê o log, seja pelo `docker logs portainer`, seja
pela interface, vê tudo. Descoberto em 2026-12-07.

O `ops/portainer/compose.yml` trata disso assim:

- `--log-level=WARN`: corta a linha INFO com as variáveis. Não há garantia de que um deploy
  **com erro** não registre a mesma saída num nível mais alto. É redução de risco, não garantia;
- rotação do log (`max-size: 10m`, `max-file: 3`): o que vazar some sozinho;
- label `ocultar-no-portainer=true` no container, para escondê-lo dos usuários não-admin.

Depois de aplicar o compose (§7, passo 3; o container é recriado e o log antigo vai junto):

1. **Settings > Hidden containers**: adicione a label `ocultar-no-portainer` com o valor `true`
   e salve.
2. Confira se nenhuma linha nova traz variáveis (deve imprimir `0` depois do próximo deploy):

   ```bash
   docker logs portainer 2>&1 | grep -c 'Stack deployment output'
   ```

3. Se algum segredo tiver aparecido no log, rotacione-o ([segredos.md](segredos.md)).
