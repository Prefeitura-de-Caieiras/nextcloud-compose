# Migração da produção atual

Roteiro do mantenedor. A nova stack **reutiliza** os volumes e diretórios existentes (`/mnt/nextcloud`, volumes `config` e `database`), sem copiar dados. Janela: fim de semana. Rollback a qualquer momento: derrubar a stack nova (sem `-v`) e subir a antiga.
Registre as saídas na seção "Registro", **sem segredos e sem IPs internos**.

## Antes de tudo (repositório antigo)

O repositório antigo (`Prefeitura-de-Caieiras/nextcloud`) tem o fechamento de portas na branch `fix/portas`.

A branch `fix/portas` não existe mais no repositório antigo. A produção publica em `0.0.0.0` as portas 5432 (Postgres), 8080 (Nextcloud direto), 8090 (pgAdmin), 9980, 3002 e 9000 (Portainer CE): a stack nova não publica nenhuma delas, então **a própria janela de migração as fecha**. Confirme depois, no scan externo do pós-migração.

## Preparação (sem migrar ainda)

- [ ] **Share de backup do QNAP.** Já montado em `/mnt/backup` por SMB/CIFS (`/etc/fstab`); o repositório restic existente é `/mnt/backup/backup_incremental` (é o bind `/repo` do Backrest). Acrescente `hard` às opções do mount no `fstab` (o padrão do CIFS é `soft`, que devolve erro de I/O ao restic quando o NAS demora). Para valer, é preciso desmontar com **nada** usando o share: o `postgres` antigo monta `/mnt/backup`, e com ele no ar o `mount` reaproveita a sessão CIFS antiga e continua `soft`. Remonte na janela (depois do passo 2) ou reinicie o servidor; confira com `findmnt -no OPTIONS /mnt/backup | tr , '\n' | grep -x hard`. Confirme com `findmnt /mnt/backup`. Crie `/mnt/backup/restores`.
- [ ] **Snapshots no QNAP.** Diários, retenção 14, na pasta de backup. Sem suporte: registrar o risco na spec (§9.8).
- [ ] **Verificação completa do repositório.** O restic precisa estar disponível: instale-o no host pelo gerenciador de pacotes da distro, ou use o que vem na imagem do Backrest (`docker exec -it backrest restic -r /repo ...`; confirme com `docker exec backrest restic version`, e lembre que o Backrest só sobe depois da stack `ops`). A senha é digitada quando o restic pedir, ou vem de um arquivo só do root (`--password-file`, modo 600); **nunca na linha de comando**. Então: `restic -r /mnt/backup/backup_incremental check --read-data` deve terminar com `no errors were found` (~1 TB, num fim de semana).
- [ ] **Rotação da senha do restic.** `restic key add`, `key list`, `key remove <id antigo>`. Guarde a nova no Bitwarden ([segredos.md](segredos.md)). `key list` deve mostrar uma única chave.
- [x] **Fatos da produção** (levantados em 2026-12-04): `versionstring` 34.0.4 (imagem `stable-apache`), Postgres 18.6 (dados em formato 18), volumes `nextcloud_config` e `nextcloud_database`, `DOCKER_GID=983`. O `compose.yml` já está em `nextcloud:34.0.4-apache`. Antes da janela, rode `occ status` de novo: se a produção tiver subido de versão, ajuste a tag por PR (nunca abaixo da produção).
- [ ] **Portainer CE antigo.** Há um container `portainer` (CE, `0.0.0.0:9000` e `9443`) que conflita em nome e porta com o de `ops/portainer`. Na janela, antes do passo 3: `docker stop portainer && docker rm portainer` (o volume `portainer_portainer` fica, para rollback).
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
3. **Portainer:** em `ops/portainer`, `docker compose up -d`; configure conforme [portainer.md](portainer.md). Antes da primeira stack:
   - imagens `janus` e `nextcloud-backrest` publicadas no GHCR e legíveis pelo host (workflows rodados na `main`, pacotes públicos ou registry só leitura no Portainer; [portainer.md](portainer.md) §4.1);
   - **`config.json` do Backrest com autenticação já gravado no volume `ops_backrest-config`** ([portainer.md](portainer.md) §4.2). Sem isso, o Backrest sobe sem login e qualquer um na LAN cria hooks (comandos) nele.

   Stack **`ops` primeiro** com `LAN_IP`, `DOCKER_GID`, `POSTGRES_USER`, `POSTGRES_DB` (iguais aos da `nextcloud`), `PORTAINER_WEBHOOKS` vazia e `KUMA_PUSH_URL=http://uptime-kuma:3001/api/push/pendente` (provisória: o token real só existe depois de configurar o Uptime Kuma, que está nesta mesma stack). Logo após o deploy:
   - abra `http://<LAN_IP>:9898` e confirme que o Backrest **pede login**;
   - abra `http://<LAN_IP>:3001` e **crie na hora** o admin do Uptime Kuma (até lá, quem chegar primeiro na LAN o cria);
   - crie o push monitor `backup-diario` (26h), copie a URL de push, troque `KUMA_PUSH_URL` na stack `ops` e clique em **Update the stack** ([portainer.md](portainer.md) §5.1). Não rode backup antes disso.

   Se o deploy da `ops` falhar com `network was found but has incorrect label`, existe uma rede `proxy` (ou `ops`, `ops-internal`) criada à mão: confira com `docker network inspect` que não tem containers e remova-a. Ao trocar variáveis de uma stack Git, use **Pull and redeploy**: só editar o campo não recria os containers.

   Depois, a stack `nextcloud` com as variáveis de produção. No **Advanced mode** do Portainer, **sem aspas** nos valores (inclusive `COLLABORA_EXTRA_PARAMS`): as aspas seriam passadas literalmente.
   **Certificados:** reutilize o `/etc/letsencrypt` existente (o container `certbot` renova por webroot; o nginx o lê direto do host). Com o host-certbot já desativado e o nginx no ar, valide: `docker exec certbot certbot renew --dry-run` deve terminar sem erros. Se falhar, a porta 80 ou o webroot (`/.well-known/acme-challenge/`) não estão chegando ao nginx.
