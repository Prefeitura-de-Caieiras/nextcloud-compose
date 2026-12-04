# nextcloud-compose — Design

Data: 2026-12-03
Status: aprovado (2026-12-03)

## 1. Intenção

Hospedar o Nextcloud da Prefeitura de Caieiras (`https://nextcloud.caieiras.sp.gov.br`) de forma **segura, estável, atualizada, com backups automáticos e CI/CD**, usando apenas **ferramentas consolidadas e bem documentadas**.

O repositório `nextcloud-compose` substitui, para fins de produção, o repositório atual `Prefeitura-de-Caieiras/nextcloud` (compose + utilitário Go `nxctl`). O `nxctl` deixa de fazer parte da produção e segue como projeto pessoal/hobby do mantenedor, fora deste escopo.

Motivação adicional: a equipe de TI da prefeitura **não tem conhecimento técnico em Linux e Docker**. Ela precisa conseguir **operar** o serviço por interfaces web, sem terminal. A **configuração** continua sob controle do mantenedor, via Git.

## 2. Contexto atual

- **Infraestrutura:** um único servidor de produção (`<IP_DO_SERVIDOR>`), atrás de NAT 1:1 com IP público `177.222.28.173`. Publica `nextcloud.caieiras.sp.gov.br` e `collabora.caieiras.sp.gov.br`. Não há homologação.
- **Volume:** cerca de 1 TB de dados de usuários; banco de ~300 MB. Sem uso à noite nem nos fins de semana.
- **Certificados:** emitidos e renovados pelo certbot (HTTP-01).
- **Usuários:** importados do Active Directory via LDAP (`<IP_DO_AD>`). A configuração do app `user_ldap` fica no banco do Nextcloud.
- **Backups existentes:** repositório restic em `/mnt/backup/restic`, com vários snapshots, e um `tar.gz` semanal dos dados (`scripts/backup_semanal.sh`).
- **Deploy:** manual.
- **Backups:** vão para o NAS QNAP `<IP_DO_NAS>` (administrado pela própria equipe, ~3 TB livres, **sem possibilidade de instalar software**), montado em `/mnt/backup`, no mesmo prédio. Não há cópia externa.
- **Stack atual:** nginx, Postgres 18, Redis 8, Nextcloud `stable-apache`, Collabora, Whiteboard, pgAdmin e ofelia (que executa o cron do Nextcloud). Dados dos usuários em `/mnt/nextcloud`, config do Nextcloud no volume `config`, banco no volume `database`. Certificados vêm do `/etc/letsencrypt` do host.

### Problemas conhecidos

1. **Portas expostas no host, fora do nginx/TLS:** 5432 (Postgres), 8090 (pgAdmin), 8080 (Nextcloud), 9980 (Collabora) e 3002 (Whiteboard). As portas publicadas pelo Docker contornam o ufw. Com NAT 1:1, elas podem estar **acessíveis pela internet**. Verificar e corrigir de imediato, antes deste projeto.
2. **Senhas no log:** o `nxctl` imprime todo o ambiente (`os.Environ()`), o que inclui `RESTIC_PASSWORD` e `POSTGRES_PASSWORD`. Os logs existentes devem ser verificados e as senhas rotacionadas.
3. **Backup que não para nos erros:** o processo continua mesmo após falhas. O dump do Postgres não entra no restic, e não há retenção (`forget`/`prune`) nem verificação (`check`).
4. **`backup_semanal.sh` quebrado para cron:** usa `docker exec -it`, que exige TTY.
5. **Imagens sem versão fixa:** `nginx` e `ofelia:latest`. Também há `PHP_MEMORY_LIMIT=200G`, um valor irreal.

## 3. Objetivos

- **G1. Stack declarada no Git:** produção sempre igual ao que está na branch `main`.
- **G2. Atualizações frequentes e seguras:** PRs automáticos de versão, validados por CI antes do merge.
- **G3. Deploy automático:** o merge na `main` chega à produção sem passos manuais.
- **G4. Backups automáticos e consistentes:** dados, config e banco; com retenção, verificação periódica, alerta em falha e restauração testada.
- **G5. Superfície de ataque mínima:** só 80/443 públicos, mais as portas do Talk aprovadas em §9.1; painéis apenas na rede interna; segredos fora do Git.
- **G6. Operação pela equipe de TI via web:** status, logs, reinício, modo de manutenção, backup e restauração.
- **G7. Runbooks em português** para quem nunca abriu um terminal.
- **G8. Homologação barata:** cada PR sobe a stack inteira com dados fictícios no CI.

