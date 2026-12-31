-- Motor de transporte do show.
--
-- Princípio: quem faz a parada, o loop e a emenda é o próprio REAPER, com precisão de amostra.
-- O script só deixa o transporte preparado para o que vem a seguir:
--
--   PARA   loop points = região da música, repeat desligado. Com a preferência
--          "Stop playback at end of loop if repeat is disabled" (stopendofloop) o REAPER
--          para exatamente no fim da região.
--   LOOP   loop points = região, repeat ligado. O REAPER repete a região sem costura.
--   EMENDA loop points = região, repeat desligado e, alguns segundos antes do fim,
--          GoToRegion(próxima): o smooth seek pula para o início da próxima exatamente no
--          fim da região (o seek pendente vence o stop do fim do loop). Se o script morrer
--          antes de armar, o REAPER só para no fim: nunca segue para a música errada.
--          Se a próxima já começa onde a atual termina na timeline, loop points limpos e
--          sem GoToRegion (nesse caso o GoToRegion não faz nada e o stop venceria).
--
-- Comportamentos medidos no REAPER 7.66 (smoothseek=3, stopendofloop=1):
--   * emenda, loop e parada sem costura (erro de medição < 5 ms);
--   * GoToRegion armado cedo espera o fim da região; chamar de novo troca o destino;
--   * seek pendente vence loop/repeat; GoToRegion(própria região) vira um "loop" de uma vez;
--   * parar o transporte cancela o seek pendente;
--   * no primeiro quadro depois do play, GetPlayPosition2 ainda devolve a posição antiga.
--
-- Se o script travar no meio do show, as paradas continuam acontecendo (são do REAPER).

local Rg = require 'regioes'

local M = {}

M.ARMAR_ANTES = 4.0   -- segundos antes do fim em que a emenda é pedida ao REAPER
                      -- (folga para o REAPER travar um pouco, ex.: autosave, sem perder a emenda)
local EPS = 0.02      -- tolerância de posição (s)
local FIM_NATURAL = 0.5
local ESPERA_PLAY = 0.25 -- s máximos esperando a posição do play ficar certa

M.sl = nil
M.lista = {}            -- { {it = item, r = região ou nil} } na ordem do setlist
M.pos_uid = {}          -- uid -> índice na lista

M.atual_uid = nil       -- música atual (tocando ou pronta para o GO)
M.proxima_uid = nil     -- próxima escolhida na mão (nil = segue o setlist)
M.armado_uid = nil      -- música para a qual a emenda já foi pedida ao REAPER
M.armado_real = false   -- existe um seek pendente no REAPER (só o stop cancela)
M.loop = false          -- loop ao vivo da música atual

M.tocando = false
M.pausado = false
M.parada_manual = false
M.dentro = false        -- último quadro estava dentro da música atual
M.fora_do_set = false   -- tocando fora de qualquer música do setlist
M.fim_do_set = false
M.ultimo_pos = 0
M.pos = 0               -- posição audível (para a tela)

M.tocadas = {}          -- uid -> true
M.inicio_show = nil     -- os.time() do primeiro GO
M.avisos = {}           -- avisos de execução (ex.: emenda atrasada)

M.chave_projeto = nil

M.play_desde = nil      -- play recém-dado: a posição do REAPER ainda pode ser a antiga
M.a_comecar = nil       -- 'play' ou 'retomando': falta chamar ao_comecar

-- por que começou/parou, quando só o motor sabe; o MI Show lê e limpa (não afeta o transporte)
M.dica_tocou = nil      -- 'go' ou 'emenda' (plano B)
M.dica_parou = nil      -- 'fim'

-- utilidades -------------------------------------------------------------

local function contem(r, pos)
  return r and pos >= r.ini - EPS and pos < r.fim + EPS
end

local function avisar(txt)
  table.insert(M.avisos, 1, { texto = txt, hora = os.date('%H:%M:%S') })
  while #M.avisos > 6 do table.remove(M.avisos) end
end
M.avisar = avisar

function M.tocavel(i)
  local e = M.lista[i]
  return e ~= nil and e.r ~= nil and not e.it.pular
end

function M.idx_atual()
  local i = M.atual_uid and M.pos_uid[M.atual_uid]
  if i and M.lista[i] and M.lista[i].r then return i end
  return nil
