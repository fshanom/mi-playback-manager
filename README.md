# MI Playback Manager

Setlists e disparo do VS ao vivo, dentro do REAPER. Cada **região** do projeto é uma música:
você monta a ordem do show, vê quanto o set dura e quanto falta, deixa uma música em loop
e decide como cada uma termina: **para** e espera o GO, ou **emenda** direto na próxima.

Faz parte da família `mi-*` (com o `mi-stage-designer`, o `mi-content-manager`, o
`mi-studio-manager` e o `mi-visual-studio`), com a mesma identidade visual. É uma extensão
em Lua com ReaImGui: roda dentro do REAPER, sem servidor e sem login.

## Instalar

Passo a passo para quem vai instalar (Mac e Windows):
**[INSTALAR-MAC.md](INSTALAR-MAC.md)** e **[INSTALAR-WINDOWS.md](INSTALAR-WINDOWS.md)**.

Resumo: só precisa do REAPER 7+. O **ReaImGui** vai dentro do pacote; ReaPack e SWS não são necessários.
Os instaladores `instalar-mac.command` e `instalar-windows.bat` copiam a extensão para
`<pasta do REAPER>/Scripts/MI Playback Manager`, instalam o ReaImGui se faltar, ajustam com o REAPER
fechado as três preferências que o show precisa (com backup do `reaper.ini`) e abrem o REAPER rodando
`Instalar no REAPER.lua`, que registra as ações e abre a janela.

**Ícone na barra do REAPER:** ao abrir, o MI Playback deixa o selo da banda na lista de ícones. Clique com o
botão direito na barra > *Customize toolbar...*, escolha *MI Playback Manager* > *Set icon...* > `mi_playback`.

