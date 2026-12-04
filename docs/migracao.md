# Migração da produção atual

Roteiro do mantenedor. A nova stack **reutiliza** os volumes e diretórios existentes (`/mnt/nextcloud`, volumes `config` e `database`), sem copiar dados. Janela: fim de semana. Rollback a qualquer momento: derrubar a stack nova (sem `-v`) e subir a antiga.
Registre as saídas na seção "Registro", **sem segredos e sem IPs internos**.

## Antes de tudo (repositório antigo)

O repositório antigo (`Prefeitura-de-Caieiras/nextcloud`) tem o fechamento de portas na branch `fix/portas`.

1. No `.env` do servidor, defina `OVERWRITECLIURL=https://nextcloud.caieiras.sp.gov.br`.
2. Aplique a `fix/portas`. O pgAdmin deixa de ser acessível (esperado: foi removido do projeto novo).
3. Confirme por scan externo que 5432, 8080, 8090, 9980 e 3002 estão fechadas.

## Preparação (sem migrar ainda)

- [ ] **NFS do QNAP.** Monte o share de backup em `/mnt/backup` (`nfs4`, `_netdev,hard`), exportado só para `<IP_DO_SERVIDOR>`. Confirme com `findmnt /mnt/backup`. Crie `/mnt/backup/restic` e `/mnt/backup/restores`.
- [ ] **Snapshots no QNAP.** Diários, retenção 14, na pasta de backup. Sem suporte: registrar o risco na spec (§9.8).
- [ ] **Verificação completa do repositório.** O restic precisa estar disponível: instale-o no host pelo gerenciador de pacotes da distro, ou use o que vem na imagem do Backrest (`docker exec -it backrest restic -r /repo ...`; confirme com `docker exec backrest restic version`, e lembre que o Backrest só sobe depois da stack `ops`). A senha é digitada quando o restic pedir, ou vem de um arquivo só do root (`--password-file`, modo 600); **nunca na linha de comando**. Então: `restic -r /mnt/backup/restic check --read-data` deve terminar com `no errors were found` (~1 TB, num fim de semana).
- [ ] **Rotação da senha do restic.** `restic key add`, `key list`, `key remove <id antigo>`. Guarde a nova no KeePassXC ([segredos.md](segredos.md)). `key list` deve mostrar uma única chave.
- [ ] **Fatos da produção.** `occ status` (anote a `versionstring`) e `docker volume ls` (nomes reais dos volumes). Ajuste `compose.yml` por PR: tag exata do Nextcloud (há `TODO` nos serviços `nextcloud` e `cron`) e nomes dos volumes.
- [ ] **Logs vazados.** Apague os logs do `nxctl` (journal, cron, `~/*.log`). Rotacione `POSTGRES_PASSWORD` (`ALTER USER`, variável e `dbpassword` do `config.php`).
- [ ] **LDAP.** `occ ldap:show-config`: se não for `ldaps://` ou `ldapTLS` for 0, combine a troca para LDAPS 636 com a equipe do AD e teste com `occ ldap:test-config`.
- [ ] **Rede.** Confirme as variáveis de [segredos.md](segredos.md) e o `DOCKER_GID` deste host.

## Verificação de hairpin NAT (obrigatória)

O coturn anuncia só o IP público; o signaling e o Whiteboard usam a URL pública. Logo, **do próprio servidor e de um PC da LAN, `https://nextcloud.caieiras.sp.gov.br` e `nextcloud.caieiras.sp.gov.br:3478` precisam responder pelo IP público 177.222.28.173**.

- [ ] De um PC da LAN, abrir `https://nextcloud.caieiras.sp.gov.br/status.php`: deve responder.
- [ ] Do servidor, `curl -sI https://nextcloud.caieiras.sp.gov.br/standalone-signaling/api/v1/welcome` deve responder. Se não, peça ao responsável pela rede hairpin NAT no firewall ou um DNS interno apontando para o servidor.
- [ ] Teste de chamada: celular em 4G com PC da LAN (passo Talk, abaixo).

## Janela de migração

1. **Backup final** com a stack antiga (manutenção ligada); `restic snapshots` e anote o ID.
2. **Parar a stack antiga:** `docker compose down` (sem `-v`). Desative o cron do `backup_semanal.sh` e o timer do certbot do host (`systemctl disable --now certbot.timer`).
3. **Portainer:** em `ops/portainer`, `docker compose up -d`; configure conforme [portainer.md](portainer.md). Stack **`ops` primeiro**, depois `nextcloud` com as variáveis de produção (inclui `KUMA_PUSH_URL` e `DOCKER_GID`).
   **Certificados:** reutilize o `/etc/letsencrypt` existente (o container `certbot` renova por webroot; o nginx o lê direto do host). Com o host-certbot já desativado e o nginx no ar, valide: `docker exec certbot certbot renew --dry-run` deve terminar sem erros. Se falhar, a porta 80 ou o webroot (`/.well-known/acme-challenge/`) não estão chegando ao nginx.