end

-- Próxima tocável a partir de i, andando `dir` (1 ou -1). `evitar` é um índice a pular.
function M.passo(i, dir, evitar)
  local n = #M.lista
  local j = (i or (dir > 0 and 0 or n + 1)) + dir
  while j >= 1 and j <= n do
    if M.tocavel(j) and j ~= evitar then return j end
    j = j + dir
  end
  return nil
end

function M.idx_proxima()
  local i = M.idx_atual()
  if M.proxima_uid then
    local j = M.pos_uid[M.proxima_uid]
    if j and j ~= i and M.tocavel(j) then return j end
  end
  if not i then return nil end
  return M.passo(i, 1)
end

-- Como a música atual vai terminar: 'loop', 'segue' (emenda), 'para' ou 'fim' (última).
function M.modo_saida()
  local i = M.idx_atual()
  if not i then return nil end
  if M.loop then return 'loop' end
  if not M.idx_proxima() then return 'fim' end
  return M.lista[i].it.transicao == 'segue' and 'segue' or 'para'
end

local function contiguas(r1, r2)
  return r1 and r2 and math.abs(r2.ini - r1.fim) < 0.001
end
M.contiguas = contiguas

-- setlist ----------------------------------------------------------------

-- Chamado a cada quadro: o setlist pode ter sido editado (ordem, regiões, transições).
function M.definir(sl)
  M.sl = sl
  local lista, pos_uid = {}, {}
  for i, it in ipairs(sl.itens) do
    lista[i] = { it = it, r = Rg.resolver(it) }
    pos_uid[it.uid] = i
  end
  M.lista, M.pos_uid = lista, pos_uid
  if not M.idx_atual() then
    local j = M.passo(nil, 1)
    M.atual_uid = j and lista[j].it.uid or nil
    if j then M.loop = lista[j].it.loop end
    M.carregar_loop = false
  elseif M.carregar_loop then
    M.loop = lista[M.idx_atual()].it.loop
    M.carregar_loop = false
  end
end

-- posição salva fora do projeto, para reabrir o script no meio do show sem perder o lugar
local function chave_ext() return 'atual:' .. (M.chave_projeto or '') end

function M.persistir()
  if M.atual_uid then reaper.SetExtState('MI_PLAYBACK', chave_ext(), M.atual_uid, false) end
end

function M.restaurar(chave)
  M.chave_projeto = chave
  M.atual_uid = nil
  M.proxima_uid, M.armado_uid, M.armado_real = nil, nil, false
  M.tocadas, M.inicio_show, M.fim_do_set = {}, nil, false
  M.dentro, M.fora_do_set, M.parada_manual = false, false, false
  M.play_desde, M.a_comecar = nil, nil
  local uid = reaper.GetExtState('MI_PLAYBACK', chave_ext())
  if uid ~= '' then M.atual_uid = uid end
  M.loop = false
  M.carregar_loop = true   -- o loop da música restaurada vem do setlist no próximo definir()
  M.tocando = reaper.GetPlayState() & 1 == 1
end

-- transporte -------------------------------------------------------------

local function ler_loop()
  return reaper.GetSet_LoopTimeRange2(0, false, true, 0, 0, false)
end

local function escrever_loop(a, b)
  reaper.GetSet_LoopTimeRange2(0, true, true, a, b, false)
end

local function desejado()
  local i = M.idx_atual()
  local r = i and M.lista[i].r
  if not r then return nil end
  local modo = M.modo_saida()
  if modo == 'segue' then
    local nx = M.idx_proxima()
    -- contígua: a timeline emenda sozinha; com loop points ali o REAPER pararia
    if nx and contiguas(r, M.lista[nx].r) then return 0, 0, false end
    -- separada: loop na região como rede de segurança (o seek armado vence o stop)
    return r.ini, r.fim, false
  end
  return r.ini, r.fim, modo == 'loop'
end

-- Deixa loop points e repeat como a música atual precisa. Barato: só escreve se mudou.
function M.garantir_transporte()
  local a, b, rep = desejado()
  if not a then return end
  local la, lb = ler_loop()
  if math.abs(la - a) > 1e-6 or math.abs(lb - b) > 1e-6 then escrever_loop(a, b) end
  if (reaper.GetSetRepeat(-1) == 1) ~= rep then reaper.GetSetRepeat(rep and 1 or 0) end
