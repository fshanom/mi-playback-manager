-- Trocas de patch da pedaleira (Valeton GP-200) dentro do projeto do REAPER.
--
-- Cada troca é um item MIDI na faixa PEDALBOARD, com o nome do patch. Quem manda o MIDI é o
-- próprio REAPER, então o show troca de patch em qualquer computador, mesmo com os scripts
-- fechados. Este módulo só monta os itens e escolhe a saída da faixa.
--
-- Medido no REAPER 7.66: ao dar play ou pular, ele manda a última troca ANTES dali na linha do
-- tempo (chase), mesmo que seja de outra música, e em seguida a que começa ali. No loop e na
-- parada no fim da região, a troca da região vizinha não vaza.
--
-- A GP-200 demora uns 40 ms para trocar de patch (medido em 2026-12-30 em duas gravações: o som antigo
-- segue até 12-15 ms, uns 7 ms de silêncio, e o novo chega inteiro perto de 40). Por isso a faixa PEDALBOARD
-- toca adiantada (Media playback offset, P.dados.adianto em ms): os itens ficam no lugar da música, e só o
-- MIDI sai antes. Só a troca de patch tem esse atraso: as faixas dos controles não são adiantadas.

-- A lista de patches vai no projeto (ProjExtState) e fica uma cópia no computador, para
-- começar a do próximo projeto. A saída é guardada pelo NOME: o .RPP guarda o número do
-- dispositivo, que muda de um computador para outro.

local json = require 'json'
local U = require 'util'
local Rg = require 'regioes'
local Mapa = require 'mapa'
local PATCHES = require 'patches_gp200'

local P = {}

P.FAIXA = 'PEDALBOARD'
P.FAIXA_CTL = 'PEDALBOARD CTL'     -- pasta com uma faixa por controle; fica acima, para o patch sair por último
local FAIXA_ANTIGA = 'PEDALEIRA'   -- nome até a versão 0.6
P.dados = nil            -- { saida, canal, bpm, presets = { { id, nome, patch } } }
P.proj = nil
P.MAX_PADS = 8
P.aviso = nil            -- texto do problema da saída (nil = pronta)

local SECAO, CHAVE = 'MI_PLAYBACK', 'pedaleira'
local MARCA_FAIXA, MARCA_ITEM = 'P_EXT:MI_PEDALEIRA', 'P_EXT:MI_PATCH'
local ESPERA_BPM = 0.05  -- s depois do patch: a GP-200 carrega o patch antes de aceitar o BPM
P.MAX_ADIANTO = 100      -- ms
local ADIANTO = 40       -- ms: o que a GP-200 dele leva
local COLADO = 0.005     -- s: troca a essa distância do cursor é a mesma troca
local MAX_SAIDA = 31     -- o REAPER só deixa uma faixa mandar para os dispositivos 0 a 31

-- GP-200 -------------------------------------------------------------------------

-- "01-A" -> 0, "64-D" -> 255; aceita "1a" e "01 A". nil se não for um patch.
function P.numero(txt)
  local g, l = tostring(txt or ''):upper():match('^%s*(%d%d?)%s*%-?%s*([ABCD])%s*$')
  g = tonumber(g)
  if not g or g < 1 or g > 64 then return nil end
  return (g - 1) * 4 + (l:byte() - 65)
end

