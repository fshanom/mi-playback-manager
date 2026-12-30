-- Lê os nomes dos patches da Valeton GP-200 pelo cabo USB (SysEx). Só leitura: nenhuma
-- mensagem daqui grava ou troca patch.
--
-- O protocolo não é oficial: github.com/phash/gp200editor, docs/sysex-protocol.md (conferido lá
-- no firmware 1.8.0). A resposta a um pedido são 7 blocos de até 384 bytes; o REAPER 7.66 entrega
-- todos em MIDI_GetRecentInputEvent, sem precisar de faixa armada.

local G = {}

local CABECA = '\xF0\x21\x25\x7EGP-2'
local EDITOR = CABECA .. '\x11\x12\0\0\0\xF7'   -- o programa da Valeton também manda ao conectar
local TOTAL = 1176          -- bytes de um patch, já decodificado
local ESPERA = 0.8          -- s sem o patch completo = não respondeu
local PAUSA = 0.02          -- s entre um patch e o próximo pedido
local REABRIR = 0.5         -- s depois de reabrir o MIDI, antes do primeiro pedido
local TENTATIVAS = 3       -- pedidos do mesmo patch antes de desistir
G.ULTIMO = 255              -- os testes baixam este número

G.estado = nil   -- nil | 'lendo' | 'pronto' | 'erro'
G.erro = nil
G.lidos = {}     -- { { n = 0..255, nome, mod, vol, k1, k2 } }
G.atual = 0

function G.pedido(n)
  local a, b = string.char(n >> 4), string.char(n & 15)
  return CABECA .. '\x11\x10' .. ('\0'):rep(8) .. '\4\0\0\0\1\0\0' .. a .. b .. '\0\0\0\1\0\0\0\4\0\0'
    .. a .. b .. '\0\0' .. a .. b .. '\0\0\xF7'
end

-- Um bloco da resposta: posição (em meios bytes) e os bytes. nil se for outra mensagem.
function G.bloco(msg)
  if #msg < 16 or msg:sub(1, 8) ~= CABECA or msg:byte(9) ~= 0x12 or msg:byte(-1) ~= 0xF7 then return nil end
  if msg:byte(10) | msg:byte(11) << 7 ~= TOTAL then return nil end
  local bytes = {}
  for i = 14, #msg - 2, 2 do bytes[#bytes + 1] = string.char((msg:byte(i) & 15) << 4 | msg:byte(i + 1) & 15) end
  return msg:byte(12) | msg:byte(13) << 7, table.concat(bytes)
end

-- Do primeiro bloco: o número do patch (repetido em dois lugares) e o nome.
function G.nome(dados)
  if #dados < 44 then return nil end
  local n, n2 = ('<I2'):unpack(dados, 7), ('<I2'):unpack(dados, 13)
  if n ~= n2 then return nil end
  local nome = dados:sub(29, 44):match('^[^\0]*'):gsub('[^\x20-\x7E]', ''):match('^%s*(.-)%s*$')
  return n, nome
end

