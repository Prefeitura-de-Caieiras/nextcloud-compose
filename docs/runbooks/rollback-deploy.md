# Rollback de deploy (mantenedor)

## Quando usar
Um deploy (após merge) quebrou o serviço e é preciso voltar a configuração anterior.

## Antes de começar
- Documento do **mantenedor**: usa Git e GitHub. A equipe de TI não executa estes passos.
- Rollback de imagem **não desfaz** upgrade de banco do Nextcloud ou do Postgres; nesses casos veja [upgrade-nextcloud](../upgrade-nextcloud.md) e [recuperação de desastre](../recuperacao-desastre.md).
- Acesso de admin ao Portainer e permissão de merge no repositório.

## Passos
1. Identifique o commit do merge problemático: `git log --oneline main`.
2. Crie a branch e reverta: `git revert <sha>` (use `-m 1` se for commit de merge) e abra o PR.
3. Aguarde os checks e faça o merge do PR.
4. **Dispare o webhook manualmente** no Portainer: em **Stacks**, abra a stack afetada (`nextcloud` ou `ops`), em **GitOps updates** use **Pull and redeploy**. ![captura](img/portainer-pull-redeploy.png)
5. Urgência na mesma noite: antes do passo 4, rode **Backup now** no Backrest e aguarde terminar com sucesso. Depois dispare o redeploy. Sem urgência, deixe o próximo backup das 01:00 chamar os webhooks.
6. Confira no Uptime Kuma e em `status.php`.

## Como saber que deu certo
A stack volta à configuração anterior (data do último deploy atualizada no Portainer) e os monitores ficam verdes.

## Se não der certo, chame:
Restaure do último snapshot válido: [recuperacao-desastre.md](../recuperacao-desastre.md).