Para mandar para outra máquina: `./empacotar.sh` gera `dist/MI Playback Manager v<versão>.zip`, com os
instaladores e os dois guias em PDF (*Como instalar* e *Como usar*, feitos por `documentos/gerar.sh`).
Para levar o show inteiro para outro Mac (os dois apps, luz, telão e projeto), siga o
**[passo a passo do MI Stage Designer](https://github.com/fshanom/mi-stage-designer#passo-a-passo-o-show-em-outro-mac)**.

**Neste Mac (desenvolvimento)** a extensão roda direto de `~/DEV/mi-playback-manager` (as ações
já estão registradas daqui): mudar o código já vale da próxima vez que a janela abrir. Não
rode o instalador aqui, senão a lista de ações fica com duas cópias.

Rodar `MI Playback Manager` na lista de ações abre a janela; rodar de novo fecha. Ela pode ser
encaixada num docker do REAPER (arraste pela aba).

## Montar o set (tela MONTAR)

- **Regiões do projeto** (à esquerda): duplo clique adiciona no fim; arrastar põe na posição.
  *Adicionar as que faltam* põe todas, na ordem da timeline.
- **Setlist** (à direita): arraste as músicas para mudar a ordem. Botão direito numa música:
  ir para a região, subir/descer, repetir, anotações, remover.
- **No fim:** *Para* (o REAPER para no fim e espera o GO) ou *Emenda* (entra direto no
  começo da próxima, sem silêncio, mesmo que as regiões estejam longe na timeline).
- **Pausa:** tempo previsto depois de uma música que para (fala, afinação). Cinza = pausa
  padrão do setlist; botão direito volta ao padrão. Entra na conta da duração.
- **Loop:** a música começa em loop e repete a região até você soltar.
- **Pular:** fica no setlist mas não toca e não conta na duração (bom para "se der tempo").
- **Alvo:** quanto o set precisa durar. A tela mostra quanto passa ou sobra.
- **Anotações:** clique numa música e escreva no campo embaixo da tabela, em quantas linhas quiser
  (ex.: "troca de guitarra"). A barrinha ao lado do nome mostra quais têm anotação. Elas aparecem
  também na tela SHOW e no PDF.
- **Local e data:** embaixo do nome do setlist, em texto livre. Cada setlist tem os seus, e eles saem no topo dos PDFs.
- **Afinação e drop:** ao lado das anotações da música. *Drop* é quantos semitons o pedal desce (0 = sem drop).
  Aparecem no SHOW, também para a próxima música, e no PDF. Pôr a mesma música em outro setlist do projeto já
  traz os dois; depois disso, cada setlist tem os seus.
- **Pausas:** cada pausa aparece numa linha própria entre as músicas, com o tempo dela. Clique nela para anotar
  falas, afinação etc. No SHOW, a anotação fica no painel principal enquanto a próxima música espera o play.
- **Exportar PDF:** duas versões em A4, que ficam na pasta do projeto e abrem sozinhas.
  - *Palco (compacto):* letra grande, com as músicas, a afinação e o drop em destaque, os comentários e as pausas.
    A letra diminui para caber numa folha; se ficaria pequena demais, continua em outra. Música pulada não entra.
  - *Produção (completo):* também a duração, o BPM e o compasso do começo, quando cada música entra, como
    termina e o tempo total.
  - As duas usam a identidade da banda. A ITC Avant Garde vai dentro do PDF se estiver instalada no
    computador que exporta; sem ela, o texto sai em Helvetica (o logo e o título não mudam).
  - O arquivo é `Setlist - <nome> - <versão> - <data>.pdf`; exportar de novo no mesmo dia troca o anterior.
- Vários setlists por projeto (menu `···`): novo, duplicar, exportar em PDF, copiar como texto, excluir.

Os setlists ficam **dentro do projeto** (.RPP). Depois de mexer, salve o projeto (⌘S).

## No show (tela SHOW)

- **AGORA:** a música atual em letra grande, tempo decorrido e quanto falta, BPM e compasso,
  e como ela termina (PARA NO FIM, EMENDA, LOOP, ÚLTIMA).
- **A SEGUIR:** a próxima e como ela vai entrar.
- **Rodapé:** duração do set, quanto resta, a hora prevista de terminar, o tempo de palco
  (desde o primeiro GO) e a diferença para o alvo.
- Clicar numa música: **tocando**, ela vira a próxima (o show não para); **parado**, ela
  vira a atual.
- O botão grande faz o mesmo que o espaço: **GO** → **PAUSAR** → **CONTINUAR**. A pausa não
  conta como fim da música: a próxima, o loop e a emenda continuam valendo. Pausar com a
  emenda já armada e continuar ainda emenda certinho; ligar o LOOP durante a pausa também vale.

Os botões do show:

| Botão | Tecla | O que faz |
|---|---|---|
| **< ANTERIOR** | `←` | Parado ou pausado: volta uma música e deixa no começo dela. Tocando: muda qual vem depois (o show não para) |
| **DO COMEÇO** | `Home` | Toca a música atual de novo, do começo (tocando, pausado ou parado) |
| **PLAY / PAUSE** | `Espaço` | Parado: toca (de onde a música parou, ou do início). Tocando: pausa. Pausado: continua exatamente de onde parou |
| **PARAR** | `Esc` | Para na hora. O cursor fica onde parou, então o PLAY continua dali |
| **LOOP** | `L` | Liga/solta o loop da música atual |
| **PRÓXIMA >** | `→` | Parado ou pausado: avança uma música e deixa no começo dela. Tocando: muda qual vem depois |

O botão grande mostra o que vai acontecer: **PLAY**, **PAUSAR** ou **CONTINUAR**.

### Controlador MIDI (MIDI learn)

1. Clique em **MIDI** na barra de cima (abre a tela SHOW no modo de mapear).
2. Clique num botão (ele fica contornado, escrito *APERTE NO CONTROLE…*) e aperte o botão,
   pad ou pedal do controlador. Pronto: embaixo do botão aparece o que foi mapeado
   (ex.: `MIDI CC 20`). Repita para os outros e clique **PRONTO** (ou `Esc`).
3. Botão direito em qualquer botão do show: ver, aprender de novo ou esquecer o MIDI dele.

- Vale nota, CC (dispara com valor ≥ 64, então botões que mandam 127/0 disparam uma vez por
  toque) e program change, cada um com o canal.
- Cada mapeamento é do **dispositivo** onde foi aprendido (pelo nome). O MIDI que o próprio
  projeto gera e volta pelo *REAPER Loopback* ou pelo *IAC* (ex.: a track de luz) é ignorado
  no aprender e nunca dispara um botão.
- O mapa vale para todos os projetos (o controlador é o mesmo) e só funciona com a janela
  aberta. Se nada chega, ligue a entrada do controlador em *Preferences → MIDI Devices*.
- A mesma mensagem não fica em dois botões: aprender de novo tira do botão antigo.
- **Deixe desligado** *Preferences → Audio → Close audio device when stopped and application
  is inactive*. Ligado, o REAPER fecha o áudio quando fica parado com outro app na frente
  (ex.: o Stage Designer), e aí o controlador não dispara o PLAY. A checagem avisa e tem
  botão para desligar.

Com a tela SHOW em foco, o teclado é só do MI Playback (o espaço não chega no REAPER, para
não disparar duas vezes). Na tela MONTAR os atalhos do REAPER funcionam normalmente.

### Atalhos globais pela lista de ações (alternativa ao MIDI learn)

As ações `MI Playback - GO / GO, pausa e continua / Do começo / Parar / Próxima / Anterior /
Loop / Início da música` mandam o comando para a janela. A `GO` só dispara (nunca pausa), boa para
o pedal; a `GO, pausa e continua` faz o mesmo que o espaço. No *Actions*, selecione a ação → *Add…* → aperte o pedal/pad para
aprender a nota MIDI. Funcionam com o REAPER em qualquer janela.
Se a janela estiver fechada, só o **Parar** funciona (por segurança ele sempre para).

## Pedalboard (janela MI Pedalboard)

Troca os patches da Valeton GP-200 junto com a música. Cada troca é um item MIDI na faixa
**PEDALBOARD**, e quem manda é o próprio REAPER: funciona em qualquer computador com o projeto e
o dongle, mesmo com as janelas fechadas. A exceção é o play, loop ou pulo com efeitos programados: aí o Playback Manager ou a
MI Pedalboard precisa estar aberta, para pôr os blocos no estado certo depois que o patch carrega.

- **Abrir:** botão **PEDALBOARD** no MI Playback, ou `MI Pedalboard` na lista de ações.
- **Marcar:** ponha o cursor onde o patch muda e clique no preset. Clicar em cima de uma troca
  que já existe muda o patch dela. A faixa é criada na primeira troca.
- **Escolha a música** no alto da janela PROGRAMAR. As partes dela (os markers do projeto) aparecem na lista.
- **Por parte:** escolha o patch ao lado de cada marker. Sem escolha, continua o patch anterior.
- **No play:** dê play (espaço) e clique num patch, ou use as teclas 1 a 8. A troca entra naquele ponto exato,
  sem encaixar no compasso e sem mexer nas outras. Parado, o clique só testa. *Desfazer* tira a última.
- **Efeitos (módulos):** os 10 blocos da GP-200. Botão claro = ligado. Cada clique troca (teclas Q a P) e fica gravado: tocando, na hora;
  parado, onde está o cursor. O 1º clique faz o contrário do patch (desliga o que ele traz ligado, liga o que
  não traz) e o 2º devolve; sem o 2º, vai até o fim da música ou até o próximo trecho dele. Clicar duas vezes no
  mesmo lugar tira. O que cada patch traz ligado vem do *ESCANEAR PEDALBOARD*: mudou o patch na pedaleira,
  escaneie de novo. Ficam na pasta PEDALBOARD CTL. O CTL não entra: a GP-200 o inverte a cada mensagem.
- **Volume:** tocando, arraste e o movimento fica gravado. Parado, a mudança entra no cursor, na hora ou deslizando
  em 1, 2 ou 4 compassos. Vale até a próxima mudança ou a próxima troca de patch; *DO PATCH* volta ao volume salvo.
  Usa o knob 3 da GP-200, que precisa estar no volume do patch. Ao parar, o REAPER zera esse knob e o programa
  devolve o volume: deixe o Playback Manager ou a MI Pedalboard aberta no show.
- **Knobs 1 e 2:** a barra de cada um aparece sozinha nos patches em que o knob controla alguma coisa (isso se escolhe
  na GP-200; salve o patch e escaneie de novo). Na primeira vez, clique em *MEDIR O KNOB*, com o dongle e o cabo USB
  ligados e a música parada: o pedalboard fica mudo por um segundo. Depois funciona como o volume, sem o cabo.
- **Editar à mão:** cada controle tem a sua faixa dentro da pasta *PEDALBOARD CTL* (PRE, DLY, VOLUME...). Dá para arrastar,
  aparar, cortar, copiar e colar os itens; colado na faixa errada, ele vai sozinho para a certa. Em volume e knobs, dá
  também para mexer nos pontos no editor MIDI. Nos blocos, o que conta é o tamanho do item: o MIDI de dentro é refeito.
  Faça isso com a MI Pedalboard aberta, e deixe a pasta acima da faixa *PEDALBOARD*.
- **Os patches da música:** até 8. A janela sugere os que ela já usa e os que têm o nome dela; *+ Patch* põe
  outro e o botão direito muda ou tira.
- **Mexer:** arraste, copie, corte ou apague os itens no REAPER, como qualquer outro. Com a janela
  aberta, cada item se estica sozinho até a próxima troca ou até o fim da música.
- **Presets:** *+ Novo*, ou botão direito para editar e excluir. Mudar o patch de um preset muda
  todas as trocas dele. A lista vai dentro do projeto. Um projeto sem lista já abre com a última
  usada no computador ou, na falta dela, com os 23 patches do show (`lib/patches_gp200.lua`).
- **Escanear pedalboard** lê os nomes dos patches da GP-200 e mostra a lista antes de importar. Precisa
  do cabo USB (o dongle não serve), com a entrada e a saída *GP-200* ligadas em *Preferences → MIDI
  Devices*, a música parada e o programa da Valeton fechado. Só lê: nada muda no pedalboard. Quem já
  está na lista mantém o nome daqui, a não ser que você marque para trocar. O ⌘Z não desfaz a lista.
  Antes de ler, reabre os aparelhos MIDI, para achar a GP-200 mesmo ligada depois do REAPER.
- **Reconectar MIDI** (em *Ajustes*, ou junto do aviso de saída que falta): ligou o dongle ou a pedaleira com o REAPER
  já aberto? Clique aqui, com a música parada, em vez de reabrir o REAPER.
- **COMANDOS** testa o que mais a GP-200 aceita por MIDI: CTL 1 a 8 (cada clique inverte), liga/desliga de cada módulo, volume,
  knobs e expressão. Vai direto para a pedaleira, sem gravar nada no projeto.
- **Testar** manda o patch na hora, sem marcar nada. Sai pela saída escolhida (o dongle),
  a mesma das trocas do show; não precisa do cabo USB.
- **O Testar não troca?** O receptor sem fio só ouve um por vez: se o Mac estiver conectado nele por
  Bluetooth, o dongle não chega no pedalboard. Desconecte o MidiPortA no Bluetooth do Mac (o Chocolate pode ficar). As duas janelas avisam quando
  isso acontece.
- **Outro computador:** ligue a saída do dongle em *Preferences → MIDI Devices* (*Enable output*). O
  projeto guarda a saída por número, que muda de um computador para outro; com o MI Playback ou a
  MI Pedalboard aberta, a faixa é apontada para a saída certa pelo nome.
- **Comece cada música com uma troca.** Sem ela, o REAPER repete a última troca que vier antes na
  linha do tempo, mesmo de outra música.
- Num loop que passa pelo começo de uma troca, o patch é mandado de novo a cada volta.
- **Adiantar a troca de patch** (em AJUSTES, 40 ms): o patch sai antes do ponto marcado, para o som novo chegar na hora.
  Os itens não saem do lugar. Uma troca colada no fim da música anterior não é adiantada, para não vazar nela.
- **BPM** (no botão da saída) vem desligado: ao parar, o REAPER manda BPM 0 para o pedalboard.

## Como a transição é garantida

Quem para, repete e emenda é o **próprio REAPER**, com precisão de amostra; o script só deixa
o transporte preparado para o que vem a seguir:

| Fim da música | O que o MI Playback deixa armado |
|---|---|
| Para | loop points = região, repeat desligado. Com *Stop playback at end of loop if repeat is disabled*, o REAPER para exatamente no fim da região. |
| Loop | loop points = região, repeat ligado. |
| Emenda | loop points = região e, 4 s antes do fim, `GoToRegion(próxima)`: o smooth seek do REAPER pula para o início da próxima exatamente no fim da região (o pulo pendente vence a parada). Se a próxima já começa onde a atual termina (ex.: Movediça → Anestesiado), os loop points ficam limpos e a timeline segue sozinha. |

Medido no REAPER 7.66 desta máquina, na sessão Show OQPF (master mudo): parada, loop e
emenda sem costura, com erro abaixo de 5 ms (o limite da medição).

Consequências importantes:

- **Se o script travar no meio do show, nada toca a música errada.** As paradas são do
  REAPER; numa emenda que não chegou a ser armada, o REAPER só para no fim da região. Quando
  o script volta, o plano B entra na próxima na hora e mostra um aviso.
- **Com a emenda armada (últimos 4 s), a troca para *Para* fica travada.** O REAPER não
  deixa desfazer um pulo pendente sem parar o transporte. Trocar a próxima e ligar o LOOP
  continuam funcionando até o último instante.

A **checagem** (rodapé da tela MONTAR, resumida na SHOW) avisa regiões que sumiram, nomes
de região repetidos e preferências do REAPER que atrapalham as transições, com botão para
consertar.

O play do REAPER (barra de espaço na timeline, outra superfície de controle) também é
acompanhado: o MI Playback adota a música onde o cursor está e prepara o fim dela.
Tocando fora de qualquer música do setlist (passagem de som), ele não mexe em nada.

### Convivência com o MI Stage Designer

O MI Playback manda por MIDI a música atual, a próxima, pausa ou parada e o setlist inteiro, e o
REAPER manda o clock: a luz segue a música disparada aqui. Sem isso, o Stage Designer usa a
interface web do REAPER. As músicas são ligadas pelo nome da região: evite duas com o mesmo nome
(a checagem avisa). Os botões da tela de show do Stage Designer (play, pausa, parar, do começo,
anterior, próxima e escolher a música) chegam aqui pela interface web do REAPER, e só com esta
janela aberta. Para ligar o MIDI, uma vez só:

1. No Mac, *Configuração de Áudio e MIDI → Estúdio MIDI → Driver IAC*: crie a porta **MI Show**.
2. No REAPER, *Preferences → MIDI Devices*: habilite a **saída** MI Show com *Send clock/SPP* e
   deixe a **entrada** MI Show desligada.

Sem essa saída nada muda no show. Se ela já foi usada e sumir, a checagem avisa.

## Desenvolvimento

```
MI Playback Manager.lua   janela: laço principal, troca de projeto, comandos das ações
Instalar no REAPER.lua    dentro do REAPER: registra as ações, confere o ReaImGui e as preferências, abre a janela
instalar-mac.command      instalador do Mac (copia, ajusta o reaper.ini com backup, abre o REAPER)
instalar-windows.bat/.ps1 instalador do Windows (o .bat chama o .ps1; .ps1 em UTF-8 com BOM e CRLF)
empacotar.sh              gera o zip de instalação a partir do último commit
INSTALAR-*.md             passo a passo de instalação
documentos/               guias em PDF com a identidade da banda (.html + guia.css; gerar.sh faz os PDFs)
extensoes/                ReaImGui que vai no pacote (binários fora do git; empacotar.sh baixa e confere)
acoes/                    ações avulsas para pedal/MIDI/atalho (usam lib/comando.lua)
lib/motor.lua             transporte do show: GO, parada, loop, emenda, plano B, contas do set
lib/regioes.lua           lê as regiões (GUID, nome, número) e acha a região de cada item
lib/dados.lua             setlists guardados no projeto (ProjExtState, JSON)
lib/midi.lua              MIDI learn: lê as entradas, aprende e dispara os botões
lib/mapa.lua              partes (markers), compassos e andamento de cada música, para o MI Stage Designer
lib/mishow.lua            conta ao MI Stage Designer o estado do show e o setlist (SysEx na saída MI Show)
lib/ui.lua                telas SHOW e MONTAR
lib/tema.lua              cores e fontes da identidade
lib/json.lua, util.lua    JSON mínimo; tempo, caixa alta com acento, uid
lib/gp200.lua             leitura dos nomes dos patches da GP-200 por USB
testes/teste_motor.lua    testes do motor contra um transporte simulado
```

Testes (não tocam no transporte de verdade; o resultado vai para `testes/resultado.txt`):

```sh
/Applications/REAPER.app/Contents/MacOS/REAPER -nonewinst "$PWD/testes/teste_motor.lua"
cat testes/resultado.txt
```

Cada item do setlist guarda o **GUID** da região (e o nome e o número como reserva), então
renomear ou renumerar regiões no REAPER não quebra o setlist.

## Identidade visual

Segue o guia em `~/memorias-idoneas-identidade/GUIA-DE-IDENTIDADE.md`: fundo Funeral
(`#111314`), texto Diagnóstico (`#E8E3D1`), cinzas de apoio, destaque por inversão
creme/preto, ITC Avant Garde (Medium nos textos, Demi nos rótulos, Bold no nome da música).
Sem a fonte instalada em `~/Library/Fonts`, cai na fonte do sistema.

> ⚠️ **Licença da fonte:** a ITC Avant Garde é comercial. Aqui ela só roda localmente, para uso da banda.