function P.nome_patch(n) return ('%02d-%s'):format(n // 4 + 1, string.char(65 + n % 4)) end

-- Banco (CC 0): 0 = 01-A a 32-D, 1 = 33-A a 64-D. O manual diz o contrário; conferido na
-- GP-200 em 2026-12-25.
function P.msgs_patch(n, canal)
  local c = canal - 1
  return { string.char(0xB0 | c, 0, n >> 7), string.char(0xC0 | c, n & 127) }
end

function P.msgs_bpm(bpm, canal)
  local n = math.floor(bpm + 0.5)
  if n < 40 or n > 250 then return {} end
  local c = canal - 1
  return { string.char(0xB0 | c, 73, n >> 7), string.char(0xB0 | c, 74, n & 127) }
end

-- dados --------------------------------------------------------------------------

local function knob_salvo(k)
  if type(k) ~= 'table' then return nil end
  local b, p, fx, v = tonumber(k.bloco), tonumber(k.param), tonumber(k.fx), tonumber(k.valor)
  return b and p and fx and v and { bloco = math.floor(b), param = math.floor(p), fx = math.floor(fx), valor = v } or nil
end

local function normalizar(d)
  if type(d) ~= 'table' then d = {} end
  d.versao = 1
  if type(d.saida) ~= 'string' or d.saida == '' then d.saida = 'SINCO' end
  d.bpm = d.bpm == true
  d.adianto = U.clamp(math.floor(tonumber(d.adianto) or ADIANTO), 0, P.MAX_ADIANTO)
  d.canal = U.clamp(math.floor(tonumber(d.canal) or 1), 1, 16)
  local limpos, vistos = {}, {}
  for _, p in ipairs(type(d.presets) == 'table' and d.presets or {}) do
    local n = type(p) == 'table' and P.numero(p.patch)
    if n and type(p.id) == 'string' and p.id ~= '' and not vistos[p.id] then
      vistos[p.id] = true
      limpos[#limpos + 1] = { id = p.id, nome = tostring(p.nome or ''), patch = P.nome_patch(n),
        mod = type(p.mod) == 'string' and p.mod:match('^[01]+$') or nil,   -- módulos ligados nele (gp200.lua)
        vol = tonumber(p.vol) and U.clamp(math.floor(tonumber(p.vol)), -1, 100) or nil,
        k1 = knob_salvo(p.k1), k2 = knob_salvo(p.k2), knobs = p.knobs == true or nil }   -- knobs: já foram lidos
    end
  end
  d.presets = limpos
  local faixas = {}        -- "<efeito>:<parâmetro>" -> { no 0 do knob, no 100 }
  for ch, f in pairs(type(d.faixas) == 'table' and d.faixas or {}) do
    if type(ch) == 'string' and type(f) == 'table' and tonumber(f[1]) and tonumber(f[2]) then faixas[ch] = { tonumber(f[1]), tonumber(f[2]) } end
  end
  d.faixas = faixas
  local pads = {}
  for _, m in ipairs(type(d.pads) == 'table' and d.pads or {}) do
    if type(m) == 'table' and type(m.ids) == 'table' then
      local ids = {}
      for _, id in ipairs(m.ids) do if vistos[id] and #ids < P.MAX_PADS then ids[#ids + 1] = id end end
      pads[#pads + 1] = { regiao = m.regiao, nome = tostring(m.nome or ''), ids = ids }
    end
  end
  d.pads = pads
  return d
end

local function ler(txt)
  if not txt or txt == '' then return nil end
  local ok, d = pcall(json.decode, txt)
  return ok and type(d) == 'table' and d or nil
end

-- Lê a lista do projeto. Sem lista no projeto, começa com a última usada neste computador;
-- sem nenhum preset, com os patches do show (patches_gp200.lua).
function P.carregar(proj)
  P.proj = proj
  local ok, txt = reaper.GetProjExtState(proj, SECAO, CHAVE)
  local d = ok == 1 and ler(txt) or nil
  local copia = ler(reaper.GetExtState(SECAO, CHAVE))
  P.dados = normalizar(d or copia)
  P.no_projeto = d ~= nil and #P.dados.presets > 0   -- senão a lista é gravada na 1ª troca
  if #P.dados.presets == 0 and copia then P.dados.presets = normalizar(copia).presets end
  if #P.dados.presets == 0 then
    P.dados.presets = PATCHES
    normalizar(P.dados)
  end
  if P.no_projeto then P.guardar_copia() end
end

function P.guardar_copia()
  local txt = json.encode(P.dados)
  if reaper.GetExtState(SECAO, CHAVE) ~= txt then reaper.SetExtState(SECAO, CHAVE, txt, true) end
end

function P.salvar()
  P.dados = normalizar(P.dados)
  reaper.SetProjExtState(P.proj, SECAO, CHAVE, json.encode(P.dados))
  reaper.MarkProjectDirty(P.proj)
  P.no_projeto = true
  P.guardar_copia()
end

function P.preset(id)
  for i, p in ipairs(P.dados.presets) do if p.id == id then return p, i end end
end

function P.rotulo(p) return (p.nome ~= '' and p.nome or 'Sem nome') .. ' · ' .. p.patch end

-- saída --------------------------------------------------------------------------

function P.saidas()
  local lista = {}
  for i = 0, reaper.GetNumMIDIOutputs() - 1 do
    local ok, nome = reaper.GetMIDIOutputName(i, '')
    if ok and nome ~= '' then lista[#lista + 1] = { num = i, nome = nome } end
  end
  return lista
end

-- A saída guardada, achada pelo nome. O nome inteiro vem antes do pedaço ("SINCO" dentro de
-- "Jieli Technology - SINCO"), e um número que serve para a faixa vem antes de um que não serve.
function P.achar_saida()
  local quer = P.dados.saida:lower()
  local melhor, nota_melhor
  for _, s in ipairs(P.saidas()) do
    local n = s.nome:lower()
    local nota = n == quer and 2 or n:find(quer, 1, true) and 1 or 0
    if nota > 0 then
      if s.num <= MAX_SAIDA then nota = nota + 10 end
      if not melhor or nota > nota_melhor then melhor, nota_melhor = s, nota end
    end
  end
  return melhor
end

-- A saída está ligada em Preferences > MIDI Devices? nil = não deu para saber.
-- O REAPER não conta isso pela API: está no reaper.ini, um bit por dispositivo.
local SUFIXO = { [0] = '', '_h', '_x', '_x_h' }
function P.saida_ligada(num, chave)
  local suf = SUFIXO[num // 32]
  local f = suf and io.open(reaper.get_ini_file(), 'r')
  if not f then return nil end
  local txt = f:read('a')
  f:close()
  local v = tonumber(txt:match('\n' .. (chave or 'midiouts') .. suf .. '=(%-?%d+)'))
  if not v then return nil end
  return (v >> (num % 32)) & 1 == 1
end

-- O receptor sem fio só ouve um por vez: conectado neste computador por Bluetooth, ele não
-- recebe nada do dongle. O nome dele é "MidiPortA", mas no Mac o REAPER chama de "sincoaudio -
-- ble device - Bluetooth" tanto ele quanto o controlador de pé Chocolate (FootCtrlPlus), do mesmo
-- fabricante, que pode ficar conectado. Quem sabe qual dos dois é, é o macOS: pergunta em segundo
-- plano (0,15 s), só quando essas portas mudam e mais uma vez logo depois. Na dúvida, não avisa.
local RECEPTOR = 'midiport'
P.comando_bluetooth = '/usr/sbin/system_profiler -json SPBluetoothDataType'
local ble = { portas = '', conectado = false }

local function perguntar_ao_mac()
  ble.arq = ble.arq or (os.getenv('TMPDIR') or '/tmp/'):gsub('/?$', '/') .. 'mi-bluetooth-' .. U.uid() .. '.json'
  os.remove(ble.arq)
  reaper.ExecProcess(("/bin/sh -c \"%s > '%s.parte' && mv '%s.parte' '%s' || rm -f '%s.parte'\"")
    :format(P.comando_bluetooth, ble.arq, ble.arq, ble.arq, ble.arq), -1)
  ble.esperando = true
end

local function ler_resposta()
  local f = ble.esperando and io.open(ble.arq, 'r')
  if not f then return end
  local d = ler(f:read('a'))
  f:close()
  os.remove(ble.arq)
  ble.esperando = false
  local info = d and type(d.SPBluetoothDataType) == 'table' and d.SPBluetoothDataType[1] or {}
  ble.conectado = false
  for _, aparelho in ipairs(type(info.device_connected) == 'table' and info.device_connected or {}) do
    for nome in pairs(aparelho) do
      if tostring(nome):lower():find(RECEPTOR, 1, true) then ble.conectado = true end
    end
  end
end

local function receptor_no_bluetooth(saida)
  if not saida.nome:lower():find('sinco', 1, true) or saida.nome:lower():find('bluetooth', 1, true) then return false end
  local portas = ''
  for _, s in ipairs(P.saidas()) do
    local n = s.nome:lower()
    if n:find('bluetooth', 1, true) then
      if n:find(RECEPTOR, 1, true) then return true end   -- onde o nome do aparelho aparece
      if n:find('sinco', 1, true) then portas = portas .. s.num .. ' ' end
    end
  end
  if portas == '' or not reaper.GetOS():find('OSX') and not reaper.GetOS():find('macOS') then
    ble.portas, ble.conectado, ble.esperando, ble.de_novo = portas, false, false, nil
    return false
  end
  local agora = reaper.time_precise()
  if portas ~= ble.portas then
    ble.portas, ble.de_novo = portas, agora + 8
    perguntar_ao_mac()
  elseif ble.de_novo and agora > ble.de_novo then
    ble.de_novo = nil
    perguntar_ao_mac()
  end
  ler_resposta()
  return ble.conectado
end

-- Com esta opção desligada, dar play no meio da música não manda o patch que vale ali.
local CHASE = 41992      -- Options: Chase MIDI note-on/CC/PC/pitch in project playback
function P.ver_chase() P.sem_chase = reaper.GetToggleCommandState(CHASE) == 0 end
function P.ligar_chase()
  if reaper.GetToggleCommandState(CHASE) == 0 then reaper.Main_OnCommand(CHASE, 0) end
  P.ver_chase()
end

function P.faixa(proj)
  proj = proj or P.proj
  local por_nome
  for i = 0, reaper.CountTracks(proj) - 1 do
    local tr = reaper.GetTrack(proj, i)
    local _, marca = reaper.GetSetMediaTrackInfo_String(tr, MARCA_FAIXA, '', false)
    if marca == '1' then return tr end
    local _, nome = reaper.GetSetMediaTrackInfo_String(tr, 'P_NAME', '', false)
    if nome == P.FAIXA or nome == FAIXA_ANTIGA then por_nome = por_nome or tr end
  end
  return por_nome
end

-- As faixas dos controles, na ordem do projeto: { tr, cc }. Sem cc, é a pasta PEDALBOARD CTL.
function P.faixas_ctl()
  local lista = {}
  for i = 0, reaper.CountTracks(P.proj) - 1 do
    local tr = reaper.GetTrack(P.proj, i)
    local _, marca = reaper.GetSetMediaTrackInfo_String(tr, MARCA_FAIXA, '', false)
    if marca == 'ctl' or marca:match('^ctl:%d+$') then lista[#lista + 1] = { tr = tr, cc = tonumber(marca:match('%d+')) } end
  end
  return lista
end

-- Os itens dos controles: { item, mudo }.
function P.itens_ctl()
  local lista = {}
  for _, f in ipairs(P.faixas_ctl()) do
    local muda = reaper.GetMediaTrackInfo_Value(f.tr, 'B_MUTE') == 1
    for i = 0, reaper.CountTrackMediaItems(f.tr) - 1 do
      local it = reaper.GetTrackMediaItem(f.tr, i)
      lista[#lista + 1] = { item = it, mudo = muda or reaper.GetMediaItemInfo_Value(it, 'B_MUTE') == 1 }
    end
  end
  return lista
end

-- Aponta a faixa para a saída certa deste computador. Devolve true se mexeu.
-- Sem o dongle, deixa como está: não troca por outra saída.
function P.acertar_saida()
  local tr, ctls = P.faixa(), P.faixas_ctl()
  local muda, abaixo       -- nomes das faixas com problema
  for _, f in ipairs(ctls) do
    local _, nome = reaper.GetSetMediaTrackInfo_String(f.tr, 'P_NAME', '', false)
    if reaper.GetMediaTrackInfo_Value(f.tr, 'B_MUTE') == 1 and (not f.cc or reaper.CountTrackMediaItems(f.tr) > 0) then muda = muda or nome end
    if tr and reaper.GetMediaTrackInfo_Value(f.tr, 'IP_TRACKNUMBER') > reaper.GetMediaTrackInfo_Value(tr, 'IP_TRACKNUMBER') then abaixo = abaixo or nome end
  end
  if tr then
    local _, nome = reaper.GetSetMediaTrackInfo_String(tr, 'P_NAME', '', false)
    if nome == FAIXA_ANTIGA then reaper.GetSetMediaTrackInfo_String(tr, 'P_NAME', P.FAIXA, true) end
  end
  local s = P.achar_saida()
  P.saida = s
  if not s then
    P.aviso = ('A saída "%s" não está ligada neste computador.'):format(P.dados.saida)
    return false
  end
  if s.num > MAX_SAIDA then
    P.aviso = ('"%s" é o dispositivo %d, e uma faixa do REAPER só alcança até o %d.'):format(s.nome, s.num, MAX_SAIDA)
    return false
  end
  if P.saida_ligada(s.num) == false then
    P.aviso = ('"%s" está desligada em Preferences > MIDI Devices: ligue com Enable output.'):format(s.nome)
  elseif tr and reaper.GetMediaTrackInfo_Value(tr, 'B_MUTE') == 1 then
    P.aviso = 'A faixa PEDALBOARD está muda: nada vai para o pedalboard.'
  elseif muda then
    P.aviso = ('A faixa %s está muda: o que está nela não vai para o pedalboard.'):format(muda)
  elseif abaixo then
    P.aviso = ('A faixa %s precisa ficar acima da PEDALBOARD: arraste para cima.'):format(abaixo)
  elseif receptor_no_bluetooth(s) then
    P.aviso = 'O receptor do pedalboard está conectado por Bluetooth, e assim o dongle não chega nele. Desconecte o MidiPortA no Bluetooth do computador.'
  else
    P.aviso = nil
  end
  local valor = s.num << 5   -- canal 0 = manda como está no item
  local mexeu = false
  local function apontar(f, v)
    if reaper.GetMediaTrackInfo_Value(f, 'I_MIDIHWOUT') ~= v then
      reaper.SetMediaTrackInfo_Value(f, 'I_MIDIHWOUT', v)
      mexeu = true
    end
  end
  if tr then apontar(tr, valor) end
  for _, f in ipairs(ctls) do apontar(f.tr, f.cc and valor or -1) end   -- a pasta não manda nada
  return mexeu
end

local function nova_faixa(i, nome, marca)
  if reaper.InsertTrackInProject then reaper.InsertTrackInProject(P.proj, i, 0)
  else reaper.InsertTrackAtIndex(i, false) end
  local tr = reaper.GetTrack(P.proj, i)
  reaper.GetSetMediaTrackInfo_String(tr, 'P_NAME', nome, true)
  reaper.GetSetMediaTrackInfo_String(tr, MARCA_FAIXA, marca, true)
  reaper.SetMediaTrackInfo_Value(tr, 'B_MAINSEND', 0)
  P.acertar_saida()
  return tr
end

local function criar_faixa()
  return P.faixa() or nova_faixa(reaper.CountTracks(P.proj), P.FAIXA, '1')
end

local function criar_pasta()
  for _, f in ipairs(P.faixas_ctl()) do if not f.cc then return f.tr end end
  local n = reaper.GetMediaTrackInfo_Value(criar_faixa(), 'IP_TRACKNUMBER')   -- conta a partir de 1
  return nova_faixa(math.floor(n) - 1, P.FAIXA_CTL, 'ctl')
end

-- As faixas que podem existir dentro da pasta, em ordem: { cc, nome }. efeitos.lua e valores.lua completam.
P.controles = {}

-- A faixa de um controle, criada na primeira vez que ele é usado.
function P.criar_faixa_ctl(cc)
  local ordem = {}
  for i, c in ipairs(P.controles) do ordem[c[1]] = i end
  local pasta = criar_pasta()
  local antes              -- a última faixa que vem antes desta
  for _, f in ipairs(P.faixas_ctl()) do
    if f.cc == cc then return f.tr end
    if f.cc and (ordem[f.cc] or 0) < ordem[cc] then antes = f.tr end
  end
  local function nivel(tr, v)
    if v then reaper.SetMediaTrackInfo_Value(tr, 'I_FOLDERDEPTH', v) end
    return reaper.GetMediaTrackInfo_Value(tr, 'I_FOLDERDEPTH')
  end
  local vizinha = antes or pasta
  local era = nivel(vizinha)
  local tr = nova_faixa(math.floor(reaper.GetMediaTrackInfo_Value(vizinha, 'IP_TRACKNUMBER')), P.controles[ordem[cc]][2], 'ctl:' .. cc)
  if antes then nivel(antes, math.max(0, era)); nivel(tr, math.min(0, era))
  elseif era == 1 then nivel(tr, 0)
  else nivel(pasta, 1); nivel(tr, era - 1) end
  return tr
end

-- As marcas dos itens que são daqui: { marca, function(texto) -> cc da faixa dele, 'patch' ou nil }.
P.marcas = { { MARCA_ITEM, function() return 'patch' end } }

-- Leva para a faixa certa o item colado em outra, e separa o que a versão 0.8.0 deixou junto. Sem ponto de undo.
-- Não tira nada de faixa muda nem de cópia da própria faixa: pode ser guardado de propósito.
function P.arrumar_faixas()
  local mudar = {}
  for i = 0, reaper.CountTracks(P.proj) - 1 do
    local tr = reaper.GetTrack(P.proj, i)
    local _, da_faixa = reaper.GetSetMediaTrackInfo_String(tr, MARCA_FAIXA, '', false)
    if da_faixa == 'ctl' or reaper.GetMediaTrackInfo_Value(tr, 'B_MUTE') == 0 then
      for j = 0, reaper.CountTrackMediaItems(tr) - 1 do
        local it = reaper.GetTrackMediaItem(tr, j)
        local take = reaper.GetActiveTake(it)
        if take and reaper.TakeIsMIDI(take) then
          for _, m in ipairs(P.marcas) do
            local _, txt = reaper.GetSetMediaItemInfo_String(it, m[1], '', false)
            local vai = txt ~= '' and m[2](txt)
            if vai then
              if da_faixa ~= (vai == 'patch' and '1' or 'ctl:' .. vai) then mudar[#mudar + 1] = { it, vai, tr } end
              break
            end
          end
        end
      end
    end
  end
  local n = 0
  for _, m in ipairs(mudar) do
    local para = m[2] == 'patch' and criar_faixa() or m[2] ~= 'patch' and P.criar_faixa_ctl(m[2])
    if para ~= m[3] and reaper.MoveMediaItemToTrack(m[1], para) then n = n + 1 end
  end
  return n
end

-- Manda direto para a pedaleira, sem passar pela faixa (botão de testar). Sai pelo mesmo
-- lugar das trocas do show, mesmo com a GP-200 no cabo USB: o cabo é só para escanear.
function P.testar(p) return P.mandar(P.msgs_patch(P.numero(p.patch), P.dados.canal)) end

-- Um comando avulso (CTRL, módulo, volume...): ver comandos_gp200.lua.
function P.mandar_cc(cc, valor) return P.mandar({ string.char(0xB0 | P.dados.canal - 1, cc, valor) }) end

function P.mandar(msgs)
  local s = P.achar_saida()
  if not s then return false end
  for _, m in ipairs(msgs) do
    if reaper.APIExists('SendMIDIMessageToHardware') then
      reaper.SendMIDIMessageToHardware(s.num, m)
    else
      reaper.StuffMIDIMessage(16 + s.num, m:byte(1), m:byte(2), m:byte(3) or 0)
    end
  end
  return true
end

-- trocas ------------------------------------------------------------------------------

-- Quanto antes de pos sai o patch, em s. Colada no fim de outra música a troca não é adiantada: sairia
-- ainda na música de antes, no loop dela ou na parada (medido no REAPER 7.66).
local function adianto_em(pos)
  local s = P.dados.adianto / 1000
  local antes = s > 0 and Rg.na_posicao(pos - s)
  return antes and antes ~= P.musica_em(pos) and 0 or s
end

-- As trocas do projeto, na ordem: { item, id, pos, fim, preset, adianto }.
function P.trocas()
  local lista = {}
  local tr = P.faixa()
  if not tr then return lista end
  for i = 0, reaper.CountTrackMediaItems(tr) - 1 do
    local it = reaper.GetTrackMediaItem(tr, i)
    local _, id = reaper.GetSetMediaItemInfo_String(it, MARCA_ITEM, '', false)
    if id ~= '' then
      local pos = reaper.GetMediaItemInfo_Value(it, 'D_POSITION')
      lista[#lista + 1] = {
        item = it, id = id, pos = pos, fim = pos + reaper.GetMediaItemInfo_Value(it, 'D_LENGTH'),
        mudo = reaper.GetMediaItemInfo_Value(it, 'B_MUTE') == 1, preset = P.preset(id),
        adianto = adianto_em(pos),
      }
    end
  end
  table.sort(lista, function(a, b) return a.pos < b.pos end)
  return lista
end

-- A região (música) onde uma troca vale. Colada no começo, já é da música que começa ali.
function P.musica_em(pos) return Rg.na_posicao(pos + COLADO) end

-- A troca que vale numa posição: a última antes dela, na mesma música.
function P.valendo(trocas, pos)
  local r = P.musica_em(pos)
  local achou
  for _, t in ipairs(trocas) do
    if t.pos > pos + COLADO then break end
    if not t.mudo and P.musica_em(t.pos) == r then achou = t end
  end
  return achou
end

-- Um trecho de controle que acaba numa troca tem que acabar antes de o patch sair, senão o que ele manda no
-- fim cai no patch novo. Devolve até onde ele pode mandar.
function P.antes_da_troca(trocas, fim)
  for _, t in ipairs(trocas) do
    if not t.mudo and fim > t.pos - t.adianto and fim < t.pos + 0.01 then return t.pos - t.adianto end
  end
  return fim
end

-- O que o item tem que mandar: { { seg, msg } }, em ordem. A faixa toca adiantada: o que não pode ser
-- adiantado vai mais para dentro do item, na mesma medida.
local function eventos(t, ini, fim)
  local ev = {}
  local function por(seg, msgs) for _, m in ipairs(msgs) do ev[#ev + 1] = { seg, m } end end
  local s = P.dados.adianto / 1000
  local comeco = math.max(ini, math.min(ini + s - t.adianto, fim - COLADO))
  por(comeco, P.msgs_patch(P.numero(t.preset.patch), P.dados.canal))
  -- Medido no REAPER 7.66: ao parar e no fim do item ele devolve a zero os CCs que mandou, e
  -- a pedaleira receberia "BPM 0". Por isso o BPM só vai se a pessoa ligar.
  if not P.dados.bpm then return ev end
  local ultimo
  for _, pt in ipairs(Mapa.tempo(P.proj, { ini = ini, fim = fim })) do
    local bpm = math.floor(pt[3] + 0.5)
    local seg = math.max(pt[2] + s, comeco + ESPERA_BPM)
    if bpm ~= ultimo and seg < fim then
      por(seg, P.msgs_bpm(bpm, P.dados.canal))
      ultimo = bpm
    end
  end
  return ev
end

-- ev: { seg, msg, forma e mudo (bits do REAPER), tensao, auto }. Devolve também onde ficaram os automáticos.
local function empacotar(take, ev, fim)
  local partes, ant, autos = {}, 0, {}
  local function por(ppq, msg, bits)
    partes[#partes + 1] = string.pack('i4Bs4', ppq - ant, bits or 0, msg)
    ant = ppq
  end
  local function ppq(seg) return math.max(ant, math.floor(reaper.MIDI_GetPPQPosFromProjTime(take, seg) + 0.5)) end
  for _, e in ipairs(ev) do
    por(ppq(e[1]), e[2], e[3])
    if e.auto then autos[#autos + 1] = ('%d:%d'):format(ant, e[2]:byte(3)) end
    if e[4] then por(ant, '\xFF\x0FCCBZ \0' .. string.pack('<f', e[4])) end   -- curva do editor MIDI
  end
  por(ppq(fim), '\xB0\x7B\x00')   -- fim do item (o REAPER usa essa mensagem e não a manda)
  return table.concat(partes), table.concat(autos, ';')
end

-- Deixa um item com este fim, nome e eventos. Devolve true se mexeu, e onde ficaram os eventos automáticos.
function P.arrumar_item(t, fim, nome, ev)
  local it, mexeu = t.item, false
  local take = reaper.GetActiveTake(it)
  if not take or not reaper.TakeIsMIDI(take) then return false, '' end
  if reaper.GetMediaItemInfo_Value(it, 'B_LOOPSRC') ~= 0 then
    reaper.SetMediaItemInfo_Value(it, 'B_LOOPSRC', 0); mexeu = true
  end
  -- item aparado pela frente ou cortado: a troca tem que ficar no começo dele
  if math.abs(reaper.GetMediaItemTakeInfo_Value(take, 'D_STARTOFFS')) > 1e-9 then
    reaper.SetMediaItemTakeInfo_Value(take, 'D_STARTOFFS', 0); mexeu = true
  end
  if math.abs(t.fim - fim) > 0.0005 then
    reaper.SetMediaItemInfo_Value(it, 'D_LENGTH', fim - t.pos); mexeu = true
    t.fim = fim
  end
  local _, atual = reaper.GetSetMediaItemTakeInfo_String(take, 'P_NAME', '', false)
  if atual ~= nome then reaper.GetSetMediaItemTakeInfo_String(take, 'P_NAME', nome, true); mexeu = true end
  local buf, autos = empacotar(take, ev, fim)
  local ok, tem = reaper.MIDI_GetAllEvts(take, '')
  if not ok or tem ~= buf then
    reaper.MIDI_SetAllEvts(take, buf)
    mexeu = true
  end
  if mexeu then reaper.UpdateItemInProject(it) end
  return mexeu, autos
end

-- Põe o adiantamento na faixa das trocas. Anda junto com o MIDI dos itens, que conta com ele.
local function adiantar_faixa()
  local tr = P.faixa()
  if not tr then return false end
  local s = -P.dados.adianto / 1000
  local desligado = s == 0 and 1 or 0        -- bit 1 desliga; bit 2 seria em samples
  if math.abs(reaper.GetMediaTrackInfo_Value(tr, 'D_PLAY_OFFSET') - s) < 1e-6
    and reaper.GetMediaTrackInfo_Value(tr, 'I_PLAY_OFFSET_FLAG') == desligado then return false end
  reaper.SetMediaTrackInfo_Value(tr, 'D_PLAY_OFFSET', s)
  reaper.SetMediaTrackInfo_Value(tr, 'I_PLAY_OFFSET_FLAG', desligado)
  return true
end

-- Cada troca vai até a próxima, ou até o fim da música. Também conserta o que foi mexido na
-- mão (arrastar, colar, cortar, aparar) e refaz o MIDI se o patch ou o andamento mudou.
-- Não cria ponto de undo: assim o ⌘Z continua desfazendo o que a pessoa fez.
function P.acertar_trocas()
  local n = P.arrumar_faixas()
  if adiantar_faixa() then n = n + 1 end
  local lista = P.trocas()
  for i, t in ipairs(lista) do
    local prox = lista[i + 1]
    while prox and prox.pos - t.pos < COLADO do i = i + 1; prox = lista[i + 1] end
    local r = P.musica_em(t.pos)
    local fim = r and r.fim or (prox and prox.pos) or t.fim
    if prox and prox.pos < fim then fim = prox.pos end
    if fim - t.pos < 0.01 then fim = t.fim end
    if t.preset and P.arrumar_item(t, fim, P.rotulo(t.preset), eventos(t, t.pos, fim)) then n = n + 1 end
  end
  if P.acertar_efeitos then n = n + P.acertar_efeitos(lista) end
  if n > 0 then reaper.UpdateArrange() end
  return n
end

local com_undo
function P.com_undo(nome, f)
  reaper.Undo_BeginBlock2(P.proj)
  reaper.PreventUIRefresh(1)
  local ok, err = xpcall(f, debug.traceback)
  reaper.PreventUIRefresh(-1)
  reaper.Undo_EndBlock2(P.proj, 'Pedalboard: ' .. nome, -1)
  reaper.UpdateArrange()
  if not ok then error(err, 0) end
end

com_undo = P.com_undo

-- Põe a troca em pos. Se já há uma ali, só muda o patch dela.
function P.por(preset, pos)   -- também com a música tocando: o REAPER só repete o mesmo patch, na mesma hora
  com_undo('troca para ' .. P.rotulo(preset), function()
    if not P.no_projeto then P.salvar() end
    local tr = criar_faixa()
    for _, t in ipairs(P.trocas()) do
      if math.abs(t.pos - pos) < COLADO then
        reaper.GetSetMediaItemInfo_String(t.item, MARCA_ITEM, preset.id, true)
        P.acertar_trocas()
        return
      end
    end
    local it = reaper.CreateNewMIDIItemInProj(tr, pos, pos + 1, false)
    reaper.GetSetMediaItemInfo_String(it, MARCA_ITEM, preset.id, true)
    P.acertar_trocas()
  end)
end

-- pads --------------------------------------------------------------------------------------

local SEM_ACENTO = { ['á']='a', ['à']='a', ['â']='a', ['ã']='a', ['é']='e', ['ê']='e', ['í']='i', ['ó']='o',
  ['ô']='o', ['õ']='o', ['ú']='u', ['ü']='u', ['ç']='c', ['Á']='a', ['À']='a', ['Â']='a', ['Ã']='a', ['É']='e',
  ['Ê']='e', ['Í']='i', ['Ó']='o', ['Ô']='o', ['Õ']='o', ['Ú']='u', ['Ç']='c' }
function P.simples(txt) return (txt:gsub('[\xC3][\x80-\xBF]', SEM_ACENTO):lower()) end

local achar_pads
function P.achar_pads(r)
  local nome = r and r.nome or ''
  for _, m in ipairs(P.dados.pads) do if r and r.guid and m.regiao == r.guid then return m end end
  for _, m in ipairs(P.dados.pads) do if m.nome == nome then return m end end   -- a música em outro projeto
end

achar_pads = P.achar_pads

-- Os presets dos pads de uma música. Enquanto ninguém escolheu, sugere os que ela já usa e os que
-- têm o nome dela ("Movediça Clean"); nomes repetidos em outros bancos ficam de fora.
function P.pads(r, trocas)
  local m = achar_pads(r)
  local lista, tem, nomes = {}, {}, {}
  local function por(p)
    if p and not tem[p.id] and #lista < P.MAX_PADS then
      tem[p.id], nomes[P.simples(p.nome)] = true, true
      lista[#lista + 1] = p
    end
  end
  if m then
    for _, id in ipairs(m.ids) do por(P.preset(id)) end
    return lista
  end
  if not r then return lista end
  for _, t in ipairs(trocas) do if P.musica_em(t.pos) == r then por(t.preset) end end
  for palavra in P.simples(r.nome):gmatch('%w+') do
    if #palavra >= 4 then
      for _, p in ipairs(P.dados.presets) do
        local n = P.simples(p.nome)
        if not nomes[n] and n:match('^%w+') == palavra then por(p) end
      end
    end
  end
  return lista
end

-- Fixa a sugestão: sem isso, a troca que o pad gravou mudaria a ordem deles.
function P.fixar_pads(r, lista) if not achar_pads(r) then P.guardar_pads(r, lista) end end

function P.por_no_pad(r, lista, preset)
  for _, p in ipairs(lista) do if p.id == preset.id then return P.fixar_pads(r, lista) end end
  if #lista < P.MAX_PADS then lista[#lista + 1] = preset end
  P.guardar_pads(r, lista)
end

-- Desfaz a última troca posta aqui. Não mexe em outra edição que tenha vindo depois.
function P.pode_desfazer()
  local u = reaper.Undo_CanUndo2(P.proj)
  return u and u:find('Pedalboard: ', 1, true) == 1
end
function P.desfazer() if P.pode_desfazer() then reaper.Undo_DoUndo2(P.proj) end end

function P.guardar_pads(r, lista)
  local m = achar_pads(r)
  if not m then m = {}; table.insert(P.dados.pads, m) end
  m.regiao, m.nome, m.ids = r and r.guid, r and r.nome or '', {}
  for i, p in ipairs(lista) do m.ids[i] = p.id end
  P.salvar()
end

-- As partes da música: um item por marker dentro dela, e o começo se nenhum marker estiver ali.
-- Cada parte traz a troca que está nela (se houver). Devolve também as trocas fora dos markers.
local NO_MARKER = 0.02
function P.partes(r, trocas)
  local partes, soltas = {}, {}
  for _, m in ipairs(Rg.markers) do
    if m.pos > r.ini - COLADO and m.pos < r.fim - COLADO then partes[#partes + 1] = { pos = m.pos, nome = m.nome } end
  end
  if not partes[1] or partes[1].pos > r.ini + 0.05 then table.insert(partes, 1, { pos = r.ini, nome = 'Começo' }) end
  for _, t in ipairs(trocas) do
    if P.musica_em(t.pos) == r then
      local dona
      for _, p in ipairs(partes) do if not p.troca and math.abs(p.pos - t.pos) < NO_MARKER then dona = p; break end end
      if dona then dona.troca = t else soltas[#soltas + 1] = t end
    end
  end
  return partes, soltas
end

function P.tirar(t)
  com_undo('tira a troca', function()
    reaper.DeleteTrackMediaItem(reaper.GetMediaItemTrack(t.item), t.item)
    P.acertar_trocas()
  end)
end

-- Muda nome ou patch de um preset: todas as trocas dele acompanham.
function P.editar(preset, nome, patch)
  com_undo('muda o patch', function()
    patch = P.nome_patch(P.numero(patch))
    if patch ~= preset.patch then preset.mod, preset.vol, preset.k1, preset.k2, preset.knobs = nil, nil, nil, nil, nil end
    preset.nome, preset.patch = nome, patch
    P.salvar()
    P.acertar_trocas()
  end)
end

function P.novo(nome, patch)
  local p = { id = U.uid(), nome = nome, patch = P.nome_patch(P.numero(patch)) }
  local lista = P.dados.presets
  local i = 1
  while lista[i] and P.numero(lista[i].patch) <= P.numero(p.patch) do i = i + 1 end
  table.insert(lista, i, p)
  P.salvar()
  return P.preset(p.id)
end

-- O que muda na lista com os patches lidos da pedaleira ({ n, nome }), do banco de até o ate.
function P.comparar(lidos, de, ate)
  local tem = {}
  for _, p in ipairs(P.dados.presets) do
    local n = P.numero(p.patch)
    tem[n] = tem[n] or {}
    table.insert(tem[n], p)
  end
  local novos, outros = {}, {}
  for _, l in ipairs(lidos) do
    local banco = l.n // 4 + 1
    if banco >= de and banco <= ate then
      if not tem[l.n] then novos[#novos + 1] = l
      else
        for _, p in ipairs(tem[l.n]) do
          if p.nome ~= l.nome then outros[#outros + 1] = { n = l.n, nome = l.nome, preset = p } end
        end
      end
    end
  end
  return novos, outros
end

-- Guarda o que cada patch da lista traz: módulos ligados, volume e knobs. Devolve de quantos se soube.
function P.guardar_modulos(lidos)
  local mod, n = {}, 0
  for _, l in ipairs(lidos) do mod[P.nome_patch(l.n)] = l end
  for _, p in ipairs(P.dados.presets) do
    local m = mod[p.patch]
    if m and m.mod then
      n = n + 1
      p.mod, p.vol, p.k1, p.k2, p.knobs = m.mod, m.vol, m.k1, m.k2, true
    end
  end
  if n > 0 then P.salvar(); P.acertar_trocas() end
  return n
end

function P.guardar_faixa(k, f)
  P.dados.faixas[k.fx .. ':' .. k.param] = f
  P.salvar()
  P.acertar_trocas()
end

-- Os que já estão na lista mantêm o id: as trocas marcadas continuam valendo.
function P.importar(novos, outros)
  com_undo('importa os patches da GP-200', function()
    for _, o in ipairs(outros or {}) do o.preset.nome = o.nome end
    local lista = P.dados.presets
    for _, l in ipairs(novos) do lista[#lista + 1] = { id = U.uid(), nome = l.nome, patch = P.nome_patch(l.n), mod = l.mod, vol = l.vol,
      k1 = l.k1, k2 = l.k2, knobs = l.mod and true or nil } end
    local ordem = {}
    for i, p in ipairs(lista) do ordem[p] = i end
    table.sort(lista, function(a, b)
      local x, y = P.numero(a.patch), P.numero(b.patch)
      if x ~= y then return x < y end
      return ordem[a] < ordem[b]
    end)
    P.salvar()
    P.acertar_trocas()
  end)
end

function P.usos(preset, trocas)
  local n = 0
  for _, t in ipairs(trocas) do if t.id == preset.id then n = n + 1 end end
  return n
end

function P.excluir(preset)
  local _, i = P.preset(preset.id)
  if i then table.remove(P.dados.presets, i); P.salvar() end
end

return P