## 4. Fora do escopo (non-goals)

- O `nxctl` e qualquer código próprio de aplicação.
- Cópia de backup fora do prédio. Registrada como **risco conhecido**, por falta de orçamento.
- Um segundo servidor físico de homologação.
- Alta disponibilidade (cluster, réplicas).
- Migração para Kubernetes ou para a arquitetura futura planejada.

## 5. Anti-objetivos (é falha mesmo que "funcione")

- Produção divergir do Git porque alguém editou a configuração pelo painel.
- Deploy que derruba a produção sem rollback ou sem backup prévio.
- Backup que falha em silêncio.
- Qualquer painel administrativo acessível pela internet.
- Segredos commitados ou impressos em logs.
- Algo que a equipe de TI precise do terminal para fazer no dia a dia.

## 6. Restrições

- Orçamento zero: apenas software livre e o plano gratuito do GitHub.
- Um único servidor, atrás de NAT. Nenhuma porta nova aberta para a internet, exceto as do Talk (TURN/mídia) aprovadas em §9.1.
- O NAS QNAP `<IP_DO_NAS>` é o único destino de backup. Ele só é acessível por compartilhamento (NFS/SMB): não roda software nosso.
- GitHub Free: o repositório será **público**, para ter proteção de branch e Actions sem limite de minutos. Portanto **nenhum segredo, IP interno sensível ou dado de usuário** pode ir para o Git.
- Os dados existentes (usuários, banco, config) precisam ser preservados na migração.
- Mantenedor único. Cada peça adicional é custo de manutenção.

## 7. Abordagens consideradas

| Abordagem | Como chega à produção | Trade-off | Decisão |
|---|---|---|---|
| A. Runner self-hosted do GitHub Actions | Job no servidor executa backup → pull → up → health check | Menos peças e histórico no GitHub; sem painel para a equipe; runner com acesso ao Docker (equivale a root) | Descartada |
| **B. Agente GitOps com painel (Portainer)** | O Portainer observa o repo e reaplica a stack | Painel web para a equipe operar; um serviço crítico a mais; backup pré-deploy e rollback precisam ser desenhados | **Escolhida**: a equipe de TI precisa de painel |
| C. `git pull` agendado (systemd) | Timer faz pull + `compose up` | Mais simples; sem visibilidade nem painel | Descartada |

Dentro de B, foi escolhido o **Portainer**, e não o Komodo, por ser mais amigável a não técnicos e ter documentação e comunidade maiores. Usamos a edição **BE com licença gratuita** (D6): ela traz RBAC (papel de operador) e suporte a bind mounts relativos ao repositório (`./proxy/...`) em stacks Git, que o CE não oferece.

## 8. Decisões do mantenedor

- **D1.** O `nxctl` sai da produção; usar apenas ferramentas consolidadas.
- **D2.** Deploy via agente GitOps com painel web (abordagem B).
- **D3.** **Painel para operar, Git para configurar.** A equipe vê status e logs, reinicia containers, liga e desliga a manutenção, dispara backups e restaura arquivos. Versões, portas, variáveis e serviços mudam **somente por PR**.
- **D4.** A cópia externa fica como risco conhecido, sem orçamento por ora.
- **D5.** Repositório **público** no GitHub Free.
- **D6.** **Portainer Business Edition com a licença gratuita (até 3 nós)**, e não o CE. O papel de operador impede a equipe de editar stacks e variáveis (D3 aplicado por permissão, e não só por combinação). Os segredos de produção ficam nas variáveis da stack no Portainer, visíveis só ao administrador (mantenedor).
- **D7.** **Política de atualização:**
  - merge automático só para patches dos serviços de apoio (Redis, nginx, Collabora, Whiteboard, painéis);
  - Nextcloud e Postgres, de qualquer tipo de versão, sempre passam pelo mantenedor;
  - deploys aplicam **fora do expediente, depois do backup noturno**.

## 9. Design

### 9.1 Componentes

