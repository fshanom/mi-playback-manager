-- MI Show: conta ao MI Stage Designer o que está acontecendo no show, por SysEx numa saída MIDI
-- chamada "MI Show" (IAC no Mac). O tempo vem do clock do REAPER; daqui sai o significado:
-- a música atual, a próxima, como termina, pausa ou parada, e o setlist
-- (com as partes, os compassos e o andamento de cada música).
-- Formato em PROTOCOLO-MI-SHOW.md.
--
-- Só lê o motor, nunca mexe no transporte. Roda depois do M.tick(): compara com o quadro
-- anterior para saber o que mudou (o `motivo`).

local json = require 'json'
local Rg = require 'regioes'
local D = require 'dados'
local M = require 'motor'
local Mapa = require 'mapa'
local U = require 'util'

local S = {}

S.NOME = 'MI Show'
S.PEDACO = 1000            -- bytes de JSON por SysEx
local BATIDA = 1.0         -- s entre estados sem mudança
local REPETE_SETLIST = 5.0
local PROCURA = 2.0        -- s entre procuras da saída
local JUNTA_EDICAO = 0.25  -- s mínimos entre setlists (digitando uma nota, por exemplo)
local CABECALHO = '\xF0\x7DMI\x01'

S.saida = nil              -- número da saída MIDI (nil = não achou)

-- Sequência e versão partem do relógio: fechar e abrir a janela não faz o número voltar
-- (o Stage Designer descarta `n` menor que o último).
local seq = os.time() * 100
local versao = os.time() * 100
local id_msg = 0

local ultima_procura, ultimo_estado, ultimo_setlist, ultima_montagem
local marca_setlist        -- o que valia quando o setlist foi montado
local corpo_setlist        -- JSON do setlist sem a versão (para saber se mudou mesmo)
local setlist_pronto       -- a tabela que vai de novo a cada REPETE_SETLIST
local ant                  -- resumo do último estado mandado
local pos_ant              -- posição no quadro anterior (volta do loop)

-- saída ------------------------------------------------------------------------

local function tem_api() return reaper.APIExists('SendMIDIMessageToHardware') end

local function procurar_saida()
  if not tem_api() then return nil end
  for i = 0, reaper.GetNumMIDIOutputs() - 1 do
    local ok, nome = reaper.GetMIDIOutputName(i, '')
    if ok and nome:find(S.NOME, 1, true) then return i end
  end
  return nil
end

