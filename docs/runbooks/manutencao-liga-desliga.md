# Ligar e desligar a manutenção

## Quando usar
- O Nextcloud mostra "Modo de manutenção" fora do horário do backup (01:00 às 02:30 é normal).
- O monitor `status.php` do Uptime Kuma alerta com `"maintenance":false` ausente.

## Antes de começar
- Confirme que **não há backup em andamento**: abra o Backrest (`http://<IP_DO_SERVIDOR>:9898`) e veja em **Operations** se há um backup rodando. ![captura](img/backrest-operacoes.png)
- Se houver, aguarde o fim: a manutenção é desligada sozinha ao terminar.

## Passos
Para desligar uma manutenção que ficou presa:
1. No Portainer (`https://<IP_DO_SERVIDOR>:9443`), abra **Containers** e clique em `nextcloud`. ![captura](img/portainer-nextcloud.png)
2. Clique em **Console**, escolha o usuário `www-data` e clique em **Connect**. ![captura](img/portainer-console.png)
3. Digite `php occ maintenance:mode --off` e pressione Enter.
4. Para **ligar**: no mesmo console, `php occ maintenance:mode --on`. Ligue só quando o mantenedor pedir; sempre desligue ao fim.
5. Feche o console.

## Como saber que deu certo
`https://nextcloud.caieiras.sp.gov.br` abre o login normal e o Uptime Kuma volta a verde. O console responde `Maintenance mode disabled`.

## Se não der certo, chame:
O mantenedor. Diga a hora e se o backup da noite terminou com erro (ver [alerta de backup](alerta-backup.md)).
