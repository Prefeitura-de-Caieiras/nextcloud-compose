# Desligar a manutenção

## Quando usar
- O Nextcloud mostra "Modo de manutenção" fora do horário do backup (01:00 às 02:30 é normal), ou
- o monitor `status.php` do Uptime Kuma está vermelho porque `"maintenance":false` não aparece.

Ligar a manutenção não é tarefa da equipe: só o mantenedor faz.

## Antes de começar
- Confirme que **não há backup em andamento**: abra o Backrest (`http://<IP_DO_SERVIDOR>:9898`) e veja em **Operations** se há um backup rodando. ![captura](img/backrest-operacoes.png)
- Se houver, aguarde o fim: a manutenção é desligada sozinha ao terminar.
- **Não use "Backup now" no plano `nextcloud`** para isso. Use somente o plano `desligar-manutencao`.

## Passos
1. No Backrest, abra o plano `desligar-manutencao`. ![captura](img/backrest-plano-desligar.png)
2. Clique em **Backup now**.
3. Aguarde a operação terminar em **Operations** com sucesso (poucos segundos).
4. Abra `https://nextcloud.caieiras.sp.gov.br` e o Uptime Kuma.

## Como saber que deu certo
O site abre o login normal e o monitor `status.php` do Uptime Kuma volta a verde.

## Se não der certo, chame:
O mantenedor. Diga a hora, se o backup da noite terminou com erro (ver [alerta de backup](alerta-backup.md)) e a mensagem da operação com erro no Backrest.