| Componente | Papel | Acesso |
|---|---|---|
| nginx | Proxy reverso e TLS (configs atuais migradas) | Público 80/443 |
| certbot | Renovação automática dos certificados (HTTP-01) para `nextcloud.` e `collabora.`; recarrega o nginx | — |
| Nextcloud (`*-apache`, versão fixada) | Aplicação | Via nginx |
| Postgres 18 | Banco | Rede interna do Docker apenas |
| Redis 8 | Cache e locking | Rede interna do Docker apenas |
| Collabora, Whiteboard | Apps do Nextcloud | Via nginx |
| **coturn** | Servidor TURN/STUN do Nextcloud Talk (videochamadas atravessando NAT) | Público: 3478 TCP/UDP, 5349 TCP (TURNS) e faixa UDP de relay |
| **Talk High-Performance Backend**: signaling (`nextcloud-spreed-signaling`), Janus (SFU) e NATS | Reuniões de equipe: cada participante envia o vídeo uma única vez ao servidor, e não a todos | Signaling via nginx (WebSocket); Janus com faixa UDP pública de mídia; NATS só na rede interna |
| Cron do Nextcloud | `cron.php` a cada 5 min | — |
| **Portainer BE** (licença gratuita) | GitOps e painel de operação; segredos da stack | Rede interna apenas |
| **Backrest** (restic) | Backups agendados e restauração via web | Rede interna apenas |
| **Uptime Kuma** | Monitoramento e alertas | Rede interna apenas |
| pgAdmin | Mantido só se necessário; senão removido | Rede interna apenas |

**Regra:** nenhum serviço publica porta no host, exceto o nginx (80/443) e os painéis internos. Os painéis ficam presos ao IP da LAN, ou atrás do nginx com allowlist de `10.0.0.0/8`. Atenção: com NAT 1:1, **toda porta publicada no host fica exposta à internet**, a não ser que esteja presa a `<IP_DO_SERVIDOR>`/`127.0.0.1` ou bloqueada no firewall. Validar com um scan externo depois do deploy.

### 9.2 Estrutura do repositório (proposta)

```
compose.yml            # stack principal (Nextcloud e dependências)
compose.ops.yml        # Portainer, Backrest, Uptime Kuma (stack de operação)
proxy/                 # templates e snippets nginx (migrados)
.env.example           # todas as variáveis, sem valores secretos
renovate.json
.github/workflows/     # validação de PR
docs/runbooks/         # guias em português para a equipe de TI
docs/                  # arquitetura, migração, recuperação de desastre
```

### 9.3 Fluxo de mudança

1. Uma mudança nasce de duas formas: o **Renovate** abre um PR de versão de imagem, ou o mantenedor abre um PR manual.
2. O **GitHub Actions** valida o PR:
   - `docker compose config`;
   - lint de YAML e de nginx (`nginx -t` num container);
   - Trivy nas imagens, falhando em CVE crítica com correção disponível;
   - **homologação efêmera**: sobe a stack completa no runner, instala o Nextcloud com dados fictícios e verifica `status.php`, o login e o discovery do Collabora.
3. **Merge na `main`** (com proteção de branch e checks obrigatórios).
4. O **Portainer** detecta a mudança e reaplica a stack **somente na janela fora do expediente** (D7), depois do backup noturno. A forma de impor a janela fica para o construtor; uma opção é polling agendado, ou o Renovate só fazer merge dentro da janela.
5. **Backup pré-deploy:** precisa haver um snapshot recente antes de qualquer reaplicação. Como garantir isso fica para o construtor (§11); o requisito é que nenhum deploy rode sem backup das últimas N horas.
6. O **Uptime Kuma** confirma que o serviço está saudável. **Rollback** = reverter o commit na `main`, documentado em runbook.

**Nextcloud e Postgres** nunca têm merge automático (D7). Upgrades de versão maior do Nextcloud (um major por vez) e do Postgres (exigem dump e restore) seguem runbook próprio.

### 9.4 Backups

