-- O mapa de cada música para o MI Stage Designer: partes (markers), compassos e andamento.
-- Só lê o projeto. Tudo em semínimas (qn) e segundos do projeto, como no resto do MI Show.

local Mapa = {}

local FOLGA = 0.02       -- s: marker colado na borda da região conta como da música que começa ali
local MAX_PONTOS = 400   -- por música

local function arred(v) return math.floor(v * 1000 + 0.5) / 1000 end
local function qn(proj, seg) return reaper.TimeMap2_timeToQN(proj, seg) end

-- BPM em semínimas, um instante depois de seg (o marcador de tempo pode cair uma fração depois)
local function bpm_em(proj, seg)
  local a = seg + 0.001
  return arred((qn(proj, a + 0.01) - qn(proj, a)) / 0.01 * 60)
end

-- Todos os markers do projeto que podem ser partes.
function Mapa.markers(proj)
  local lista, i = {}, 0
  while true do
    local rv, isrgn, pos, _, nome, idx = reaper.EnumProjectMarkers3(proj, i)
    if rv == 0 then break end
    -- "!1234" roda ações e "=START"/"=END" marcam o render: não são partes
    if not isrgn and not nome:match('^[!=]') then
      local ok, achou, g = pcall(reaper.GetSetProjectInfo_String, proj, 'MARKER_GUID:' .. i, '', false)
      lista[#lista + 1] = { pos = pos, nome = nome, num = idx, guid = ok and achou and g ~= '' and g or nil }
    end
    i = i + 1
  end
  table.sort(lista, function(a, b) return a.pos < b.pos end)
  return lista
end

-- Onde cada parte começa, dentro da região.
function Mapa.partes(proj, r, markers)
  local out = {}
  for _, m in ipairs(markers) do
    if m.pos >= r.ini - FOLGA and m.pos < r.fim - FOLGA then
      local seg = math.max(m.pos, r.ini)
      out[#out + 1] = { guid = m.guid, nome = m.nome, qn = arred(qn(proj, seg)), seg = arred(seg) }
    end
  end
  return out
end

-- Pontos { qn, seg, bpm }: entre um e outro o andamento é constante. Mudança gradual vira um
-- ponto por semínima, então quem recebe só precisa de linhas retas.
function Mapa.tempo(proj, r)
  local out = {}
  local function ponto(seg)
    local ult = out[#out]
    local p = { arred(qn(proj, seg)), arred(seg), bpm_em(proj, seg) }
    if ult and p[1] - ult[1] < 0.01 then
      if #out > 1 then out[#out] = p else ult[3] = p[3] end   -- o primeiro fica no começo da região
      return
    end
    if ult and ult[3] == p[3] then return end
    if #out < MAX_PONTOS then out[#out + 1] = p end
  end
  ponto(r.ini)
  local n = reaper.CountTempoTimeSigMarkers(proj)
  for i = 0, n - 1 do
    local ok, seg, _, _, _, _, _, gradual = reaper.GetTempoTimeSigMarker(proj, i)
    if ok and seg < r.fim - FOLGA then
      local ok2, prox = false, nil
      if i + 1 < n then ok2, prox = reaper.GetTempoTimeSigMarker(proj, i + 1) end
      if seg > r.ini then ponto(seg) end
      if gradual and ok2 and prox > r.ini then
        local q, ate = qn(proj, math.max(seg, r.ini)) + 1, qn(proj, math.min(prox, r.fim))
        while q < ate - 0.01 do
          ponto(reaper.TimeMap2_QNToTime(proj, q))
          q = q + 1
        end
      end
    end
  end
  return out
end

-- Compassos { qn, num, den }: um item por troca de fórmula (ou compasso cortado), no começo do
-- compasso. O primeiro é o compasso em que a região começa.
function Mapa.compassos(proj, r)
  local out = {}
  local fim = qn(proj, r.fim)
  local _, medida = reaper.TimeMap2_timeToBeats(proj, r.ini + 0.001)
  local esperado
  for k = medida, medida + 2000 do
    local _, de, ate, num, den = reaper.TimeMap_GetMeasureInfo(proj, k)
    if not de or de >= fim - 0.01 then break end
    local ult = out[#out]
    if not ult or ult[2] ~= num or ult[3] ~= den or math.abs(de - esperado) > 0.01 then
      out[#out + 1] = { arred(de), num, den }
    end
    esperado = de + num * 4 / den
    if ate <= de then break end
  end
  return out
end

return Mapa
