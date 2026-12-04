# Videochamada não conecta ou trava

## Quando usar
Chamadas do Talk não conectam, ficam sem áudio/vídeo ou travam com muitos participantes.

## Antes de começar
- Descubra quem é afetado: só quem está fora da prefeitura (4G, casa), só quem está na rede interna, ou todos.
- Peça a um participante para recarregar a página do Talk (Ctrl+F5) antes de tudo.

## Passos
1. No Uptime Kuma, veja os monitores **signaling** e **coturn**. ![captura](img/kuma-talk.png)
2. No Portainer, abra **Containers** e confirme `signaling`, `nats`, `janus` e `coturn` em `running`. ![captura](img/portainer-talk.png)
3. Se o `signaling` estiver vermelho: clique nele, abra **Logs** para anotar o erro e depois **Restart**. Faça o mesmo com `nats` e `janus`, nessa ordem, se continuar.
4. Se só o `coturn` estiver com problema (falha de quem está fora da rede): **Restart** nele. ![captura](img/portainer-restart.png)
5. Aguarde 1 minuto e teste uma chamada de dois participantes, um de dentro e outro fora da prefeitura (celular em 4G).
6. Se só a rede interna falha, e fora funciona, o problema é a rede da prefeitura (NAT/firewall): chame o responsável pela rede e o mantenedor.

## Como saber que deu certo
Os dois participantes se ouvem e veem. O Uptime Kuma mostra `signaling` e `coturn` verdes.

## Se não der certo, chame:
O mantenedor, com: quem falhou (dentro/fora), horário, número de participantes e as linhas de log do `signaling` e do `coturn`.
