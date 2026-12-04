# Reiniciar o Collabora ou o Whiteboard

## Quando usar
Documentos do Office não abrem ou ficam travados na edição (Collabora), ou os quadros brancos não carregam (Whiteboard).

## Antes de começar
- Avise os usuários: quem estiver editando pode perder alterações não salvas.
- Acesso ao Portainer com seu usuário do time TI.

## Passos
1. Abra o Portainer em `https://<IP_DO_SERVIDOR>:9443` e entre em **Containers**. ![captura](img/portainer-containers.png)
2. Marque a caixa de `collabora` (documentos) ou `whiteboard` (quadros).
3. Clique em **Restart**. ![captura](img/portainer-restart.png)
4. Aguarde cerca de 1 minuto até o container aparecer como `running`.
5. No Nextcloud, abra um documento de teste (ou um quadro).

## Como saber que deu certo
O documento (ou o quadro) abre e permite editar. O monitor do Collabora no Uptime Kuma volta a verde.

## Se não der certo, chame:
O mantenedor. Envie as últimas linhas do **Logs** do container.