4. **Validar:** `status.php` com a mesma `versionstring`; login de usuário do AD; abrir um `.docx` (Collabora) e um quadro (Whiteboard); "Visão geral" do admin sem avisos novos.
5. **Talk:**
   - `occ talk:signaling:add https://nextcloud.caieiras.sp.gov.br/standalone-signaling/ <TALK_SIGNALING_SECRET> --verify`
   - `occ talk:turn:add turn nextcloud.caieiras.sp.gov.br:3478 udp,tcp --secret=<TALK_TURN_SECRET>`
   - `occ talk:stun:add nextcloud.caieiras.sp.gov.br:3478`
   - Esperado: chamada entre celular em 4G e PC da LAN.
6. **Armazenamento externo "Restaurações":** tipo Local, `/mnt/restores`, somente para o grupo `TI` (`occ files_external:create` e `files_external:applicable --add-group=TI`).
7. **Backrest:** siga [backrest.md](backrest.md) (autenticação **antes** de abrir a interface). Adote `/repo` com a senha nova; plano `nextcloud` (01:00, 7/4/12, hooks); prune e `check` semanais. Rode um backup manual: esperado sucesso, manutenção desligada no fim e webhooks chamados.
8. **Uptime Kuma:** monitores HTTPS `status.php` (palavra `"maintenance":false`), Collabora `/hosting/discovery`, signaling `/standalone-signaling/api/v1/welcome`, TCP do AD (636 ou 389), TCP `coturn:3478`, push `backup-diario` (26h), espaço do NAS (alerta do QNAP em 80%). Notificação por e-mail SMTP.

## Rollback

Vale a qualquer momento antes do ponto sem volta.

1. Na janela, no Portainer, remova a stack `nextcloud` e depois a `ops` (nessa ordem; sem apagar volumes). Pare o Portainer, se quiser (`docker compose down` em `ops/portainer`).
2. No diretório da stack antiga: `docker compose up -d` (os dados e volumes não foram alterados).
3. Reative o timer do certbot do host (`systemctl enable --now certbot.timer`) e o cron do `backup_semanal.sh`.
4. A rotação da senha do restic invalida a senha antiga: o `nxctl` e o `backup_semanal.sh` usam a `RESTIC_PASSWORD` **antiga** e passam a falhar. Para voltar à stack antiga, atualize essa variável para a senha nova (a chave antiga já foi removida) e rode o backup antigo para testar. Para adiar o problema, só execute `restic key remove` da chave antiga depois de dias estáveis na stack nova.
5. Confira `status.php` e login.

**Ponto sem volta:** (a) depois que a imagem nova do Nextcloud rodou o upgrade do banco (versão maior que a antiga), a stack antiga não sobe com o banco migrado: restaure o snapshot pré-janela; (b) depois de `restic key remove` da senha antiga, só a senha nova abre o repositório.

## Pós-migração

- [ ] **GitHub:** repo público; `main` protegida com PR e checks `lint`, `compose`, `nginx`, `smoke`, `gitleaks`, `trivy`; instalar o Renovate.
- [ ] **Scan externo:** `nmap -Pn -p- 177.222.28.173` e `nmap -sU -p 3478 177.222.28.173`. Abertos só 80, 443, 3478, 5349 e as faixas UDP do coturn e do Janus.
- [ ] **Restauração ensaiada** numa VM ([recuperacao-desastre.md](recuperacao-desastre.md)); registre o tempo.
- [ ] **Ciclo completo:** merge de um PR de patch; na manhã seguinte, versão nova e push do Kuma verde.
- [ ] **Teste de chamada** com 8 a 10 participantes por 15 min; depois anunciar o recurso.
- [ ] **Equipe de TI** executa 3 runbooks (restaurar arquivo, reiniciar Collabora, manutenção); ajuste o texto e insira as capturas em `docs/img/`.
- [ ] **Após 30 dias estáveis:** apagar os `tar.gz` semanais do NAS e arquivar o repositório antigo.

## Registro

(Preencher durante a execução: data, saída dos comandos, IDs de snapshot, tempos. Sem segredos.)
