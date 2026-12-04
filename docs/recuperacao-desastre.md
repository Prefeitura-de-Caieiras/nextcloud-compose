# Recuperação de desastre

Cenário: servidor perdido, com o NAS QNAP e o repositório restic intactos. Sem a **senha do restic** nada se restaura ([segredos.md](segredos.md)). Se o NAS também se perdeu, não há cópia externa (risco conhecido).

## Do que se precisa

- Servidor novo com Docker, acesso ao NAS (NFS em `/mnt/backup`) e o IP público apontando para ele (portas 80, 443, 3478, 5349, UDP 49160-49200 e 20000-20499).
- Cofre KeePassXC: senha do restic, senha do Backrest e valores de todas as variáveis das stacks.
- Este repositório (público).

## Roteiro

1. Instalar Portainer ([portainer.md](portainer.md) seções 1 a 4): volumes `nextcloud_config` e `nextcloud_database`, pastas `/mnt/nextcloud`, `/mnt/backup/{restic,restores}`, `DOCKER_GID` do host novo.
2. Certificados: emitir de novo com o certbot (HTTP-01) para `nextcloud.` e `collabora.` antes de subir o nginx, ou restaurar `/etc/letsencrypt` se tiver cópia.
3. Subir a stack `ops` (Backrest sem dados novos ainda; configure a autenticação antes, ver [backrest.md](backrest.md)) e adotar o repositório `/repo`.
4. No Backrest, restaurar o snapshot mais recente: `/source/data` para `/mnt/nextcloud`, `/source/config` para o volume `nextcloud_config` e `/source/dumps/nextcloud.dump`.
5. Subir só o Postgres da stack `nextcloud`, criar o banco vazio e restaurar o dump (`pg_restore`), com `POSTGRES_USER` e `POSTGRES_DB` iguais aos de antes.
6. Subir a stack `nextcloud` inteira. Conferir `status.php`, login de usuário do AD, Collabora, Whiteboard e uma chamada de Talk.
7. Refazer os webhooks (`PORTAINER_WEBHOOKS`) e o push (`KUMA_PUSH_URL`), pois mudam com as stacks novas.
8. Rodar um backup manual.

## Registro de ensaio

Ensaiar numa VM com um admin local (sem AD/NAS reais) e registrar aqui.

| Data | Snapshot | Tempo total | Observações |
|---|---|---|---|
| (a preencher) | | | |