end

local function tocar()
  M.play_desde = reaper.time_precise()
  reaper.OnPlayButton()
end

local function posicionar(i)
  local r = i and M.lista[i] and M.lista[i].r
  if r then reaper.SetEditCurPos(r.ini, true, false) end
end

local function entrar(j, tocando)
  local antigo = M.atual_uid
  local uid = M.lista[j].it.uid
  if tocando and antigo and antigo ~= uid then M.tocadas[antigo] = true end
  M.atual_uid = uid
  M.proxima_uid = nil
  M.armado_uid, M.armado_real = nil, false
  M.loop = M.lista[j].it.loop
  M.dentro = tocando
  M.fim_do_set = false
  M.persistir()
end

-- Pede ao REAPER a emenda para a próxima, perto do fim da música atual.
local function armar(pos, i)
  local modo = M.modo_saida()
  local r = M.lista[i].r
  local uid_atual = M.lista[i].it.uid

  if modo == 'loop' then
    -- uma emenda já armada venceria o repeat: troca o destino para o início da própria música
    if M.armado_real and M.armado_uid ~= uid_atual then
      reaper.GoToRegion(0, r.idx, false)
      M.armado_uid = uid_atual
    end
    return
  end
  -- 'para'/'fim' com seek pendente não tem como cancelar sem parar: a tela trava essa troca
  if modo ~= 'segue' then return end

  local nx = M.idx_proxima()
  if not nx then return end
  local rn = M.lista[nx].r
  local uid = M.lista[nx].it.uid
  if M.armado_uid == uid then return end
  if contiguas(r, rn) and not M.armado_real then
    M.armado_uid = uid            -- a timeline já emenda sozinha
  elseif r.fim - pos <= M.ARMAR_ANTES then
    reaper.GoToRegion(0, rn.idx, false)
    M.armado_uid = uid
    M.armado_real = true
  end
end

-- Com a emenda armada, mudar o fim da música atual para PARA não tem efeito (só parar cancela).
function M.emenda_travada()
  return (M.tocando or M.pausado) and M.armado_real and M.armado_uid ~= M.atual_uid
end

-- Procura a música do setlist que contém pos (preferindo a atual e as seguintes).
local function achar(pos)
  local i = M.idx_atual() or 1
  for j = i, #M.lista do
    if M.tocavel(j) and contem(M.lista[j].r, pos) then return j end
  end
  for j = 1, i - 1 do
    if M.tocavel(j) and contem(M.lista[j].r, pos) then return j end
  end
  return nil
end

local function ao_comecar(pos, retomando)
  if retomando then
    -- saindo da pausa: o seek pendente pode ter sobrevivido ou não. Mantém armado_real
    -- (trava o PARA) e zera o destino, para o armar() pedir o GoToRegion de novo:
    -- se ele sobreviveu, a chamada só repete o mesmo destino; se sumiu, re-arma.
    M.armado_uid = nil
  else
    M.armado_uid, M.armado_real = nil, false
  end
  M.parada_manual = false
  local i = M.idx_atual()
  if i and contem(M.lista[i].r, pos) then
    M.dentro, M.fora_do_set = true, false
  else
    local j = achar(pos)
    if j then
      entrar(j, false)
      M.dentro, M.fora_do_set = true, false
    else
      M.dentro, M.fora_do_set = false, true
    end
  end
  if not M.fora_do_set then
    if not M.inicio_show then M.inicio_show = os.time() end
    M.garantir_transporte()
  end
end

