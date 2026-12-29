# Instalar o MI Playback Manager no Windows

Leva uns 10 minutos. Só precisa de internet para o ReaPack e o ReaImGui (passos 1 e 2).

**Você vai precisar de:**

- REAPER 7 ou mais novo (64 bits), instalado e aberto pelo menos uma vez;
- o arquivo `mi-playback-manager-v….zip` da versão mais nova.

> Já tem o ReaPack e o ReaImGui? Pule direto para o **passo 3**.
> Na dúvida, siga tudo: o instalador confere e avisa o que falta.

---

## 1. Instalar o ReaPack (se ainda não tem)

Como saber: no REAPER, se o menu **Extensions** tem **ReaPack**, você já tem. Pule para o passo 2.

1. Em <https://reapack.com>, baixe o arquivo para **Windows 64-bit** (`reaper_reapack-x64.dll`).
2. No REAPER: **Options → Show REAPER resource path in explorer/finder**. Abre uma pasta no Explorer.
3. Copie o arquivo baixado para a pasta **UserPlugins** dessa pasta.
4. Feche e abra o REAPER. Aceite a mensagem de boas-vindas do ReaPack.

## 2. Instalar o ReaImGui (obrigatório)

1. **Extensions → ReaPack → Browse packages**.
2. No campo de busca, digite **ReaImGui**.
3. Botão direito em **ReaImGui: ReaScript binding for Dear ImGui** → **Install**.
4. Clique em **Apply**, espere terminar e **reinicie o REAPER**.

