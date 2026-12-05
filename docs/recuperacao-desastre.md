# Recuperação de desastre

Cenário: servidor perdido, com o NAS QNAP e o repositório restic intactos. Sem a **senha do restic** nada se restaura ([segredos.md](segredos.md)). Se o NAS também se perdeu, não há cópia externa (risco conhecido).

## Do que se precisa

- Servidor novo com Docker, acesso ao NAS (share SMB/CIFS do QNAP em `/mnt/backup`) e o IP público apontando para ele (portas 80, 443, 3478, 5349, UDP 49160-49200 e 20000-20499).
- Cofre Bitwarden (ou o export criptografado dele): senha do restic, senha do Backrest e valores de todas as variáveis das stacks.
- Este repositório (público).

## Roteiro

1. Instalar Portainer ([portainer.md](portainer.md) seções 1 a 4): volumes `nextcloud_config` e `nextcloud_database`, pastas `/mnt/nextcloud`, `/mnt/backup/{restic,restores}`, `DOCKER_GID` do host novo, imagens do GHCR legíveis (§4.1).
2. Certificados: emitir de novo com o certbot (HTTP-01) para `nextcloud.` e `collabora.` antes de subir o nginx, ou restaurar `/etc/letsencrypt` se tiver cópia.
3. **Antes** de subir a stack `ops`, gravar o `config.json` do Backrest com autenticação no volume `ops_backrest-config` ([portainer.md](portainer.md) §4.2, [backrest.md](backrest.md)): sem ele o Backrest sobe sem login. Subir a `ops` (com `KUMA_PUSH_URL` provisória, [portainer.md](portainer.md) §5.1), conferir que o Backrest pede login, criar **na hora** o admin do Uptime Kuma (`http://<LAN_IP>:3001`) e adotar o repositório `/repo`.
4. Restaurar os arquivos do snapshot mais recente do plano `nextcloud`. **Não** use a restauração da interface do Backrest direto para o destino final: no container do Backrest `/source/data` e `/source/config` são montagens **somente leitura**. Rode o `restic` num container temporário com os destinos montados para escrita (a mesma imagem do Backrest já traz o `restic`; a senha do restic é pedida no terminal):

   ```bash
   img=ghcr.io/prefeitura-de-caieiras/nextcloud-backrest:<tag do compose.ops.yml>
   sudo mkdir -p /mnt/backup/restores/dr
   rr() {
     docker run --rm -it --user 0:0 --entrypoint restic \
       -v /mnt/backup/backup_incremental:/repo \
       -v /mnt/nextcloud:/target/data \
       -v nextcloud_config:/target/config \
       -v /mnt/backup/restores/dr:/target/dumps \
       "$img" -r /repo "$@"
   }
   # Snapshots do plano nextcloud (o plano desligar-manutencao grava no mesmo repositório):
   rr snapshots --path /source/data --path /source/config --path /source/dumps
   ID=<ID curto do snapshot escolhido>
   rr restore "$ID:/source/data"   --target /target/data
   rr restore "$ID:/source/config" --target /target/config
   rr restore "$ID:/source/dumps"  --target /target/dumps
   ls -l /mnt/backup/restores/dr/nextcloud.dump
   ```

   O `restic` roda como root e preserva dono e permissões (os arquivos do Nextcloud continuam de `www-data`, uid 33). Alternativa equivalente: restaurar pela interface do Backrest para `/restores/dr` e depois, no host, mover para o lugar: `sudo rsync -aHAX /mnt/backup/restores/dr/source/data/ /mnt/nextcloud/` e, para o volume, `docker run --rm -v /mnt/backup/restores/dr/source/config:/from:ro -v nextcloud_config:/to alpine:3 cp -a /from/. /to/`.
5. Subir só o Postgres da stack `nextcloud` (vazio, com `POSTGRES_USER` e `POSTGRES_DB` iguais aos de antes) e restaurar o dump:

   ```bash
   docker cp /mnt/backup/restores/dr/nextcloud.dump postgres:/tmp/nextcloud.dump
   docker exec postgres sh -c 'pg_restore -U "$POSTGRES_USER" -d "$POSTGRES_DB" --clean --if-exists /tmp/nextcloud.dump && rm /tmp/nextcloud.dump'
   ```

6. Subir a stack `nextcloud` inteira. Conferir `status.php`, login de usuário do AD, Collabora, Whiteboard e uma chamada de Talk. Depois, apagar `/mnt/backup/restores/dr` (contém o dump do banco).
7. Refazer os webhooks (`PORTAINER_WEBHOOKS`, `nextcloud` primeiro e `ops` por último) e o push (`KUMA_PUSH_URL` real), pois mudam com as stacks novas.
8. Rodar um backup manual.

## Registro de ensaio

Ensaiar numa VM com um admin local (sem AD/NAS reais) e registrar aqui.

| Data | Snapshot | Tempo total | Observações |
|---|---|---|---|
| (a preencher) | | | |