local function tocando_quadro(pos)
  if M.fora_do_set then
    -- tocando fora do setlist (ex.: passagem de som); volta a acompanhar se cair numa música
    local j = achar(pos)
    if j then
      entrar(j, false)
      M.dentro, M.fora_do_set = true, false
      if not M.inicio_show then M.inicio_show = os.time() end
      M.garantir_transporte()
    end
    return
  end

  local i = M.idx_atual()
  if not i then return end
  local r = M.lista[i].r

  if contem(r, pos) then
    M.dentro, M.fora_do_set = true, false
    -- o "loop de uma vez" (GoToRegion da própria música) já aconteceu
    if M.armado_uid == M.atual_uid and pos < M.ultimo_pos - 0.5 then
      M.armado_uid, M.armado_real = nil, false
    end
    M.garantir_transporte()
    armar(pos, i)
    return
  end

  -- a emenda aconteceu (ou a timeline seguiu para a próxima)
  local nx = M.idx_proxima()
  if nx and contem(M.lista[nx].r, pos) then
    entrar(nx, true)
    M.garantir_transporte()
    return
  end

  -- passou do fim da música sem o REAPER ter feito o que devia
  if M.dentro and not M.loop and pos >= r.fim and pos < r.fim + 3 then
    local modo = M.modo_saida()
    if modo == 'segue' and nx then
      avisar(('A emenda para "%s" não aconteceu no tempo; pulei na hora. Confira o smooth seek nas preferências.')
        :format(M.lista[nx].it.nome))
      entrar(nx, true)
      reaper.OnStopButton()
      reaper.SetEditCurPos(M.lista[nx].r.ini, false, false)
      M.garantir_transporte()
      tocar()
    else
      avisar('O REAPER não parou sozinho no fim da música; parei pelo script. Confira a checagem.')
      M.ultimo_pos = r.fim
      reaper.OnStopButton()
    end
    return
  end

  -- alguém mexeu no cursor durante o play: adota a música onde ele caiu
  local j = achar(pos)
  if j then
    entrar(j, true)
    M.fora_do_set = false
    M.garantir_transporte()
  else
    M.dentro, M.fora_do_set = false, true
  end
end

local function ao_parar()
  local i = M.idx_atual()
  local r = i and M.lista[i].r
  -- onde o transporte estava ao parar: a última posição vista + o tempo desde então
  -- (cobre o REAPER ter travado o script por uns segundos antes do fim)
  local taxa = reaper.Master_GetPlayRate(0)
  local decorrido = math.max(0, reaper.time_precise() - (M.ultimo_t or 0)) * taxa
  local estimada = M.ultimo_pos + decorrido
  local fora = M.fora_do_set
  local natural = r and not M.parada_manual and not fora and not M.loop and not M.pausado
    and estimada >= r.fim - FIM_NATURAL
  local modo = M.modo_saida()
  M.parada_manual = false
  M.armado_uid, M.armado_real = nil, false
  M.dentro = false
  M.fora_do_set = false
  if r and not natural and not fora then
    -- parada no meio: o cursor fica onde a música parou (o REAPER o devolveria para onde o
    -- play começou), para o PLAY continuar dali. DO COMEÇO recomeça a música.
    local ouvida = (M.ultimo_audivel or M.ultimo_pos) + decorrido
    if ouvida > r.ini and ouvida < r.fim then reaper.SetEditCurPos(ouvida, false, false) end
  end
  if natural then
    M.dica_parou = 'fim'
    M.tocadas[M.atual_uid] = true
    local nx = M.idx_proxima()
    if nx then
      entrar(nx, false)
      posicionar(nx)
      M.garantir_transporte()
      if modo == 'segue' then
        -- era emenda e o REAPER parou: a emenda não foi armada a tempo. Plano B: toca já.
        avisar(('A emenda para "%s" não foi armada a tempo (o REAPER travou?). Entrei na hora.')
          :format(M.lista[nx].it.nome))
        M.dica_tocou = 'emenda'
        tocar()
      end
    else
      M.fim_do_set = true
      M.persistir()
    end
  end
end

-- O play sai do cursor: enquanto a posição está longe dele, ainda é a de antes do play (decidir
-- por ela adotaria a música errada por um quadro). Normalmente dura um quadro.
local function posicao_velha(pos)
  if not M.play_desde then return false end
  local agora, cur = reaper.time_precise(), reaper.GetCursorPosition()
  if math.abs(pos - cur) < 1 or agora - M.play_desde >= ESPERA_PLAY then
    M.play_desde = nil
    return false
  end
  M.pos, M.ultimo_pos, M.ultimo_audivel, M.ultimo_t = cur, cur, cur, agora
  return true
end

