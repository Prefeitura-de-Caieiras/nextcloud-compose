# Usuário não consegue entrar

## Quando usar
Um ou mais usuários não conseguem fazer login (senha recusada, erro ou tela em branco).

## Antes de começar
- Descubra se é **uma pessoa** ou **todas**. Se forem todas, comece por [o serviço caiu](servico-caiu.md).
- Os usuários vêm do Active Directory (AD). Senha e bloqueio de conta são resolvidos no AD, não no Nextcloud.
- O Nextcloud consulta o AD por **dois** controladores de domínio da configuração LDAP `s01`: um principal (`ldapHost`) e um backup (`ldapBackupHost`). Se o principal não responde, o Nextcloud passa sozinho para o backup e tenta o principal de novo a cada 15 minutos. Ninguém entra só se os **dois** caírem. Os nomes não ficam neste repositório, que é público. Para vê-los, rode no console do container `nextcloud` (passo 6):
  ```
  php occ ldap:show-config s01 | grep -E 'ldapHost|ldapBackupHost|ldapPort|ldapBackupPort'
  ```

## Passos
1. Abra o Uptime Kuma e veja o monitor **AD (LDAP)**. Se estiver vermelho, o AD está fora: avise o responsável pelo AD e siga o passo 6. ![captura](img/kuma-ad.png)
2. Se o AD estiver verde, peça à equipe do AD para confirmar que a conta do usuário não está bloqueada, desativada ou com a senha vencida.
3. Se a conta estiver normal no AD, tente o login do usuário em uma janela anônima do navegador, digitando o nome de usuário sem domínio.
4. Entre no Nextcloud com um admin e abra **Usuários**. Procure o usuário. Se ele estiver **desativado** ou ausente, anote o nome e avise o mantenedor. ![captura](img/nextcloud-usuarios.png)
5. Se só o aplicativo do celular ou do desktop falha, peça ao usuário para remover e adicionar a conta de novo.
6. **Ninguém entra e o Nextcloud mostra "erro interno do servidor":** os dois controladores configurados podem estar fora. No Portainer, abra o container `nextcloud`, clique em **Console**, escolha o usuário `www-data` e rode:
   ```
   php occ ldap:test-config s01
   ```
   Se não aparecer `The configuration is valid and the connection could be established!`, peça à equipe do AD um controlador de domínio que esteja no ar e troque o principal:
   ```
   php occ ldap:set-config s01 ldapHost <nome-completo-do-controlador>
   php occ ldap:test-config s01
   ```
   Para trocar o backup, use `ldapBackupHost` no lugar de `ldapHost`. O `test-config` só testa o principal. Avise o mantenedor sobre a troca.

## Como saber que deu certo
O usuário entra e vê seus arquivos.

## Se não der certo, chame:
O mantenedor, com o nome do usuário, a hora da tentativa e a mensagem exibida na tela. Não envie senhas.
