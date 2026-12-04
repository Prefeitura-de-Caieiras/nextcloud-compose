# Como pedir uma mudança de configuração

## Quando usar
Você precisa de algo que não é operação do dia a dia: novo serviço, mudança de versão, porta, variável, limite de upload, domínio, ou qualquer alteração de configuração.

## Antes de começar
- A equipe de TI **opera** pelos painéis; a **configuração** muda só por PR no Git, feito pelo mantenedor. Não tente editar stacks ou variáveis pelo Portainer.
- Junte: o que mudar, por quê, e se é urgente.

## Passos
1. Escreva o pedido com: **o que** quer, **por quê**, **quando** (urgência) e quem é afetado.
2. Envie ao mantenedor pelo canal combinado (e-mail ou chamado). Se houver um canal de issues do repositório no GitHub, abra uma issue com o mesmo texto.
3. Aguarde a resposta. O mantenedor abre o PR, o CI valida e, após o merge, a mudança é aplicada **na madrugada seguinte**, depois do backup das 01:00.
4. Na manhã seguinte, confira o item pedido e o Uptime Kuma.

## Como saber que deu certo
A mudança pedida está disponível e todos os monitores do Uptime Kuma estão verdes.

## Se não der certo, chame:
O mantenedor. Se a mudança piorou o serviço, veja [o serviço caiu](servico-caiu.md); o mantenedor pode reverter (rollback).
