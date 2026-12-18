# O serviço caiu

## Quando usar
O Nextcloud não abre, o Uptime Kuma alertou (`status.php`, Collabora, signaling) ou os usuários reclamam de erro.

## Antes de começar
- Acesso ao Uptime Kuma (`http://<IP_DO_SERVIDOR>:3001`) e ao Portainer (`https://<IP_DO_SERVIDOR>:9443`, usuário do time TI).
- Veja a hora: se for entre 01:00 e 02:30, pode ser o backup noturno em andamento (o serviço fica em manutenção de propósito). Veja [desligar a manutenção](desligar-manutencao.md) antes de mexer.

## Passos
1. Abra o Uptime Kuma e veja **quais** monitores estão vermelhos. ![captura](img/kuma-monitores.png)
2. No Portainer, abra **Containers** e veja os que não estão `running` ou `healthy`. ![captura](img/portainer-containers.png)
3. Se o `nextcloud` estiver em manutenção fora do horário do backup, siga [desligar a manutenção](desligar-manutencao.md).
4. Se `nginx` estiver parado ou reiniciando: selecione-o e clique em **Restart**. ![captura](img/portainer-restart.png)
5. Se `postgres` ou `redis` estiver com problema: **Restart** neles, aguarde 2 minutos e depois dê **Restart** no `nextcloud`.
6. Se só Collabora ou Whiteboard: siga [reiniciar Collabora/Whiteboard](reiniciar-collabora-whiteboard.md). Se for videochamada: [videochamada](videochamada.md).
7. Se todos os containers estão `running`/`healthy` mas o Nextcloud mostra "erro interno do servidor", a causa costuma ser o AD: siga [usuário não consegue entrar](usuario-nao-entra.md), passo 6.
8. Se algum container ficar reiniciando, abra-o, clique em **Logs** e copie as últimas 50 linhas para enviar ao mantenedor. ![captura](img/portainer-logs.png)

## Como saber que deu certo
Os monitores do Uptime Kuma voltam a verde e `https://nextcloud.caieiras.sp.gov.br` abre a tela de login.

## Se não der certo, chame:
O mantenedor, com os nomes dos containers vermelhos e as linhas de log.
