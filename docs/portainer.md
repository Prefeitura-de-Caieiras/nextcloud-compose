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
sudo mkdir -p /mnt/nextcloud /mnt/backup/restic /mnt/backup/restores
```

(Em produção os volumes e o `/mnt/...` já existem; os dois primeiros diretórios `/mnt` são
o armazenamento dos dados e o repositório do restic.)

Descubra o GID do grupo `docker` do host (vai em `DOCKER_GID`):

```bash
getent group docker | cut -d: -f3        # ou: stat -c %g /var/run/docker.sock
```

O socket-proxy roda sem root (`65534`) e precisa desse GID para ler o `docker.sock`. O valor
muda de host para host: nunca copie de outro servidor.

## 5. Criar as stacks Git

Para cada stack: **Stacks > Add stack > Repository**.

Campos comuns:

- **Repository URL**: `https://github.com/Prefeitura-de-Caieiras/nextcloud-compose`
- **Repository reference**: `refs/heads/main`
- **Authentication**: desligada se o repositório for público; senão, um token só de leitura.
- **Enable relative path volumes**: **ligado**, com **Local filesystem path** =
  `/opt/portainer/compose`. O `compose.yml` usa `./proxy`, `./talk`, `./certbot` e o
  `compose.ops.yml` usa `./backup/hooks`.
- **GitOps updates**: ligado, mecanismo **Webhook**. **Polling (Fetch interval) desligado.**
  Em **Re-pull image** e **Force redeployment** deixe como o padrão, a menos que se queira
  forçar o pull das imagens a cada deploy.

### 5.1 Stack `ops` (primeiro)

- **Name**: `ops`
- **Compose path**: `compose.ops.yml`
- **Environment variables**: `DOCKER_GID`, `KUMA_PUSH_URL` e `PORTAINER_WEBHOOKS` (deixe este
  vazio por enquanto; é preenchido em 5.3). Confira o `.env.example` para o resto: o `ops`
  só usa as variáveis dessa seção do arquivo.

Clique em **Deploy the stack**. Depois, abra a stack, copie a **URL do webhook** (seção
GitOps updates) e guarde-a.

### 5.2 Stack `nextcloud`

- **Name**: `nextcloud`
- **Compose path**: `compose.yml`
- **Environment variables**: todas as do `.env.example`, na seção da stack principal:
  `DOMAIN`, `LAN_IP`, `POSTGRES_USER`, `POSTGRES_PASSWORD`, `POSTGRES_DB`, `COLLABORA_USERNAME`,
  `COLLABORA_PASSWORD`, `COLLABORA_EXTRA_PARAMS`, `WHITEBOARD_JWT_SECRET_KEY` e as cinco
  `TALK_*` (`TALK_TURN_SECRET`, `TALK_SIGNALING_SECRET`, `TALK_HASHKEY`, `TALK_BLOCKKEY`,
  `TALK_INTERNAL_SECRET`). Gere cada segredo com `openssl rand -hex 16`.
  Use o modo **Advanced mode** para colar tudo de uma vez como `NOME=valor`.

Os valores reais ficam só no Portainer (e no cofre de senhas); nunca no Git.

### 5.3 Webhooks no `PORTAINER_WEBHOOKS`

1. Na stack `nextcloud` copie a URL do webhook (**GitOps updates**, campo do webhook).
2. Edite a stack `ops` e defina a variável `PORTAINER_WEBHOOKS` com as duas URLs separadas por
   espaço (primeiro `ops`, depois `nextcloud`), no formato
   `https://<LAN_IP>:9443/api/stacks/webhooks/<token>`.
3. Clique em **Update the stack** na `ops` para o Backrest receber o valor.

As URLs contêm token: tratam-se como segredo.
O Portainer usa certificado autoassinado na LAN; por isso o hook chama os webhooks com
`wget --no-check-certificate`, de propósito (rede interna, sem exposição externa). O hook `on-success.sh` faz um POST em cada uma
após o backup. Teste uma vez, manualmente, com **Backrest > Backup now** e confira o resultado
em **Stacks** (data do último deploy).

Se o webhook falhar, o hook `on-success` termina com erro e registra só o host da URL (o token
não vai para o log): veja o log do hook no histórico da operação no Backrest. Para um teste
manual único, a partir do container do Backrest, sem colar o token em logs compartilhados:

```bash
docker exec -it backrest sh -c 'for u in $PORTAINER_WEBHOOKS; do wget -q -T 30 -O /dev/null --no-check-certificate --post-data="" "$u"; echo "rc=$?"; done'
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