function M.tick()
  local ps = reaper.GetPlayState()
  local tocando = ps & 1 == 1
  local estava_pausado = M.pausado
  M.pausado = ps & 2 == 2
  if tocando then
    local pos = reaper.GetPlayPosition2()   -- posição do bloco sendo processado (decisões)
    M.pos = reaper.GetPlayPosition()        -- posição audível (tela)
    if not M.tocando then
      M.a_comecar = estava_pausado and 'retomando' or 'play'
      M.play_desde = not estava_pausado and reaper.time_precise() or nil
    end
    if not posicao_velha(pos) then
      if M.a_comecar then
        ao_comecar(pos, M.a_comecar == 'retomando')
        M.a_comecar = nil
      end
      tocando_quadro(pos)
      M.ultimo_pos = pos
      M.ultimo_audivel = M.pos
      M.ultimo_t = reaper.time_precise()
    end
  elseif M.pausado then
    -- pausa não é parada: a música, a próxima e a emenda continuam valendo
    M.pos = reaper.GetPlayPosition()
    M.play_desde, M.a_comecar = nil, nil
  else
    M.play_desde, M.a_comecar = nil, nil
    if M.tocando then
      ao_parar()
    elseif estava_pausado then
      -- parou a partir da pausa (o stop cancela qualquer seek pendente); o cursor fica
      -- onde estava pausado, para o PLAY continuar dali
      M.parada_manual = false
      M.armado_uid, M.armado_real = nil, false
      M.dentro = false
      local i = M.idx_atual()
      local r = i and M.lista[i].r
      if r and M.pos > r.ini and M.pos < r.fim then reaper.SetEditCurPos(M.pos, false, false) end
    end
    M.pos = reaper.GetCursorPosition()
  end
  M.tocando = tocando
end

-- comandos ---------------------------------------------------------------

function M.go()
  if M.tocando then return end
  if M.pausado then reaper.OnPauseButton() return end
  if M.fim_do_set then return end
  local i = M.idx_atual()
  if not i then return end
  local r = M.lista[i].r
  local cur = reaper.GetCursorPosition()
  -- respeita o cursor se ele estiver dentro da música (retomar de onde parou)
  if not (cur >= r.ini and cur < r.fim - 1) then reaper.SetEditCurPos(r.ini, true, false) end
  M.parada_manual = false
  M.fora_do_set = false
  M.armado_uid, M.armado_real = nil, false
  M.garantir_transporte()
  M.dica_tocou = 'go'
  tocar()
  if not M.inicio_show then M.inicio_show = os.time() end
end

function M.parar()
  M.parada_manual = true
  reaper.OnStopButton()
end

-- PLAY / PAUSE (espaço): parado = toca (de onde parou, ou do início); tocando = pausa;
-- pausado = continua de onde parou.
function M.pausar_continuar()
  if M.tocando or M.pausado then
    reaper.OnPauseButton()
  else
    M.go()
  end
end

-- Só pausa (botão do MI Stage Designer): se a música acabou nesse instante, não dispara a seguinte.
function M.pausar()
  if M.tocando then reaper.OnPauseButton() end
end

-- O cursor está no meio da música atual (o PLAY vai continuar dali, não do início)?
function M.vai_continuar()
  local i = M.idx_atual()
  local r = i and M.lista[i].r
  if not r or M.tocando or M.pausado then return false end
  local cur = reaper.GetCursorPosition()
  return cur > r.ini + 0.5 and cur < r.fim - 1
end

-- DO COMEÇO: toca a música atual de novo do início (tocando, pausado ou parado).
function M.do_comeco()
  local i = M.idx_atual()
  if not i then return end
  local r = M.lista[i].r
  -- tocando, o seek "suave" do REAPER esperaria o fim da região: parar e tocar é imediato
  -- (e o stop ainda cancela qualquer emenda pendente)
  if M.tocando or M.pausado then reaper.OnStopButton() end
  M.pausado = false
  M.parada_manual = false
  M.fora_do_set, M.fim_do_set = false, false
  M.armado_uid, M.armado_real = nil, false
  M.dentro = true
  reaper.SetEditCurPos(r.ini, true, false)
  M.garantir_transporte()
  M.dica_tocou = 'go'
  tocar()
  if not M.inicio_show then M.inicio_show = os.time() end
end

