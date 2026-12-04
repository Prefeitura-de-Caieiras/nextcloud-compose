# Upgrade do Nextcloud

O Renovate abre o PR; **nunca há merge automático** do Nextcloud. Um major por vez (ex.: 33 para 34; nunca pule). Os serviços `nextcloud` e `cron` usam a mesma tag em `compose.yml`.

## Antes

1. Leia as notas de versão e confira se os apps usados (Talk, Collabora, Whiteboard, user_ldap) são compatíveis.
2. Veja se o último backup noturno está verde (Backrest e push do Kuma).
3. **Revise `.trivyignore.yaml`.** As exceções expiram em **2027-01-03** (uma é um CRITICAL do apache2 na imagem do Nextcloud). Prefira subir a tag da imagem a renovar exceções; ao expirar, o job `trivy` volta a falhar. Só renove com justificativa e prazo curto.

## Fazer

1. PR com a nova tag (nos dois serviços). Espere `lint`, `compose`, `nginx`, `smoke`, `gitleaks` e `trivy` verdes.
2. Merge. O deploy acontece após o backup das 01:00. Para um major, prefira uma sexta ou sábado, e deixe o merge para antes de uma noite de backup confirmado.
3. Na manhã seguinte: `status.php`, "Visão geral" do admin (avisos), login do AD, Collabora, Talk. O Nextcloud executa o upgrade ao subir o container.
4. Se faltar passo manual (`occ db:add-missing-indices`, `occ maintenance:repair --include-expensive`), rode no console do container `nextcloud` (Portainer, como admin).

## Se der errado

Rollback de imagem sozinho **não** desfaz o upgrade do banco: o Nextcloud recusa iniciar com versão menor. Use [rollback-deploy.md](runbooks/rollback-deploy.md) para reverter o código e [recuperacao-desastre.md](recuperacao-desastre.md) para restaurar banco e config do snapshot anterior ao upgrade.