local function mandar(t)
  local txt = json.encode_ascii(t)
  if #txt <= S.PEDACO then
    reaper.SendMIDIMessageToHardware(S.saida, CABECALHO .. txt .. '\xF7')
    return
  end
  local n = math.ceil(#txt / S.PEDACO)
  if n > 127 then error('mensagem grande demais para o MI Show: ' .. #txt .. ' bytes') end
  id_msg = (id_msg + 1) % 128
  for i = 0, n - 1 do
    reaper.SendMIDIMessageToHardware(S.saida, CABECALHO .. '\x7E' .. string.char(id_msg, i, n)
      .. txt:sub(i * S.PEDACO + 1, (i + 1) * S.PEDACO) .. '\xF7')
  end
end

-- montagem ---------------------------------------------------------------------

local function arred(v) return math.floor(v * 1000 + 0.5) / 1000 end
local function qn(seg) return arred(reaper.TimeMap2_timeToQN(Rg.proj, seg)) end
local function ou_nulo(v) if v == nil then return json.nulo end return v end

local function trecho(t, r)
  t.qn = r and { qn(r.ini), qn(r.fim) } or json.nulo
  t.seg = r and { arred(r.ini), arred(r.fim) } or json.nulo
  return t
end

local function musica(e)
  return trecho({ uid = e.it.uid, guid = ou_nulo(e.r.guid), nome = e.r.nome }, e.r)
end

local FIM = { loop = 'loop', segue = 'segue', para = 'para', fim = 'ultima' }

-- Como a próxima entra quando a atual acabar (com LOOP ligado: quando ele for solto).
local function entrada(i, nx)
  if M.lista[i].it.transicao ~= 'segue' then return 'go' end
  return M.contiguas(M.lista[i].r, M.lista[nx].r) and 'contigua' or 'emenda'
end

local function resumo()
  local i, nx = M.idx_atual(), M.idx_proxima()
  local transporte = M.tocando and 'tocando' or M.pausado and 'pausado' or 'parado'
  return {
    transporte = transporte,
    pos = transporte == 'tocando' and reaper.GetPlayPosition2() or M.pos,
    i = i, nx = nx,
    atual = i and M.lista[i].it.uid,
    proxima = nx and M.lista[nx].it.uid,
    entrada = nx and entrada(i, nx),
    fim = FIM[M.modo_saida()],
    armada = M.emenda_travada() and true or false,
    fora = M.fora_do_set,
    v = versao,
  }
end

local function projeto()
  local _, arquivo = reaper.EnumProjects(-1)
  return ((arquivo or ''):match('[^/\\]+$') or ''):gsub('%.[Rr][Pp][Pp]$', '')
end

local function montar_setlist()
  local sl = M.sl
  local itens, regioes = {}, {}
  for k, e in ipairs(M.lista) do
    local it = e.it
    itens[k] = trecho({
      uid = it.uid, guid = ou_nulo(e.r and e.r.guid or it.guid), nome = e.r and e.r.nome or it.nome or '',
      fim = it.transicao, loop = it.loop, pular = it.pular, pausa = ou_nulo(it.pausa), nota = U.cortar(U.uma_linha(it.nota or ''), 300),   -- o Stage Designer guarda até 300
    }, e.r)
  end
  local markers = Mapa.markers(Rg.proj)
  for k, r in ipairs(Rg.lista) do
    -- um instante depois do início: o marcador de tempo pode cair uma fração depois da região
    local _, _, bpm = reaper.TimeMap_GetTimeSigAtTime(Rg.proj, r.ini + 0.001)
    regioes[k] = trecho({
      guid = ou_nulo(r.guid), num = r.idx, nome = r.nome, bpm = arred(bpm),
      partes = Mapa.partes(Rg.proj, r, markers),
      tempo = Mapa.tempo(Rg.proj, r), compassos = Mapa.compassos(Rg.proj, r),
    }, r)
  end
  return {
    t = 'setlist', proj = projeto(), id = sl.id, nome = sl.nome, pausa_padrao = sl.pausa_padrao,
    itens = itens, regioes = regioes,
  }
end

-- Remonta só quando algo pode ter mudado; a versão só sobe se o conteúdo mudou de fato.
local function cuidar_do_setlist(agora)
  local marca = table.concat({ tostring(Rg.proj), Rg.mudanca, D.revisao, M.sl.id }, '|')
  if marca ~= marca_setlist and (not ultima_montagem or agora - ultima_montagem >= JUNTA_EDICAO) then
    setlist_pronto = montar_setlist()
    local corpo = json.encode(setlist_pronto)
    setlist_pronto.v = versao
    marca_setlist, ultima_montagem = marca, agora
    if corpo ~= corpo_setlist then
      corpo_setlist = corpo
      versao = versao + 1
      ultimo_setlist = nil
    end
  end
  if corpo_setlist and (not ultimo_setlist or agora - ultimo_setlist >= REPETE_SETLIST) then
    setlist_pronto.v = versao
    mandar(setlist_pronto)
    ultimo_setlist = agora
  end
end

-- o que mudou desde o último estado (nil = nada)
local function motivo_de(a, b)
  local tocou, parou = M.dica_tocou, M.dica_parou
  if b.transporte == 'tocando' then M.dica_tocou = nil end
  if b.transporte == 'parado' then M.dica_parou = nil end
  if not a then return 'setlist' end

  if a.transporte ~= b.transporte then
    if b.transporte == 'pausado' then return 'pausou' end
    if b.transporte == 'parado' then return parou or 'parou' end
    return tocou or (a.transporte == 'pausado' and 'continuou') or 'play'
  end
  if tocou and b.transporte == 'tocando' then return tocou end   -- DO COMEÇO tocando
  if a.atual ~= b.atual then
    if b.transporte == 'tocando' and a.fim == 'segue' and b.atual == a.proxima then return a.entrada end
    return 'troca'
  end
  if b.transporte == 'tocando' and a.fim == 'loop' and pos_ant and b.pos < pos_ant - 0.5 then return 'loop' end
  if a.fora ~= b.fora then return 'troca' end
  if a.proxima ~= b.proxima or a.entrada ~= b.entrada or a.fim ~= b.fim or a.armada ~= b.armada then
    return 'proxima'
  end
  if a.v ~= b.v then return 'setlist' end
  -- cursor movido com tudo parado: a linha do tempo do Stage Designer vai junto
  if b.transporte ~= 'tocando' and math.abs(a.pos - b.pos) > 0.002 and reaper.time_precise() - ultimo_estado >= 0.1 then return 'cursor' end
  return nil
end

local function mandar_estado(b, motivo)
  seq = seq + 1
  local prox = json.nulo
  if b.nx then
    prox = musica(M.lista[b.nx])
    prox.entrada = b.entrada
  end
  local atual = json.nulo
  if b.i then
    atual = musica(M.lista[b.i])
    atual.fim = b.fim
  end
  mandar({
    t = 'estado', n = seq, v = b.v, motivo = motivo, transporte = b.transporte,
    qn = qn(b.pos), seg = arred(b.pos), atual = atual, proxima = prox,
    armada = b.armada, fora = b.fora, comandos = 2,
  })
end

-- A cada quadro, depois do M.tick().
function S.tick()
  local agora = reaper.time_precise()
  if not ultima_procura or agora - ultima_procura >= PROCURA then
    ultima_procura = agora
    local nova = procurar_saida()
    if nova ~= S.saida then
      S.saida = nova
      ultimo_setlist, ultimo_estado, ant = nil, nil, nil   -- voltou: conta tudo de novo
      if nova and reaper.GetExtState('MI_PLAYBACK', 'mishow') == '' then
        reaper.SetExtState('MI_PLAYBACK', 'mishow', '1', true)
      end
    end
  end
  if not S.saida or not M.sl then
    M.dica_tocou, M.dica_parou = nil, nil
    return
  end

  cuidar_do_setlist(agora)
  if M.tocando and M.play_desde then return end   -- o motor ainda espera a posição do play
  local b = resumo()
  local motivo = motivo_de(ant, b)
  if not motivo and (not ultimo_estado or agora - ultimo_estado >= BATIDA) then motivo = 'batida' end
  pos_ant = b.pos
  if motivo then
    mandar_estado(b, motivo)
    ant, ultimo_estado = b, agora
  end
end

-- Só avisa em quem já usou o MI Show: sem o Stage Designer, a falta da saída não é problema.
function S.checar()
  if S.saida or reaper.GetExtState('MI_PLAYBACK', 'mishow') == '' then return {} end
  if not tem_api() then
    return { { texto = 'Esta versão do REAPER não manda SysEx pelo script: o Stage Designer não vai saber a música.' } }
  end
  return { { texto = 'A saída MIDI "MI Show" não apareceu: o Stage Designer não recebe a música nem o setlist. Confira o Driver IAC e Preferences > MIDI Devices.' } }
end

return S
