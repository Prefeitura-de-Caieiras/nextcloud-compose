# O alerta de backup disparou

## Quando usar
Chegou e-mail de falha do Backrest, ou o Uptime Kuma mostra o monitor `backup-diario` vermelho (26h sem backup).

## Antes de começar
- Nunca apague snapshots nem mexa no repositório.
- Acesso ao Backrest (`http://<IP_DO_SERVIDOR>:9898`), Uptime Kuma e Portainer.
- Lembre: um deploy só acontece depois de um backup bem-sucedido; sem backup, as atualizações ficam paradas (isso é correto).

## Passos
1. No Backrest, abra **Operations** e veja o último backup do plano `nextcloud`. ![captura](img/backrest-operacoes.png)
2. Clique na operação com erro e leia a mensagem. Copie o texto para o mantenedor. ![captura](img/backrest-erro.png)
3. Verifique se o Nextcloud está em manutenção: abra `https://nextcloud.caieiras.sp.gov.br`. Se estiver, siga [desligar a manutenção](desligar-manutencao.md).
4. Se a mensagem citar `/repo` ou "permission denied/stale file handle", o NAS pode estar fora: peça à equipe do NAS para verificar se o compartilhamento de backup está no ar e com espaço livre.
5. Com o NAS ok e o Nextcloud fora de manutenção, **só se o mantenedor pedir**, clique em **Backup now** no plano `nextcloud` (fora do horário de uso). Atenção: um backup manual bem-sucedido desse plano também dispara qualquer deploy pendente. ![captura](img/backrest-backup-now.png)
6. Aguarde terminar (pode levar horas após uma falha longa). Veja **Operations**.

## Como saber que deu certo
A operação aparece como sucesso, o Nextcloud sai da manutenção sozinho e o `backup-diario` do Uptime Kuma fica verde.

## Se não der certo, chame:
O mantenedor, com a mensagem de erro e a hora. Se passarem 2 noites sem backup, trate como urgente.