4. **Validar:** `status.php` com a mesma `versionstring`; login de usuário do AD; abrir um `.docx` (Collabora) e um quadro (Whiteboard); "Visão geral" do admin sem avisos novos.
5. **Talk:**
   - `occ talk:signaling:add https://nextcloud.caieiras.sp.gov.br/standalone-signaling/ <TALK_SIGNALING_SECRET> --verify`
   - `occ talk:turn:add turn nextcloud.caieiras.sp.gov.br:3478 udp,tcp --secret=<TALK_TURN_SECRET>`
   - `occ talk:stun:add nextcloud.caieiras.sp.gov.br:3478`
   - Esperado: chamada entre celular em 4G e PC da LAN.
6. **Armazenamento externo "Restaurações":** tipo Local, `/mnt/restores`, somente leitura, somente para o grupo `admin` (`occ files_external:create`, `files_external:applicable --add-group=admin` e `files_external:option <id> readonly true`). Não há grupo `TI` no Nextcloud; a pasta mostra arquivos restaurados de qualquer usuário, por isso fica com o menor grupo.
7. **Backrest:** siga [backrest.md](backrest.md) (a autenticação já foi gravada no passo 3; entre com o usuário do cofre). Adote `/repo` com a senha nova; crie **os dois planos**: `nextcloud` (01:00, 7/4/12, hooks na ordem da tabela) e `desligar-manutencao` (sem agenda, só o hook `post-backup.sh`; é o que a equipe de TI usa no runbook [desligar-manutencao](runbooks/desligar-manutencao.md)); prune e `check` semanais. Defina `PORTAINER_WEBHOOKS` (`nextcloud` primeiro, `ops` por último; [portainer.md](portainer.md) §5.3). Rode um backup manual do plano `nextcloud`: esperado sucesso, manutenção desligada no fim e webhooks chamados (o log da operação pode ficar cortado no fim, porque o redeploy da `ops` recria o Backrest; confira a data do deploy em **Stacks**). Rode também o plano `desligar-manutencao` uma vez: sucesso, sem deploy.
8. **Uptime Kuma:** monitores HTTPS `https://nextcloud.caieiras.sp.gov.br/status.php` (palavra `"maintenance":false`), `https://collabora.caieiras.sp.gov.br/hosting/discovery`, signaling `/standalone-signaling/api/v1/welcome`, TCP do AD (636 ou 389), TCP `coturn:3478`, push `backup-diario` (26h, já criado no passo 3), espaço do NAS (alerta do QNAP em 80%). Nos dois monitores HTTPS (vhosts `nextcloud.` e `collabora.`), ligue **Certificate Expiry Notification** (aviso de certificado perto de vencer, caso a renovação do certbot falhe em silêncio). Notificação por e-mail SMTP.

