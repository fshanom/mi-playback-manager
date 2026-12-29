-- Leitura das regiões do projeto. Cada região é uma música.

local R = {}

R.lista = {}      -- regiões em ordem de timeline
R.markers = {}    -- { pos, nome }, em ordem
R.por_guid = {}
R.por_nome = {}
R.por_idx = {}
R.proj = nil
R.mudanca = -1    -- GetProjectStateChangeCount da última leitura

local function guid_da_regiao(proj, enum_idx)
  -- GetSetProjectInfo_String devolve (retval, valor); com o pcall na frente vem (ok, retval, valor)
  local ok, rv, g = pcall(reaper.GetSetProjectInfo_String, proj, 'MARKER_GUID:' .. enum_idx, '', false)
  if ok and rv and type(g) == 'string' and g ~= '' then return g end
  return nil
end

local function ler(proj)
  local lista, por_guid, por_nome, por_idx, markers = {}, {}, {}, {}, {}
  local i = 0
  while true do
    local rv, isrgn, pos, fim, nome, idx, cor = reaper.EnumProjectMarkers3(proj, i)
    if rv == 0 then break end
    if isrgn then
      local r = {
        enum = i, idx = idx, nome = nome, ini = pos, fim = fim, dur = fim - pos,
        cor = cor, guid = guid_da_regiao(proj, i),
      }
      lista[#lista + 1] = r
    else
      markers[#markers + 1] = { pos = pos, nome = nome ~= '' and nome or 'Marker ' .. idx }
    end
    i = i + 1
  end
  table.sort(lista, function(a, b)
    if a.ini == b.ini then return a.idx < b.idx end
    return a.ini < b.ini
  end)
  for ordem, r in ipairs(lista) do
    r.ordem = ordem
    if r.guid then por_guid[r.guid] = r end
    por_nome[r.nome] = por_nome[r.nome] or r
    por_idx[r.idx] = r
  end
  table.sort(markers, function(a, b) return a.pos < b.pos end)
  R.markers = markers
  R.lista, R.por_guid, R.por_nome, R.por_idx = lista, por_guid, por_nome, por_idx
end

-- Relê se o projeto mudou (troca de aba ou qualquer edição). Devolve true se releu.
function R.atualizar(proj)
  local n = reaper.GetProjectStateChangeCount(proj)
  if proj ~= R.proj or n ~= R.mudanca then
    R.proj, R.mudanca = proj, n
    ler(proj)
    return true
  end
  return false
end

-- Acha a região de um item do setlist: primeiro pelo GUID, depois pelo nome, depois pelo número.
function R.resolver(item)
  if item.guid and R.por_guid[item.guid] then return R.por_guid[item.guid] end
  if item.nome and R.por_nome[item.nome] then return R.por_nome[item.nome] end
  if item.idx and R.por_idx[item.idx] and not item.guid then return R.por_idx[item.idx] end
  return nil
end

function R.na_posicao(pos)
  for _, r in ipairs(R.lista) do
    if pos >= r.ini and pos < r.fim then return r end
  end
  return nil
end

-- Cor nativa da região -> 0xRRGGBBAA (ou nil se a região não tem cor).
function R.cor_rgba(r)
  if not r or not r.cor or r.cor == 0 then return nil end
  local cr, cg, cb = reaper.ColorFromNative(r.cor & 0xFFFFFF)
  return (cr << 24) | (cg << 16) | (cb << 8) | 0xFF
end

return R
