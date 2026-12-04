# Usuário não consegue entrar

## Quando usar
Um ou mais usuários não conseguem fazer login (senha recusada, erro ou tela em branco).

## Antes de começar
- Descubra se é **uma pessoa** ou **todas**. Se forem todas, comece por [o serviço caiu](servico-caiu.md).
- Os usuários vêm do Active Directory (AD). Senha e bloqueio de conta são resolvidos no AD, não no Nextcloud.

## Passos
1. Abra o Uptime Kuma e veja o monitor **AD (LDAP)**. Se estiver vermelho, o AD está fora: avise o responsável pelo AD; ninguém entra até voltar. ![captura](img/kuma-ad.png)
2. Se o AD estiver verde, peça à equipe do AD para confirmar que a conta do usuário não está bloqueada, desativada ou com a senha vencida.
3. Se a conta estiver normal no AD, tente o login do usuário em uma janela anônima do navegador, digitando o nome de usuário sem domínio.
4. Entre no Nextcloud com um admin e abra **Usuários**. Procure o usuário. Se ele estiver **desativado** ou ausente, anote o nome e avise o mantenedor. ![captura](img/nextcloud-usuarios.png)
5. Se só o aplicativo do celular ou do desktop falha, peça ao usuário para remover e adicionar a conta de novo.

## Como saber que deu certo
O usuário entra e vê seus arquivos.

## Se não der certo, chame:
O mantenedor, com o nome do usuário, a hora da tentativa e a mensagem exibida na tela. Não envie senhas.
