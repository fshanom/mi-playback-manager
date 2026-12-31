# Instalar o MI Playback Manager no Mac

Só precisa do REAPER 7 ou mais novo (<https://www.reaper.fm/download.php>). O resto vem no pacote.
Com imagens: `documentos/Como instalar.pdf`, que vai dentro do zip.

1. Abra o zip com dois cliques. Aparece a pasta **MI Playback Manager**.
2. Salve o projeto e feche o REAPER (⌘Q).
3. Abra o **Terminal**, digite `bash` e um espaço, arraste o arquivo **Instalar no Mac** para a janela e aperte Enter.

O REAPER abre sozinho com a janela do MI Playback.

4. Ponha o selo na barra: botão direito num botão da barra > **Customize toolbar...** > **Add...** > *MI Playback Manager*.
   Botão direito nele, na lista da esquerda > **Set icon...** > `mi_playback` > **OK**.

- **Com dois cliques** o Mac bloqueia o instalador. Para liberar: *Ajustes do Sistema > Privacidade e Segurança >
  Abrir Mesmo Assim*.
- **Atualizar:** rode o instalador da versão nova. Setlists e botões MIDI continuam.
- **REAPER portátil:** `bash "Instalar no Mac.command" --recursos "/caminho/da/pasta"`.
- **Desinstalar:** com o REAPER fechado, apague a pasta `Scripts/MI Playback Manager` da pasta do REAPER
  (*Options > Show REAPER resource path*).
