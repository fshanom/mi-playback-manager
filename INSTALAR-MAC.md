# Instalar o MI Playback Manager no Mac

Leva uns 10 minutos. Só precisa de internet para o ReaPack e o ReaImGui (passos 1 e 2).

**Você vai precisar de:**

- REAPER 7 ou mais novo, instalado e aberto pelo menos uma vez;
- o arquivo `mi-playback-manager-v0.3.0.zip` (ou a versão mais nova).

> Já tem o ReaPack e o ReaImGui? Pule direto para o **passo 3**.
> Na dúvida, siga tudo: o instalador confere e avisa o que falta.

---

## 1. Instalar o ReaPack (se ainda não tem)

Como saber: no REAPER, se o menu **Extensions** tem **ReaPack**, você já tem. Pule para o passo 2.

1. Descubra o chip do Mac: menu  → **Sobre este Mac**. Se aparece **Chip Apple M1/M2/M3/M4**,
   é ARM; se aparece **Processador Intel**, é Intel.
2. Em <https://reapack.com>, baixe o arquivo para **macOS** do seu tipo
   (`reaper_reapack-arm64.dylib` no ARM; `reaper_reapack-x86_64.dylib` no Intel).
3. No REAPER: **Options → Show REAPER resource path in explorer/finder**. Abre uma pasta no Finder.
4. Arraste o arquivo baixado para a pasta **UserPlugins** dessa pasta.
5. Feche e abra o REAPER. Aceite a mensagem de boas-vindas do ReaPack.

## 2. Instalar o ReaImGui (obrigatório)

1. **Extensions → ReaPack → Browse packages**.
2. No campo de busca, digite **ReaImGui**.
3. Botão direito em **ReaImGui: ReaScript binding for Dear ImGui** → **Install**.
4. Clique em **Apply**, espere terminar e **reinicie o REAPER**.

Opcional: o **SWS** (<https://www.sws-extension.org>) deixa a janela consertar preferências
com um clique. Não é obrigatório: o instalador já ajusta tudo o que o show precisa.

## 3. Rodar o instalador

1. Dê duplo clique no zip. Aparece a pasta **mi-playback-manager**.
2. No REAPER, **salve o projeto e feche o REAPER** (o instalador ajusta preferências que o
   REAPER só aceita fechado).
3. Dentro da pasta, dê duplo clique em **instalar-mac.command**.

   **Se o Mac bloquear** ("não pode ser aberto" / "a Apple não pôde verificar"):
   - abra **Ajustes do Sistema → Privacidade e Segurança**, role até o fim e clique em
     **Abrir Mesmo Assim** ao lado de *instalar-mac.command*; confirme;
   - ou, no **Terminal**: digite `bash ` (com um espaço no fim), arraste o
     `instalar-mac.command` para a janela do Terminal e aperte Enter.

4. Uma janela do Terminal mostra 5 passos, com ✓ verde no que deu certo:
   - **Conferindo**: acha o REAPER e a pasta dele. Se o REAPER estiver aberto, pede para fechar.
   - **Copiando a extensão**: para `Scripts/MI Playback Manager`, na pasta do REAPER.
   - **Preferências do REAPER**: liga o que as transições do show precisam (parar no fim do
     loop, smooth seek até o fim da região, não fechar o áudio em segundo plano). Antes de mudar,
     guarda uma cópia: `reaper.ini.antes-mi-playback-…`.
   - **Extensões**: confere ReaImGui, ReaPack e SWS.
   - **Registrando no REAPER**: abre o REAPER sozinho.
5. No REAPER, aparece uma janela com o resumo:
   - se perguntar **"Aplicar agora?"** sobre configurações → **Sim**;
   - **"Abrir o MI Playback Manager agora?"** → **Sim**.

Pronto. Pode apagar o zip e a pasta descompactada: a extensão ficou dentro da pasta do REAPER.

## 4. Deixar a janela à mão

- **Abrir/fechar:** **Actions → Show action list**, busque **MI Playback Manager** → **Run**.
  Rodar de novo fecha.
- **Atalho de teclado:** na mesma lista, selecione a ação → **Add…** e aperte a tecla.
- **Botão na toolbar:** botão direito na toolbar → **Customize toolbar…** → **Add** → busque
  *MI Playback Manager*.
- **Encaixar:** arraste a aba da janela para um docker do REAPER.

## 5. Ligar o controlador MIDI

1. **REAPER → Settings…** (⌘,) → página dos dispositivos MIDI (**MIDI Inputs**; em versões
   antigas, **MIDI Devices**). Duplo clique no controlador → marque **Enable input**.
2. Na janela do MI Playback, clique em **MIDI** (barra de cima).
3. Clique num botão (ANTERIOR, DO COMEÇO, PLAY / PAUSE, PARAR, LOOP, PRÓXIMA) e aperte o
   pad/botão/pedal do controlador. Embaixo do botão aparece o que ficou mapeado. Repita.
4. Clique em **PRONTO**.

Embaixo do modo MIDI aparece **"Último recebido"**: se apertar o controlador e nada aparecer,
a entrada dele não está ligada (passo 1).

## 6. Antes do primeiro ensaio

1. Abra o projeto do show (cada música é uma região).
2. Na tela **MONTAR**: **Adicionar as que faltam**, arraste para a ordem do show, escolha
   **Para** ou **Emenda** no fim de cada música.
3. No rodapé tem que aparecer **"Checagem ok"**. Se aparecer algum aviso, clique no botão dele.
4. **Salve o projeto (⌘S)**: os setlists ficam guardados dentro dele.
5. Na tela **SHOW**, com o volume baixo, teste PLAY, PAUSE, PARAR e uma emenda.

---

## Atualizar para uma versão nova

Rode o instalador da versão nova (passo 3). Os setlists (dentro dos projetos) e o mapa MIDI
continuam. Feche e abra a janela do MI Playback depois.

## Desinstalar

1. **Options → Show REAPER resource path in explorer/finder** → apague **Scripts/MI Playback Manager**.
2. **Actions → Show action list**, busque **MI Playback** e remova as ações.
3. As preferências que o instalador mudou continuam (elas não atrapalham). Para voltar
   exatamente ao `reaper.ini` de antes: com o REAPER fechado, renomeie o
   `reaper.ini.antes-mi-playback-…` para `reaper.ini` (isso desfaz também qualquer outra
   preferência mudada depois dessa data).

## Problemas comuns

| O que acontece | O que fazer |
|---|---|
| "Falta a extensão ReaImGui" | Passo 2 e reinicie o REAPER. |
| A janela não aparece | Actions → **MI Playback Manager** → Run (se estava aberta, rodar fecha; rode de novo). |
| O controlador não faz nada | Passo 5.1 (Enable input). Na janela, modo **MIDI**: veja se aparece "Último recebido". |
| O MIDI só falha quando outro app está na frente | Rode o instalador de novo ou, na janela, clique **DESLIGAR** no aviso da checagem sobre o áudio. |
| A música não para no fim / a emenda não entra | Veja a checagem no rodapé da tela MONTAR e clique no botão do aviso. |
| A letra da janela parece diferente da identidade | A fonte da banda (ITC Avant Garde) não está instalada. Opcional: instale os `.ttf` de `memorias-idoneas-identidade/fontes/principal-itc-avant-garde/` (duplo clique → Instalar). |
| Mac do Filipe (onde a extensão é desenvolvida) | Não precisa rodar o instalador: o REAPER já usa a pasta `~/DEV/mi-playback-manager`. Rodar criaria uma segunda cópia na lista de ações. |