- **O que entra:** dados dos usuários (`/mnt/nextcloud`), volume de config do Nextcloud e **dump do Postgres** (`pg_dump`) gerado antes do snapshot.
- **Consistência:** como não há uso à noite, o modo de manutenção fica ligado durante o dump e o snapshot inteiros. Se qualquer passo falhar, a manutenção é desligada e o alerta é disparado. Nunca deixar o serviço preso em manutenção. O **primeiro snapshot completo** (~1 TB) deve rodar num fim de semana; os seguintes são incrementais.
- **Agenda inicial (ajustável):** diário fora do expediente. Retenção de 7 diários, 4 semanais e 12 mensais. `restic check` semanal, com `--read-data-subset` mensal.
- **Destino:** o **repositório restic existente**, mantido para preservar o histórico, num compartilhamento NFS do QNAP (SMB se NFS não for possível). `forget`/`prune` rodam no próprio servidor, via Backrest. Antes de adotá-lo:
  - `restic check --read-data` completo;
  - troca da senha com `restic key add` e `restic key remove`, porque ela pode ter vazado nos logs do nxctl.
- **Sem backup total com tar.** Cada snapshot do restic restaura sozinho (deduplicação por conteúdo), então o `tar.gz` semanal deixa de existir: ele custaria ~1 TB por semana sem proteção adicional. Contra corrupção do repositório, a defesa é: `check` periódico, snapshots do QNAP e, no futuro, um segundo repositório independente (`restic copy`).
- **Proteção contra ransomware no servidor:** como o NAS não roda software nosso, o append-only fica descartado. No lugar dele, usar **snapshots nativos do QNAP** na pasta compartilhada de backup, agendados e somente leitura para o servidor. Se o volume do QNAP não suportar snapshots, registrar como risco.
- **Capacidade:** ~1 TB de dados com deduplicação cabe nos ~3 TB livres. Remover os `tar.gz` semanais antigos depois de confirmar o repositório libera espaço. O Uptime Kuma, ou o próprio Backrest, alerta quando o espaço livre cair abaixo de 20%.
- **Alertas:** uma falha de backup notifica a equipe pelo Backrest; a ausência de backup bem-sucedido em mais de 26h é detectada pelo Uptime Kuma (push monitor).
- **Restauração testada:** procedimento documentado e ensaiado numa VM. A homologação efêmera do CI não alcança o AD nem o NAS: lá o teste usa usuários locais e dados fictícios.

### 9.5 Segurança

- Segredos nas variáveis da stack no Portainer (D6), nunca no Git. O `.env.example` no repo lista os nomes, sem valores. A cópia de recuperação dos segredos e da senha do restic fica num cofre a definir (§11). **Sem a senha do restic, o backup é irrecuperável.**
- Rotacionar as senhas que podem ter vazado nos logs do `nxctl`.
- Fechar as portas listadas em §2.1.
- Imagens com tag fixa (versão; digest opcional via Renovate).
- Branch `main` protegida; PRs com checks obrigatórios.
- Revisar os headers e o TLS do nginx; manter o HSTS.
- **Talk HPB:**
  - segredos próprios (`hashkey`, `blockkey`, segredo do backend Nextcloud ↔ signaling e segredo TURN compartilhado com o coturn) nas variáveis da stack;
  - Janus e NATS sem portas de administração expostas;
  - signaling só aceita o backend `https://nextcloud.caieiras.sp.gov.br`.
- **LDAP:** usar LDAPS (636), ou StartTLS, com o AD, se hoje a conexão é LDAP simples (389).
- **coturn:**
  - segredo compartilhado (`static-auth-secret`) igual ao configurado no Talk;
  - `external-ip=177.222.28.173` (só o IP público: com rede bridge, a forma `público/privado` faz o coturn anunciar o IP do container e liberar o IP privado como exceção ao `denied-peer-ip`);
  - `denied-peer-ip` para as faixas privadas (`10.0.0.0/8`, `172.16.0.0/12`, `192.168.0.0/16`, `127.0.0.0/8`), para que o relay não vire porta de entrada na rede da prefeitura;
  - `denied-peer-ip` também para `198.18.0.0/15`, multicast (`224.0.0.0/4`) e `240.0.0.0/4`; o IP público **não** entra (o Janus só anuncia `177.222.28.173:20000-20499` e os clientes em relay precisam alcançá-lo pelo coturn, ruling R21);
  - `no-tcp-relay` (sem alocações TCP, RFC 6062; o Talk usa relay UDP): impede que o relay alcance, via hairpin, as portas TCP da LAN (9443/9898/3001);
  - `no-cli`, sem portas de administração expostas;
  - TLS (TURNS em 5349) com o certificado do certbot;
  - faixa de relay UDP limitada (ex.: 49160–49200) e liberada no firewall.
