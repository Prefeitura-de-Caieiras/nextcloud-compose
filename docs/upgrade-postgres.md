# Upgrade do Postgres

O Renovate **não** propõe majors do Postgres (regra desativada); patches/minors exigem revisão do mantenedor. Um major (ex.: 18 para 19) não troca de imagem sobre o mesmo volume: exige dump e restore. Janela de fim de semana.

1. Backup manual no Backrest e confirme o sucesso (contém `nextcloud.dump`).
2. Ligue a manutenção (caminho do mantenedor: console do container `nextcloud` no Portainer como admin, `php occ maintenance:mode --on`; para desligar depois, o mesmo com `--off`).
3. Gere um dump extra: `docker exec postgres pg_dump -U <POSTGRES_USER> -Fc <POSTGRES_DB> > /root/pre-upgrade.dump`. Confira que não está vazio.
4. Pare a stack `nextcloud` pelo Portainer. Renomeie o volume antigo guardando-o (crie `nextcloud_database_old` copiando o conteúdo) e crie um `nextcloud_database` vazio.
5. PR com `postgres:<novo major>` (e o `volumes:` de `compose.yml` se o caminho de dados mudar). Merge e reaplique (webhook ou **Update the stack**).
6. Com só o Postgres novo de pé: `pg_restore -U <POSTGRES_USER> -d <POSTGRES_DB> --no-owner /root/pre-upgrade.dump`.
7. Suba o restante, desligue a manutenção e valide: `status.php`, login, arquivos, Talk.
8. Mantenha o volume antigo por 30 dias. Rollback: reverter o PR e voltar o volume antigo.

Teste o procedimento antes numa VM com um dump real.