-- Volta o cursor para o início da música atual (parado).
function M.inicio()
  if M.tocando then return end
  local i = M.idx_atual()
  posicionar(i)
end

-- Pausado e trocando de música: a pausa vira parada (a nova música fica pronta no começo).
local function sair_da_pausa()
  if not M.pausado then return end
  reaper.OnStopButton()
  M.pausado = false
  M.parada_manual = false
  M.armado_uid, M.armado_real = nil, false
  M.dentro = false
end

-- Linha do tempo do MI Stage Designer: põe o show num ponto da música (seg a partir do começo dela).
-- toca = false: só move o cursor, e nunca com o show tocando. toca = true: toca dali na hora.
function M.ir(uid, seg, toca)
  if M.tocando and not toca then return end
  for j, e in ipairs(M.lista) do
    if e.it.uid == uid then
      if not e.r then return end
      if M.tocando then reaper.OnStopButton() else sair_da_pausa() end   -- como no DO COMEÇO
      M.pausado, M.parada_manual = false, false
      if M.atual_uid ~= uid then entrar(j, false) end
      M.fora_do_set, M.fim_do_set = false, false
      M.armado_uid, M.armado_real = nil, false
      reaper.SetEditCurPos(math.max(e.r.ini, math.min(e.r.fim - 1, e.r.ini + seg)), true, false)
      if toca then
        M.dentro = true
        M.garantir_transporte()
        M.dica_tocou = 'go'
        tocar()
        if not M.inicio_show then M.inicio_show = os.time() end
      end
      return
    end
  end
end

function M.selecionar(j)
  if not M.tocavel(j) then return end
  if M.tocando and not M.fora_do_set then
    if M.lista[j].it.uid ~= M.atual_uid then M.proxima_uid = M.lista[j].it.uid end
  else
    sair_da_pausa()
    entrar(j, false)
    posicionar(j)
  end
end

-- Pelo item do setlist (a mesma música pode aparecer duas vezes).
function M.selecionar_uid(uid)
  for j, e in ipairs(M.lista) do
    if e.it.uid == uid then M.selecionar(j) return end
  end
end

-- Tocando: muda só a próxima (o show não para). Parado ou pausado: troca a música atual.
local function andar(dir)
  if M.tocando and not M.fora_do_set then
    local i = M.idx_atual()
    local base = M.idx_proxima() or i
    local j = M.passo(base, dir, i)
    if j then M.proxima_uid = M.lista[j].it.uid end
  else
    local j = M.passo(M.idx_atual(), dir)
    if j then
      sair_da_pausa()
      entrar(j, false)
      posicionar(j)
    end
  end
end

function M.proxima() andar(1) end
function M.anterior() andar(-1) end

function M.alternar_loop()
  if not M.idx_atual() then return end
  M.loop = not M.loop
  M.garantir_transporte()
end

function M.recomecar_show()
  M.tocadas, M.inicio_show, M.fim_do_set = {}, nil, false
  M.proxima_uid, M.armado_uid, M.armado_real = nil, nil, false
  local j = M.passo(nil, 1)
  if j then
    entrar(j, false)
    if not M.tocando then posicionar(j) end
  end
end

-- contas do set ----------------------------------------------------------

function M.pausa_de(it)
  if it.transicao == 'segue' then return 0 end
  return it.pausa or (M.sl and M.sl.pausa_padrao) or 0
end

-- A música i é seguida de uma pausa? (para no fim, não é a última, e a pausa tem tempo ou anotação)
function M.tem_pausa(i)
  local it = M.lista[i].it
  return M.tocavel(i) and it.transicao == 'para' and M.passo(i, 1) ~= nil
    and (M.pausa_de(it) > 0 or it.nota_pausa ~= '')
end

-- Início previsto de cada música desde o começo do set, e os totais.
function M.cronograma()
  local inicio = {}
  local t, musica, pausas = 0, 0, 0
  local ultimo
  for i = 1, #M.lista do
    if M.tocavel(i) then
      if ultimo then
        local p = M.pausa_de(M.lista[ultimo].it)
        t = t + p
        pausas = pausas + p
      end
      inicio[i] = t
      local d = M.lista[i].r.dur
      t = t + d
      musica = musica + d
      ultimo = i
    end
  end
  return { inicio = inicio, total = t, musica = musica, pausas = pausas }