- O Portainer tem acesso ao socket do Docker: interface só na LAN, usuários com perfil restrito, 2FA se disponível.

### 9.6 Painéis e equipe de TI

- **Portainer (papel de operador):** status, logs, reinício de containers e acionamento do modo de manutenção (por runbook ou console do container). Sem permissão para editar stacks ou variáveis.
- **Backrest:** ver snapshots, disparar backup e restaurar arquivos.
- **Uptime Kuma:** página de status e histórico de alertas.
- **Runbooks** (`docs/runbooks/`), em português e passo a passo com capturas de tela:
  - o serviço caiu;
  - usuário não consegue entrar (verificar primeiro o AD/LDAP);
  - videochamada não conecta ou trava com muitos participantes (verificar coturn e signaling);
  - reiniciar o Collabora ou o Whiteboard;
  - restaurar um arquivo apagado;
  - ligar e desligar a manutenção;
  - o alerta de backup disparou;
  - como pedir uma mudança de configuração.

### 9.7 Migração da produção atual

1. Corrigir e verificar o backup atual (manual, completo, restaurável) **antes** de tudo.
2. Preparar o novo repo e validar no CI.
3. Janela de manutenção: parar a stack antiga, subir a nova **reutilizando** os volumes e diretórios existentes (`/mnt/nextcloud`, volumes `config` e `database`) sem copiar dados, e validar.
4. Rollback da migração = parar a nova e subir a antiga (os dados não foram alterados de forma incompatível).
5. Arquivar o repo antigo após um período estável.

### 9.8 Riscos conhecidos

- **Sem cópia externa:** incêndio, roubo ou falha do prédio perdem produção e backup juntos. Mitigações sem custo: snapshots do QNAP e, opcionalmente, um HD externo rotacionado manualmente para fora do prédio.
- **Sem append-only:** um invasor com root no servidor consegue apagar o repositório restic; os snapshots do QNAP são a defesa.
- **Repositório público:** a topologia geral fica visível. Mitigado por não versionar IPs, segredos ou nomes de usuários.
- **Servidor único:** sem redundância.
- **Mantenedor único:** mitigado por documentação e runbooks.
- **Dependência do AD:** se `<IP_DO_AD>` cair, ninguém faz login. O Uptime Kuma monitora a porta LDAP do AD.
- **Repositório restic único:** se corromper, todos os snapshots vão juntos. Mitigado por `check` periódico e pelos snapshots do QNAP.

## 10. Critérios de sucesso

- Nenhuma mudança de configuração em produção fora do Git.
- O PR do Renovate é validado e, depois do merge, chega à produção sem passos manuais.
- Backup diário com sucesso, alertas funcionando e uma restauração completa ensaiada.
- Só 80/443 e as portas do Talk expostos publicamente (verificado com scan externo).
- A equipe de TI executa os runbooks sem ajuda.

## 11. Deixado para o construtor

- Mecanismo exato que garante o backup antes do deploy (§9.3.5).
- Como acionar o cron do Nextcloud (ofelia com tag fixa, container dedicado ou cron do host).
- Como impor a janela de deploy fora do expediente (§9.3.4).
- **Talk HPB:**
  - imagens separadas (`strukturag/nextcloud-spreed-signaling` + Janus + NATS) ou a imagem empacotada `ghcr.io/nextcloud-releases/aio-talk`, que já inclui signaling, Janus, NATS e coturn;
  - expor o signaling num caminho do vhost do Nextcloud (`/standalone-signaling/`, minha preferência: sem DNS nem certificado novos) ou num subdomínio próprio;
  - tamanho das faixas UDP de mídia e relay.
- Um teste de carga simples de chamada (ex.: 8–10 participantes) antes de anunciar o recurso.
- certbot em container ou mantido no host (hoje está no host).
- Canal de notificação (SMTP da prefeitura, Telegram, etc.).
- Onde guardar a cópia de recuperação dos segredos.
- Se o pgAdmin continua.
- Ordem de implementação em fases.