## Rollback

Vale a qualquer momento antes do ponto sem volta.

1. Na janela, no Portainer, remova a stack `nextcloud` e depois a `ops` (nessa ordem; sem apagar volumes). Pare o Portainer, se quiser (`docker compose down` em `ops/portainer`). Para ter o Portainer CE antigo de volta, recrie-o com o volume `portainer_portainer` (montado em `/data`).
2. No diretório da stack antiga: `docker compose up -d` (os dados e volumes não foram alterados).
3. Reative o timer do certbot do host (`systemctl enable --now certbot.timer`) e o cron do `backup_semanal.sh`.
4. A rotação da senha do restic invalida a senha antiga: o `nxctl` e o `backup_semanal.sh` usam a `RESTIC_PASSWORD` **antiga** e passam a falhar. Para voltar à stack antiga, atualize essa variável para a senha nova (a chave antiga já foi removida) e rode o backup antigo para testar. Para adiar o problema, só execute `restic key remove` da chave antiga depois de dias estáveis na stack nova.
5. Confira `status.php` e login.

**Ponto sem volta:** (a) depois que a imagem nova do Nextcloud rodou o upgrade do banco (versão maior que a antiga), a stack antiga não sobe com o banco migrado: restaure o snapshot pré-janela; (b) depois de `restic key remove` da senha antiga, só a senha nova abre o repositório.

## Pós-migração

- [ ] **GitHub:** repo público; `main` protegida com PR e checks `lint`, `compose`, `nginx`, `smoke`, `gitleaks`, `trivy`; instalar o Renovate.
- [ ] **Scan externo** (de fora da rede da prefeitura, ex.: um 4G ou uma VPS): `nmap -Pn -p- 177.222.28.173` e `nmap -sU -p 3478 177.222.28.173`. Abertos só 80, 443, 3478, 5349 e as faixas UDP do coturn e do Janus.
- [ ] **Obrigatório: portas da LAN fechadas para a internet.** Portainer (9443), Backrest (9898) e Uptime Kuma (3001) estão publicados só no `LAN_IP`, mas com NAT 1:1 o firewall traduz o IP público para esse mesmo `LAN_IP`: se o firewall de borda não filtrar, elas **ficam alcançáveis da internet**. No `nmap` externo acima, as três têm de aparecer `filtered` ou `closed`. Se alguma aparecer `open`, **não encerre a migração**: peça o bloqueio no firewall de borda (preferível) ou, no host, restrinja à rede interna na cadeia `DOCKER-USER` (que o Docker consulta antes das próprias regras e não apaga):

  ```bash
  IFACE=$(ip -o route get 1.1.1.1 | sed -n 's/.* dev \([^ ]*\).*/\1/p')   # interface da LAN/NAT
  sudo iptables -I DOCKER-USER -i "$IFACE" -p tcp -m multiport --dports 9443,9898,3001 ! -s 10.0.0.0/8 -j DROP
  ```

  O `-i "$IFACE"` limita a regra ao tráfego que chega pela placa de rede: o tráfego entre containers (o Backrest chamando o Uptime Kuma e os webhooks do Portainer) não passa por ela. As portas dos containers são as mesmas publicadas, por isso o `--dports` funciona depois do DNAT. A regra se perde no reboot: torne-a persistente pelo mecanismo da distro (ex.: `iptables-persistent`/`netfilter-persistent save`, ou uma unit systemd que rode o comando depois do `docker.service`). Repita o `nmap` externo: as três portas devem aparecer `filtered`.

  **Alcance da regra:** ela cobre só o acesso **direto** vindo da internet pela placa de rede. Não cobre tráfego que volta ao host por hairpin NAT nem o que sai do relay do coturn em direção ao próprio IP público. Esse caminho é fechado de outro modo: o coturn tem `no-tcp-relay` (sem alocações TCP), e as três portas são TCP; o relay UDP continua liberado para o IP público porque o Janus só anuncia `177.222.28.173:20000-20499`.
