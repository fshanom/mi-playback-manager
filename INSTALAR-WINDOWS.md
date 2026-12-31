# Instalar o MI Playback Manager no Windows

Só precisa do REAPER 7 ou mais novo, de 64 bits (<https://www.reaper.fm/download.php>). O resto vem no pacote.
Com imagens: `documentos/Como instalar.pdf`, que vai dentro do zip.

1. Botão direito no zip > **Extrair tudo** > **Extrair**.
2. Salve o projeto e feche o REAPER.
3. Dê dois cliques em **Instalar no Windows**. Na tela azul: **Mais informações > Executar assim mesmo**.

O REAPER abre sozinho com a janela do MI Playback.

4. Ponha o selo na barra: botão direito num botão da barra > **Customize toolbar...** > **Add...** > *MI Playback Manager*.
   Botão direito nele, na lista da esquerda > **Set icon...** > `mi_playback` > **OK**.

- **Atualizar:** rode o instalador da versão nova. Setlists e botões MIDI continuam.
- **REAPER portátil:** no `cmd`, dentro da pasta extraída: `"Instalar no Windows.bat" -Recursos "D:\REAPER"`.
- **Desinstalar:** com o REAPER fechado, apague a pasta `Scripts\MI Playback Manager` da pasta do REAPER
  (*Options > Show REAPER resource path*).