Opcional: o **SWS** (<https://www.sws-extension.org>) deixa a janela consertar preferências
com um clique. Não é obrigatório: o instalador já ajusta tudo o que o show precisa.

## 3. Rodar o instalador

1. Botão direito no zip → **Extrair tudo…** → **Extrair**. Aparece a pasta **mi-playback-manager**.
   (Não rode o instalador de dentro do zip sem extrair: não funciona.)
2. No REAPER, **salve o projeto (Ctrl+S) e feche o REAPER** (o instalador ajusta preferências
   que o REAPER só aceita fechado).
3. Dentro da pasta, dê duplo clique em **instalar-windows.bat**.

   **Se aparecer "O Windows protegeu o computador"** (tela azul do SmartScreen): clique em
   **Mais informações** → **Executar assim mesmo**.

4. Uma janela preta mostra 5 passos, com **[ok]** verde no que deu certo:
   - **Conferindo**: acha o REAPER e a pasta dele. Se o REAPER estiver aberto, pede para fechar.
   - **Copiando a extensão**: para `Scripts\MI Playback Manager`, na pasta do REAPER.
   - **Preferências do REAPER**: liga o que as transições do show precisam (parar no fim do
     loop, smooth seek até o fim da região, não fechar o áudio em segundo plano). Antes de mudar,
     guarda uma cópia: `reaper.ini.antes-mi-playback-…`.
   - **Extensões**: confere ReaImGui, ReaPack e SWS.
   - **Registrando no REAPER**: abre o REAPER sozinho.
5. No REAPER, aparece uma janela com o resumo:
   - se perguntar **"Aplicar agora?"** sobre configurações → **Sim**;
   - **"Abrir o MI Playback Manager agora?"** → **Sim**.
6. Volte na janela preta e aperte qualquer tecla para fechar.

Pronto. Pode apagar o zip e a pasta extraída: a extensão ficou dentro da pasta do REAPER.

### REAPER portátil (instalado numa pasta própria, ex.: num pendrive)

O instalador procura o REAPER normal (pasta `%APPDATA%\REAPER`). Para o portátil:

1. Na pasta **mi-playback-manager**, clique na barra de endereço do Explorer, digite `cmd` e Enter.
2. Na janela preta, digite (trocando pelo caminho da pasta do seu REAPER portátil):

   ```
   instalar-windows.bat -Recursos "D:\REAPER"
   ```

## 4. Deixar a janela à mão

- **Abrir/fechar:** **Actions → Show action list**, busque **MI Playback Manager** → **Run**.
  Rodar de novo fecha.
- **Atalho de teclado:** na mesma lista, selecione a ação → **Add…** e aperte a tecla.
- **Botão na toolbar:** botão direito na toolbar → **Customize toolbar…** → **Add** → busque
  *MI Playback Manager*.
- **Encaixar:** arraste a aba da janela para um docker do REAPER.

## 5. Ligar o controlador MIDI

1. **Options → Preferences** (Ctrl+P) → página dos dispositivos MIDI (**MIDI Inputs**; em
   versões antigas, **MIDI Devices**). Duplo clique no controlador → marque **Enable input**.
2. Na janela do MI Playback, clique em **MIDI** (barra de cima).
3. Clique num botão (ANTERIOR, DO COMEÇO, PLAY / PAUSE, PARAR, LOOP, PRÓXIMA) e aperte o
   pad/botão/pedal do controlador. Embaixo do botão aparece o que ficou mapeado. Repita.
4. Clique em **PRONTO**.

Embaixo do modo MIDI aparece **"Último recebido"**: se apertar o controlador e nada aparecer,
a entrada dele não está ligada (passo 1).

## 6. Ligar a pedaleira (Valeton GP-200)

As trocas de patch já vêm marcadas no projeto. O computador só precisa mandar pelo dongle.

1. Ligue o dongle (**SINCO**) no USB **antes** de abrir o REAPER, e o receptor na pedaleira.
2. **Options → Preferences** (Ctrl+P) → dispositivos MIDI, na parte de **saídas** (**MIDI Outputs**).
   Duplo clique em **SINCO** → marque **Enable output** → **OK**.
3. Na janela do MI Playback, clique em **PEDALBOARD**.
   - Apareceu um aviso em vermelho? Ele diz o que falta.
   - Não achou a saída? **AJUSTES** → **SAÍDA DO PEDALBOARD** → escolha a que tem **SINCO** no nome.
4. Aba **PATCHES** → **Testar** em dois patches diferentes: a pedaleira tem que trocar.
5. Dê play numa música que tem trocas e confira se ela troca sozinha.
6. Toque uma música que tenha mudança de blocos ou de volume e **pare no meio**: o som tem que voltar ao do
   patch na hora. No show, deixe o MI Playback aberto: é ele que devolve o volume quando a música para.

O cabo USB da GP-200 só é preciso para **ESCANEAR PEDALBOARD** e **MEDIR O KNOB**. Para tocar, não.

Os patches são os da pedaleira: a troca manda só o número (ex.: `04-C`). Em outra GP-200, o som desse
número tem que ser o mesmo.

## 7. Antes do primeiro ensaio

1. Abra o projeto do show (cada música é uma região).
2. Na tela **MONTAR**: **Adicionar as que faltam**, arraste para a ordem do show, escolha
   **Para** ou **Emenda** no fim de cada música.
3. No rodapé tem que aparecer **"Checagem ok"**. Se aparecer algum aviso, clique no botão dele.
4. **Salve o projeto (Ctrl+S)**: os setlists ficam guardados dentro dele.
5. Na tela **SHOW**, com o volume baixo, teste PLAY, PAUSE, PARAR e uma emenda.

---

## Atualizar para uma versão nova

Rode o instalador da versão nova (passo 3). Os setlists (dentro dos projetos) e o mapa MIDI
continuam. Feche e abra a janela do MI Playback depois.

## Desinstalar

1. **Options → Show REAPER resource path in explorer/finder** → apague **Scripts\MI Playback Manager**.
2. **Actions → Show action list**, busque **MI Playback** e remova as ações.
3. As preferências que o instalador mudou continuam (elas não atrapalham). Para voltar
   exatamente ao `reaper.ini` de antes: com o REAPER fechado, renomeie o
   `reaper.ini.antes-mi-playback-…` para `reaper.ini` (isso desfaz também qualquer outra
   preferência mudada depois dessa data).

## Problemas comuns

| O que acontece | O que fazer |
|---|---|
| A janela preta abre e fecha na hora | Rode pelo `cmd` (como no REAPER portátil, sem o `-Recursos`) para ver a mensagem. |
| "Não achei o reaper.exe" | Rode pelo `cmd`: `instalar-windows.bat -Reaper "C:\caminho\reaper.exe"`. |
| "Falta a extensão ReaImGui" | Passo 2 e reinicie o REAPER. |
| A janela não aparece | Actions → **MI Playback Manager** → Run (se estava aberta, rodar fecha; rode de novo). |
| O controlador não faz nada | Passo 5.1 (Enable input). Na janela, modo **MIDI**: veja se aparece "Último recebido". |
| O MIDI só falha quando outro app está na frente | Rode o instalador de novo ou, na janela, clique **DESLIGAR** no aviso da checagem sobre o áudio. |
| A pedaleira não troca | Passo 6. Feche outros programas que usem o MIDI do dongle: no Windows, muitas vezes só um consegue por vez. Confira também se o receptor não está conectado ao computador por Bluetooth. |
| Abriu o projeto e faltam sons ou plugins | O Windows não abre plugins **AU** do Mac. Essas faixas precisam ir em áudio no projeto. |
| A música não para no fim / a emenda não entra | Veja a checagem no rodapé da tela MONTAR e clique no botão do aviso. |
| A letra da janela parece diferente da identidade | A fonte da banda (ITC Avant Garde) não está instalada. Opcional: botão direito nos `.ttf` de `memorias-idoneas-identidade\fontes\principal-itc-avant-garde\` → **Instalar**. |
