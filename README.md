# Vigia de queda do ADV Flexx

Um vigia que fica **fora do servidor**. Se a VPS cair, ele percebe e o GitHub avisa por e-mail e, se você ligar, no celular.

> Este repositório é **público**. Por isso **nada secreto** pode entrar aqui: sem senha, sem chave, sem token. Só endereços públicos.

## O que ele faz

A cada 5 minutos, o GitHub roda o arquivo `vigia.sh`. Ele confere dois endereços:

- `https://app.advflexx.com.br/login`
- `https://advflexx.com.br/`

Para cada um, ele exige as três coisas:

1. A página responde **200** (tudo certo).
2. Dentro da página aparece um **texto fixo** que só existe nela. Assim ele não aceita uma página de erro que, por acaso, também responde 200.
3. O **certificado de segurança (o cadeado)** ainda tem pelo menos **10 dias** de validade.

Ele tenta até **3 vezes** (esperando 10 segundos entre elas, para não acusar queda por causa de uma troca rápida de versão do site) e cada tentativa espera no máximo **20 segundos**. Só então considera que caiu.

Se qualquer endereço falhar, a execução termina com **erro**. É esse erro que faz o GitHub mandar o aviso.

O app não tem uma rota própria de "saúde" (`/api/health` só redireciona para o login). Por isso o vigia olha a tela de login, que é a porta de entrada real dos clientes.

## Como o aviso chega

- **E-mail:** quando a execução falha, o GitHub envia um e-mail para o endereço da conta que ativou o agendamento (a conta que fez o último ajuste no horário do `vigia.yml`).
- **Celular:** instale o aplicativo **GitHub** e, nas configurações de notificação dele, ligue as notificações de **Actions** (execuções com falha).
- No site do GitHub: **Settings > Notifications > System > Actions**. Deixe marcado "Send notifications for failed workflows only" (só falhas), por e-mail e pelo aplicativo.

**O que não dá para garantir:**

- O e-mail depende da conta: caixa de spam, endereço errado ou notificação desligada, e ele não chega. Teste uma vez (veja abaixo) para ter certeza.
- Se o site ficar fora por horas, podem chegar **vários e-mails**, um por execução com falha.
- Quem avisa é o GitHub. Se o próprio GitHub tiver problema, o aviso atrasa.

## Limites (leia)

- **O agendador do GitHub atrasa.** O "a cada 5 minutos" é uma meta, não uma garantia. Em horários de pico, uma execução pode atrasar bastante (há relatos de 15 a 30 minutos ou mais) ou ser pulada. Conte com um aviso em **5 a 30 minutos**, não em 3 a 5. Se isso for pouco para o seu negócio, este vigia é só um paliativo: o certo é um serviço de monitoramento próprio (que confere de verdade a cada 1 a 5 minutos).
- **Desligamento em 60 dias:** em repositório público, o GitHub desliga os agendamentos depois de 60 dias sem atividade. Para evitar isso, o arquivo `mantem-vivo.yml` grava uma data em `ultimo-sinal.txt` **uma vez por mês**. Se um dia chegar um e-mail do GitHub dizendo que o agendamento foi desligado, entre em **Actions** e clique em **Enable workflow**. Isso funciona, mas **não foi provado** que o commit do robô conta como atividade para o GitHub. Por isso, todo mês, dê uma olhada na aba **Actions** e veja se há execuções recentes de "schedule". Se o vigia ficar mudo, **nenhum e-mail avisa** que ele parou.
- **O mantem-vivo precisa conseguir enviar o arquivo.** Se você ligar proteção na branch principal (exigir pull request ou aprovação), o envio do robô é barrado e o mantem-vivo falha (aí chega e-mail de falha dele). Deixe a branch principal sem essa regra, ou permita o robô.
- **O vigia vê o que um visitante vê.** A tela de login é uma página pronta (pré-gerada) que o servidor entrega, então ela pode abrir mesmo com o banco de dados ou o login com problema. Ele não prova que tudo dentro do sistema funciona, só que o site está de pé, com o certificado em dia.
- Nenhum teste feito no computador prova que o GitHub vai disparar sozinho. Isso só se confirma depois de publicado (veja "Primeiro teste").

## Primeiro teste, depois de publicar

1. Vá em **Actions > Vigia de queda > Run workflow**. Deixe o campo vazio e rode. Deve terminar **verde**.
2. Rode de novo, agora com o campo `urls` assim: `https://nao-existe.invalid`. Deve terminar **vermelho** (é uma queda de mentira).
3. Confira se o **e-mail** (e o aviso no celular) chegou. Se não chegou, ajuste as notificações antes de confiar no vigia.
4. Espere 15 a 30 minutos e veja se o GitHub rodou sozinho (aparece como "schedule" na lista).

## Como acrescentar um endereço

Abra o `vigia.sh` e ache a lista `ALVOS_PADRAO`. Acrescente uma linha no formato `'endereço|texto que sempre aparece nele'`:

```bash
ALVOS_PADRAO=(
  'https://app.advflexx.com.br/login|Acesse o painel do seu escrit'
  'https://advflexx.com.br/|<title>ADV Flexx'
  'https://novo.exemplo.com.br/|Texto fixo da página'
)
```

Escolha um texto que **não mude a cada atualização** do site (título ou frase fixa). Sem a barra `|`, ele só confere o 200 e o certificado.

Atenção: se alguém mudar a frase "Acesse o painel do seu escritório" na tela de login, ou o título da página inicial, o vigia vai acusar queda falsa a cada execução. Nesse caso, troque o texto na lista `ALVOS_PADRAO`.

## Como pausar

- **Pausa:** em **Actions > Vigia de queda**, clique nos três pontinhos e em **Disable workflow**. Para voltar: **Enable workflow**.
- **Parar de vez:** apague o arquivo `.github/workflows/vigia.yml` (e o `mantem-vivo.yml`, que não serve mais para nada sem ele).

## O que tem aqui

| Arquivo | Para quê |
|---|---|
| `vigia.sh` | A conferência em si (200, texto fixo, certificado, tempo). |
| `.github/workflows/vigia.yml` | Liga o vigia a cada 5 minutos e permite rodar na mão. |
| `.github/workflows/mantem-vivo.yml` | Uma vez por mês grava a data para o GitHub não desligar o vigia. |
| `ultimo-sinal.txt` | Aparece sozinho depois da primeira execução do mantem-vivo: só guarda a data. |
| `.gitattributes` | Obriga o fim de linha do Linux (LF). Sem isso, um arquivo salvo no Windows quebra o script. |

## Segurança, em uma frase

O campo `urls` é passado ao script por variável de ambiente (não colado no comando), o script só aceita endereços `http(s)://` com caracteres comuns, e o vigia não usa nenhuma ferramenta de terceiros além da `actions/checkout`, fixada pelo código completo do commit.