end

-- Quanto falta do set a partir de agora (música atual + próximas + pausas).
function M.restante()
  local i = M.idx_atual()
  if not i or M.fim_do_set then return 0 end
  local resto, j
  local r = M.lista[i].r
  if (M.tocando or M.pausado) and not M.fora_do_set and contem(r, M.pos) then
    resto = math.max(0, r.fim - M.pos)
    j = M.idx_proxima()
    if j then resto = resto + M.pausa_de(M.lista[i].it) end
  else
    resto = 0
    j = i
  end
  local ultimo
  while j do
    if ultimo then resto = resto + M.pausa_de(M.lista[ultimo].it) end
    resto = resto + M.lista[j].r.dur
    ultimo = j
    j = M.passo(j, 1)
  end
  return resto
end

-- checagem antes do show ---------------------------------------------------

local function config_int(nome)
  if reaper.SNM_GetIntConfigVar then
    local v = reaper.SNM_GetIntConfigVar(nome, -999)
    if v ~= -999 then return v end
  end
  local ok, s = reaper.get_config_var_string(nome)
  if ok then return tonumber(s) end
  return nil
end

local function config_set(nome, v)
  if reaper.SNM_SetIntConfigVar then return reaper.SNM_SetIntConfigVar(nome, v) end
  return false
end

-- Devolve uma lista de { texto, rotulo, acao } (acao opcional = conserto com um clique).
function M.checar()
  local out = {}
  local tem_para, tem_emenda = false, false
  for i, e in ipairs(M.lista) do
    if not e.r then
      out[#out + 1] = { texto = ('%d. "%s": região não encontrada no projeto.'):format(i, e.it.nome or '?') }
    elseif not e.it.pular then
      local nx = M.passo(i, 1)
      if not nx or e.it.transicao == 'para' or e.it.loop then tem_para = true end
      if nx and e.it.transicao == 'segue' and not contiguas(e.r, M.lista[nx].r) then tem_emenda = true end
      if e.r.dur < 3 then
        out[#out + 1] = { texto = ('%d. "%s" tem menos de 3 segundos.'):format(i, e.it.nome) }
      end
    end
  end
  if #M.lista == 0 then
    out[#out + 1] = { texto = 'O setlist está vazio. Adicione regiões em MONTAR.' }
  end

  local nomes = {}
  for _, r in ipairs(Rg.lista) do
    if nomes[r.nome] then
      out[#out + 1] = { texto = ('Duas regiões se chamam "%s". O MI Stage Designer acha as músicas pelo nome.'):format(r.nome) }
    end
    nomes[r.nome] = true
  end

  if tem_para and config_int('stopendofloop') == 0 then
    out[#out + 1] = {
      texto = 'A opção "parar no fim do loop se o repeat estiver desligado" está desligada: as músicas não vão parar sozinhas no fim.',
      rotulo = 'LIGAR',
      acao = function() config_set('stopendofloop', 1) end,
    }
  end
  -- fechar o áudio parado em segundo plano desliga também a entrada MIDI: com outro app na
  -- frente (ex.: Stage Designer), o controlador não dispara o PLAY
  if config_int('audiocloseinactive') == 1 then
    out[#out + 1] = {
      texto = 'O REAPER fecha o áudio quando fica parado em segundo plano: com outro app na frente, o controlador MIDI e o PLAY não respondem.',
      rotulo = 'DESLIGAR',
      acao = function() config_set('audiocloseinactive', 0) end,
    }
  end
  if reaper.Audio_IsRunning() == 0 then
    out[#out + 1] = {
      texto = 'O áudio do REAPER está desligado agora: o MIDI e o PLAY não funcionam.',
      rotulo = 'LIGAR',
      acao = function() reaper.Audio_Init() end,
    }
  end
  local ss = config_int('smoothseek')
  if tem_emenda and ss and ss & 1 == 0 then
    out[#out + 1] = {
      texto = 'O smooth seek está desligado: as emendas podem não acontecer no tempo certo.',
      rotulo = 'LIGAR',
      acao = function() config_set('smoothseek', ss | 1) end,
    }
  end
  return out
end

return M