- [ ] **Restauração ensaiada** numa VM ([recuperacao-desastre.md](recuperacao-desastre.md)); registre o tempo.
- [ ] **Ciclo completo:** merge de um PR de patch; na manhã seguinte, versão nova e push do Kuma verde.
- [ ] **Teste de chamada** com 8 a 10 participantes por 15 min; depois anunciar o recurso.
- [ ] **Equipe de TI** executa 3 runbooks (restaurar arquivo, reiniciar Collabora, manutenção); ajuste o texto e insira as capturas em `docs/img/`.
- [ ] **Após 30 dias estáveis:** apagar os `tar.gz` semanais do NAS e arquivar o repositório antigo.

## Registro

### Preparação (2026-12-04)

- Fatos da produção levantados; `compose.yml` em `nextcloud:34.0.4-apache` e `/repo` em `backup_incremental` (PR #5).
- `restic check --read-data`: 119 snapshots, 13.269 packs lidos em ~40 min, `no errors were found`. Havia um lock órfão do `nxctl` de 2026-08-16 (processo morto; impedia `check`/`prune` desde então), removido com `restic unlock`. 669 packs não referenciados (backups interrompidos): ficam para o `prune` do Backrest.
- Hairpin: o DNS do AD resolve o domínio para o IP interno do servidor (os PCs da LAN não dependem de hairpin para HTTPS); do servidor, o IP público responde em 443. **Hairpin UDP a partir da LAN não testado** (necessário só para o Talk).
- LDAP: `ldap://` na porta 389, sem TLS (o AD tem 636 aberta). Fica para mudança própria, pós-migração.
- `hard` no `fstab` do `/mnt/backup`: aplicado com reboot (com o `postgres` antigo no ar, o remount continuava `soft`).

### Janela (2026-12-05, sábado; horários de Brasília)

- **Fase A (sem downtime):** Portainer CE removido (volume `portainer_portainer` guardado para rollback) e Portainer EE 2.39.1 com licença; `config.json` do Backrest com auth; stack `ops`. Rede `proxy` órfã (de 08/2026, sem labels) removida para o deploy passar. Login do Backrest confirmado pela API (401 sem autenticação).
- **01:39** manutenção ligada; `pg_dump -Fc` (82 MB, 276 tabelas com dados) em `/mnt/backup/postgresql/nextcloud_pre-migracao_05-12-2026.dump`.
- **01:40** stack antiga parada (`docker compose down`, sem `-v`).
- **01:47–01:48** snapshots `pre-migracao` (um por caminho, reaproveitando os pais do `nxctl`; ~7 min no total): `28c6ef97` (dados), `69e5784a` (config), `31784468` (volume do banco + dump). `certbot.timer` do host desativado.
- **02:33** stack `nextcloud` no ar: `versionstring` 34.0.4, `needsDbUpgrade: false`. LDAP, Collabora, Whiteboard e login de usuário do AD validados; `certbot renew --dry-run` ok.
- Achado: o certificado de `collabora.` estava **vencido desde 2026-11-02** (o certbot do host não o renovava); o container `certbot` o renovou na subida.
- **~02:45** manutenção desligada (downtime da migração: ~1h05).
- "Restaurações" criada só para o grupo `admin` (não existe grupo `TI` no Nextcloud).
- Backrest: o repositório exige `guid` (o Backrest reiniciava em loop sem ele; ver [backrest.md](backrest.md)).
- **03:00–05:04** primeiro backup do plano `nextcloud` (snapshot `1723fa9f`, ~2h03, em manutenção: caminhos novos obrigam a reler os dados). Hooks ok, `backup-diario` verde, webhooks chamados. Plano `desligar-manutencao`: ok.
- **Talk (passo 5) adiado** por decisão: containers `janus`, `coturn`, `signaling` e `nats` no ar e ociosos; nada configurado no Nextcloud.

### Pendências pós-janela

- Scan externo (seção Pós-migração), principalmente 9443, 9898 e 3001.
- Talk: hairpin UDP, passo 5 e teste de chamada.
- LDAPS; rotação da senha do restic e de `POSTGRES_PASSWORD` (spec §9.4).
- Avisos do admin que já existiam: OPcache cheio, `default_phone_region`, janela de manutenção, 34 erros antigos no log.
