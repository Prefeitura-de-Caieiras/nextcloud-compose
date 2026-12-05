# Restaurar um arquivo apagado

## Quando usar
Um usuário apagou ou alterou um arquivo e a lixeira do Nextcloud e as versões do arquivo não resolvem.

## Antes de começar
- Anote o **caminho** completo, o **dono** e a **data** em que o arquivo ainda estava correto.
- Primeiro tente a lixeira e **Versões** do arquivo no Nextcloud (mais rápido).
- Acesso ao Backrest (`http://<IP_DO_SERVIDOR>:9898`) e ao Nextcloud com usuário do grupo `admin`.

## Passos
1. No Backrest, abra o plano `nextcloud` e a lista de **snapshots**. Escolha o mais recente **anterior** à data do problema. ![captura](img/backrest-snapshots.png)
2. Clique no snapshot e navegue em `/source/data` até a pasta do arquivo (dentro da pasta do usuário dono, `<usuario>/files/...`). ![captura](img/backrest-navegar.png)
3. Selecione o arquivo (ou a pasta) e clique em **Restore**. Em **Restore to path**, informe `/restores`. ![captura](img/backrest-restore.png)
4. Aguarde o fim. Em **Operations** deve constar a restauração como concluída.
5. No Nextcloud, entre com seu usuário do grupo `admin`. No armazenamento externo **Restaurações** (somente leitura, visível só ao grupo `admin`), encontre o arquivo. ![captura](img/nextcloud-restauracoes.png)
6. Copie o arquivo para o usuário: use **Mover ou copiar** para uma pasta que você tenha acesso e **compartilhe** com o usuário, ou baixe e envie para a pasta dele pelo compartilhamento. Combine com ele o destino final.
7. Quando o usuário confirmar, nada mais é necessário: avise o mantenedor, que limpa a pasta `Restaurações` (`/mnt/backup/restores`) depois da confirmação.

## Como saber que deu certo
O usuário abre o arquivo na pasta dele e o conteúdo é o esperado.

## Se não der certo, chame:
O mantenedor, com o caminho, a data e o snapshot escolhido. Não apague snapshots.