-- Quais módulos o patch traz ligados: '0' ou '1' para cada um, na ordem de comandos_gp200.modulos.
-- O patch tem 11 blocos de 72 bytes a partir do 121º: 14 00 44 00, número do bloco, ligado (1) ou não (0).
local KNOB3 = '\x10\0\4\0\2\x0B\0'      -- o knob 3 é o volume do patch
local BLOCO = { 0, 2, 3, 4, 5, 6, 7, 8, 9, 1 }   -- PRE DST AMP NR CAB EQ MOD DLY RVB WAH
function G.modulos(partes)   -- devolve também o volume e os knobs 1 e 2: { bloco, param, fx, valor }
  local ordem = {}
  for pos in pairs(partes) do ordem[#ordem + 1] = pos end
  table.sort(ordem)
  for i, pos in ipairs(ordem) do ordem[i] = partes[pos] end
  local dados = table.concat(ordem)
  if #dados ~= TOTAL then return nil end
  local lista = {}
  for i, n in ipairs(BLOCO) do
    local a = 121 + n * 72
    local ligado = dados:byte(a + 5)
    if dados:sub(a, a + 4) ~= '\x14\0\x44\0' .. string.char(n) or ligado > 1 then return nil end
    lista[i] = ligado
  end
  -- volume salvo no patch, ou -1 se o knob 3 dele controla outra coisa
  local vol = dados:byte(17)
  local knobs = {}
  for i = 1, 2 do
    local a = 1057 + (i - 1) * 8
    local bloco, param = dados:byte(a + 5, a + 6)
    -- 0B é o volume do patch, que já tem o controle dele
    if dados:sub(a, a + 4) == '\x10\0\4\0' .. string.char(i - 1) and bloco <= 10 and param < 15 then
      local b = 121 + bloco * 72
      knobs[i] = { bloco = bloco, param = param, fx = ('<I4'):unpack(dados, b + 8),
        valor = math.floor(('<f'):unpack(dados, b + 12 + param * 4) * 1000 + 0.5) / 1000 }
    end
  end
  return table.concat(lista), dados:sub(1073, 1079) == KNOB3 and vol <= 100 and vol or -1, knobs[1], knobs[2]
end

local function achar(quantos, nome_de)
  for i = 0, quantos - 1 do
    local ok, nome = nome_de(i, '')
    if ok and nome:upper():find('GP%-?200') then return i, nome end
  end
end

-- Fecha e reabre os aparelhos MIDI. O REAPER não abre de verdade o que foi ligado depois dele: o
-- aparelho aparece na lista, ligado, mas não responde (visto com a GP-200 em 29/12/2026).
-- Só parado: tocando, cortaria as trocas e o clock no meio da música.
function G.reabrir_midi()
  for i = 0, math.huge do       -- também as outras abas de projeto
    local proj = reaper.EnumProjects(i)
    if not proj then break end
    if reaper.GetPlayStateEx(proj) ~= 0 then return false end
  end
  if not reaper.APIExists('midi_reinit') then return false end
  reaper.midi_reinit()
  return true
end

-- ligada(num, 'midiins'|'midiouts') -> false se está desligada nas Preferences, nil se não se sabe
function G.iniciar(ligada)
  G.estado, G.erro, G.lidos, G.atual = 'erro', nil, {}, 0
  if not (reaper.APIExists('SendMIDIMessageToHardware') and reaper.APIExists('MIDI_GetRecentInputEvent')) then
    G.erro = 'Este REAPER é antigo demais para escanear. Atualize para a versão 7.'
    return
  end
  if reaper.GetPlayState() ~= 0 then G.erro = 'O REAPER está tocando ou em pausa. Para escanear, ele precisa estar parado.'; return end
  local reabriu = G.reabrir_midi()
  local ent = achar(reaper.GetNumMIDIInputs(), reaper.GetMIDIInputName)
  local sai = achar(reaper.GetNumMIDIOutputs(), reaper.GetMIDIOutputName)
  if not ent or not sai then
    G.erro = 'Não achei a GP-200. Ligue o pedalboard neste computador com o cabo USB: o dongle sem fio não serve para escanear.'
    return
  end
  local fe, fs = ligada(ent, 'midiins') == false, ligada(sai, 'midiouts') == false
  if fe or fs then
    G.erro = ('A GP-200 está desligada no REAPER. Em Preferences > MIDI Devices, ligue %s dela e escaneie de novo.')
      :format(fe and fs and 'a entrada e a saída' or fe and 'a entrada (Enable input)' or 'a saída (Enable output)')
    return
  end
  G.entrada, G.saida = ent, sai
  G.visto = reaper.MIDI_GetRecentInputEvent(0)
  G.estado, G.partes, G.falhas = 'lendo', nil, 0
  G.pedir_em = reabriu and reaper.time_precise() + REABRIR or 0
end

function G.cancelar() G.estado, G.lidos = nil, {} end

local function falhou(texto) G.estado, G.erro = 'erro', texto end

local function pedir(agora)
  G.partes, G.recebido, G.prazo = {}, 0, agora + ESPERA
  reaper.SendMIDIMessageToHardware(G.saida, G.pedido(G.atual))
end

-- As mensagens novas da GP-200, da mais antiga para a mais nova.
local function novas()
  local lista, i = {}, 0
  local topo
  while true do
    local seq, msg, _, disp = reaper.MIDI_GetRecentInputEvent(i)
    if seq == 0 or seq == G.visto then break end
    topo = topo or seq
    if disp & 0xFFFF == G.entrada then table.insert(lista, 1, msg) end
    i = i + 1
  end
  G.visto = topo or G.visto
  return lista
end

-- Chamar a cada quadro enquanto G.estado == 'lendo'.
function G.quadro()
  if G.estado ~= 'lendo' then return end
  local agora = reaper.time_precise()
  if reaper.GetPlayState() ~= 0 then return falhou('A música começou a tocar, e o escaneamento parou.') end
  for _, msg in ipairs(novas()) do
    local pos, dados = G.bloco(msg)
    if pos and G.partes and not G.partes[pos] then
      G.partes[pos] = dados
      G.recebido = G.recebido + #dados
    end
  end
  if not G.partes then
    if agora >= G.pedir_em then pedir(agora) end
    return
  end
  if G.recebido >= TOTAL and G.partes[0] then
    local n, nome = G.nome(G.partes[0])
    if n ~= G.atual then
      return falhou(('A GP-200 respondeu de um jeito que eu não conheço no patch %d. Nada foi importado.'):format(G.atual + 1))
    end
    local mod, vol, k1, k2 = G.modulos(G.partes)
    if nome ~= '' then G.lidos[#G.lidos + 1] = { n = n, nome = nome, mod = mod, vol = vol, k1 = k1, k2 = k2 } end
    G.partes, G.falhas = nil, 0
    if G.atual == G.ULTIMO then G.estado = 'pronto'; return end
    G.atual, G.pedir_em = G.atual + 1, agora + PAUSA
  elseif agora > G.prazo then
    G.falhas = G.falhas + 1
    if G.falhas < TENTATIVAS then
      if G.atual == 0 then reaper.SendMIDIMessageToHardware(G.saida, EDITOR) end
      G.partes, G.pedir_em = nil, agora + 0.3
      return
    end
    falhou(G.atual == 0 and 'A GP-200 não respondeu. Feche o programa da Valeton, veja se há algum aviso na tela do pedalboard e tente de novo.'
      or ('A GP-200 parou de responder no patch %d de 256. Nada foi importado.'):format(G.atual + 1))
  end
end

-- Medir a escala de um knob: põe o patch, tira o volume, manda 0 e 50 no knob e lê o valor que a pedaleira
-- informa pelo USB. Os comandos vão pela saída normal (o dongle): pelo USB ela só repete o que recebeu.
-- Nada é gravado nela, e no fim o patch é recarregado. 50 em vez de 100: um ganho no máximo pode apitar.
local BLOCOS = CABECA .. '\x12\x10\0\0\0'
local function valor_informado(msg)
  if msg:sub(1, #BLOCOS) ~= BLOCOS or #msg < 46 then return nil end
  local d = msg:sub(#BLOCOS + 1, -2):gsub('(.)(.)', function(a, b) return string.char((a:byte() & 15) << 4 | b:byte() & 15) end)
  if d:sub(1, 4) ~= '\5\0\x0C\0' then return nil end
  return d:byte(5), d:byte(6), math.floor(('<f'):unpack(d, 13) * 1000 + 0.5) / 1000
end

G.medicao = nil          -- { estado = 'medindo' | 'pronto' | 'erro', erro, faixa }

-- trocar(): manda o patch. mandar(cc, valor). knob: o do escaneamento.
function G.medir(ligada, trocar, mandar, cc, knob)
  local ent = achar(reaper.GetNumMIDIInputs(), reaper.GetMIDIInputName)
  local erro
  if reaper.GetPlayState() ~= 0 then erro = 'Pare a música para medir.'
  elseif not ent then erro = 'Ligue também o cabo USB: é por ele que o pedalboard informa o valor.'
  elseif ligada(ent, 'midiins') == false then erro = 'Ligue a entrada da GP-200 em Preferences > MIDI Devices.' end
  if erro then G.medicao = { estado = 'erro', erro = erro } return end
  G.entrada, G.visto = ent, reaper.MIDI_GetRecentInputEvent(0)
  G.medicao = { estado = 'medindo', trocar = trocar, mandar = mandar, cc = cc, knob = knob, passo = 0, em = 0, lidos = {} }
end

function G.quadro_medicao()
  local m = G.medicao
  if not m or m.estado ~= 'medindo' then return end
  local agora = reaper.time_precise()
  for _, msg in ipairs(novas()) do
    local bloco, param, v = valor_informado(msg)
    if bloco == m.knob.bloco and param == m.knob.param and m.espera then m.lidos[m.espera] = v end
  end
  local function acabar(estado, erro)
    m.trocar()
    m.estado, m.erro = estado, erro
  end
  if reaper.GetPlayState() ~= 0 then return acabar('erro', 'A música começou a tocar, e a medição parou.') end
  if m.espera then
    if m.lidos[m.espera] then m.espera, m.em = nil, agora + 0.05
    elseif agora > m.em then return acabar('erro', 'O pedalboard não informou o valor. O dongle e o cabo USB precisam estar ligados.') end
    return
  end
  if agora < m.em then return end
  m.passo = m.passo + 1
  if m.passo == 1 then m.trocar(); m.em = agora + 0.3
  elseif m.passo == 2 then m.mandar(20, 0); m.em = agora + 0.1
  elseif m.passo == 3 or m.passo == 4 then
    m.espera, m.em = m.passo == 3 and 0 or 50, agora + 1
    m.mandar(m.cc, m.espera)
  else
    m.faixa = { m.lidos[0], m.lidos[0] + (m.lidos[50] - m.lidos[0]) * 2 }
    acabar('pronto')
  end
end

return G
