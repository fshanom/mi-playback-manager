-- Controle por MIDI com "MIDI learn" nos botões da janela.
--
-- Lê as entradas MIDI do REAPER (MIDI_GetRecentInputEvent) a cada quadro. Cada comando
-- guarda a mensagem aprendida (nota, CC ou program change, com canal) e o NOME do
-- dispositivo: só dispara vindo dele. Isso importa porque o MIDI que o próprio projeto
-- gera (ex.: track de luz) volta como entrada pelo "REAPER Loopback" e pelo IAC; essas
-- entradas são ignoradas no aprender, e um mapeamento nunca casa com outro dispositivo.
--
-- O mapa vale para todos os projetos (o controlador é o mesmo): ExtState persistente.
-- Só funciona com a janela aberta. Pela lista de ações do REAPER também dá para mapear.

local json = require 'json'

local MIDI = {}

MIDI.COMANDOS = {
  { id = 'anterior', nome = 'ANTERIOR' },
  { id = 'comeco', nome = 'DO COMEÇO' },
  { id = 'pausa', nome = 'PLAY / PAUSE' },
  { id = 'parar', nome = 'PARAR' },
  { id = 'loop', nome = 'LOOP' },
  { id = 'proxima', nome = 'PRÓXIMA' },
}

MIDI.mapa = {}           -- id do comando -> { tipo, canal, num, disp }
MIDI.aprendendo = nil    -- id do comando esperando a mensagem
MIDI.ultimo = nil        -- última mensagem recebida (texto), para a tela
MIDI.disponivel = reaper.MIDI_GetRecentInputEvent ~= nil

local SECAO, CHAVE = 'MI_PLAYBACK', 'midi'
local REPIQUE = 0.12     -- s: ignora repetição do mesmo controle (CC que manda 127 várias vezes)
local IGNORAR = { 'loopback', 'iac' }

local seq_visto = nil
local ultimo_disparo = {}
local nomes_disp = {}

function MIDI.carregar()
  local txt = reaper.GetExtState(SECAO, CHAVE)
  local ok, m = pcall(json.decode, txt)
  MIDI.mapa = (ok and type(m) == 'table') and m or {}
end

function MIDI.salvar()
  reaper.SetExtState(SECAO, CHAVE, json.encode(MIDI.mapa), true)
end

local function nome_disp(dev)
  if nomes_disp[dev] == nil then
    local ok, nome = reaper.GetMIDIInputName(dev, '')
    nomes_disp[dev] = (ok and nome ~= '') and nome or ('dispositivo ' .. dev)
  end
  return nomes_disp[dev]
end

local function ignorado(nome)
  local n = nome:lower()
  for _, p in ipairs(IGNORAR) do if n:find(p, 1, true) then return true end end
  return false
end

-- bytes -> { tipo, canal, num, aperto } ; aperto = deve disparar
local function decodificar(buf)
  if #buf < 2 then return nil end
  local st, d1, d2 = buf:byte(1), buf:byte(2), buf:byte(3) or 0
  local tipo_byte, canal = st & 0xF0, (st & 0x0F) + 1
  if tipo_byte == 0x90 then
    return { tipo = 'nota', canal = canal, num = d1, aperto = d2 > 0 }
  elseif tipo_byte == 0x80 then
    return { tipo = 'nota', canal = canal, num = d1, aperto = false }
  elseif tipo_byte == 0xB0 then
    return { tipo = 'cc', canal = canal, num = d1, aperto = d2 >= 64 }
  elseif tipo_byte == 0xC0 then
    return { tipo = 'pc', canal = canal, num = d1, aperto = true }
  end
  return nil
end

local NOMES_NOTA = { 'C', 'C#', 'D', 'D#', 'E', 'F', 'F#', 'G', 'G#', 'A', 'A#', 'B' }

-- "CC 20 · canal 1" / "nota C3 (60) · canal 10" / "PC 5 · canal 1"
function MIDI.descrever(m, com_disp)
  if not m then return nil end
  local txt
  if m.tipo == 'nota' then
    txt = ('nota %s%d (%d)'):format(NOMES_NOTA[m.num % 12 + 1], m.num // 12 - 1, m.num)
  elseif m.tipo == 'cc' then
    txt = 'CC ' .. m.num
  else
    txt = 'PC ' .. m.num
  end
  txt = txt .. ' · canal ' .. m.canal
  if com_disp and m.disp then txt = txt .. ' · ' .. m.disp end
  return txt
end

-- Curto, para ir embaixo do botão: "CC 20" / "C3" / "PC 5"
function MIDI.curto(id)
  local m = MIDI.mapa[id]
  if not m then return nil end
  if m.tipo == 'nota' then return ('%s%d'):format(NOMES_NOTA[m.num % 12 + 1], m.num // 12 - 1) end
  return (m.tipo == 'cc' and 'CC ' or 'PC ') .. m.num
end

function MIDI.aprender(id) MIDI.aprendendo = id end
function MIDI.cancelar() MIDI.aprendendo = nil end

function MIDI.esquecer(id)
  MIDI.mapa[id] = nil
  MIDI.salvar()
end

local function mesmo(a, b)
  return a.tipo == b.tipo and a.canal == b.canal and a.num == b.num and a.disp == b.disp
end

local function receber(m, executar)
  if MIDI.aprendendo then
    if ignorado(m.disp) then return end
    local novo = { tipo = m.tipo, canal = m.canal, num = m.num, disp = m.disp }
    -- uma mensagem = um comando: tira de quem já usava
    for id, a in pairs(MIDI.mapa) do if mesmo(a, novo) then MIDI.mapa[id] = nil end end
    MIDI.mapa[MIDI.aprendendo] = novo
    MIDI.aprendendo = nil
    MIDI.salvar()
    return
  end
  for _, c in ipairs(MIDI.COMANDOS) do
    local a = MIDI.mapa[c.id]
    if a and mesmo(a, m) then executar(c.id) end
  end
end

-- Lê as mensagens novas desde o último quadro e dispara/aprende.
function MIDI.ler(executar)
  if not MIDI.disponivel then return end
  local novos = {}
  local i = 0
  while i < 128 do
    local seq, buf, _, dev = reaper.MIDI_GetRecentInputEvent(i)
    if not seq or seq == 0 or (seq_visto and seq <= seq_visto) then break end
    novos[#novos + 1] = { seq = seq, buf = buf, dev = dev }
    if not seq_visto then break end   -- primeira leitura: só marca onde estamos
    i = i + 1
  end
  if #novos == 0 then return end
  local primeira = seq_visto == nil
  seq_visto = novos[1].seq
  if primeira then return end          -- não dispara nada que chegou antes da janela abrir

  local agora = reaper.time_precise()
  -- controlador plugado/desplugado com a janela aberta muda os números dos dispositivos
  if agora - (MIDI.cache_t or 0) > 5 then nomes_disp, MIDI.cache_t = {}, agora end
  for k = #novos, 1, -1 do             -- do mais antigo para o mais novo
    local ev = novos[k]
    local m = decodificar(ev.buf)
    if m and m.aperto then
      m.disp = nome_disp(ev.dev)
      local chave = m.disp .. m.tipo .. m.canal .. ':' .. m.num
      if agora - (ultimo_disparo[chave] or 0) >= REPIQUE then
        ultimo_disparo[chave] = agora
        if not ignorado(m.disp) then MIDI.ultimo = MIDI.descrever(m, true) end
        receber(m, executar)
      end
    end
  end
end

return MIDI
