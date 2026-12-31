-- Setlists guardados dentro do projeto (.RPP), via ProjExtState.
-- Salvar o projeto (⌘S no Mac, Ctrl+S no Windows) guarda os setlists junto.

local json = require 'json'
local U = require 'util'

local D = {}

D.DROP_MAX = 24

local SECAO, CHAVE = 'MI_PLAYBACK', 'dados'
local VERSAO = 1

D.proj = nil
D.dados = nil
D.sujo = false
D.revisao = 0            -- sobe a cada edição (o MI Show sabe que o setlist mudou)
D.ultimo_salvo = 0
D.erro = nil

local function setlist_vazio(nome)
  return {
    id = U.uid(),
    nome = nome or 'Setlist',
    onde = '',           -- local do show
    data = '',           -- data do show, em texto livre
    alvo_min = 0,        -- duração desejada do set (0 = sem alvo)
    pausa_padrao = 15,   -- segundos estimados entre músicas que param
    itens = {},
  }
end

local function normalizar(d)
  if type(d) ~= 'table' then d = {} end
  d.versao = VERSAO
  if type(d.setlists) ~= 'table' then d.setlists = {} end
  for _, sl in ipairs(d.setlists) do
    sl.id = sl.id or U.uid()
    sl.nome = sl.nome or 'Setlist'
    sl.onde = type(sl.onde) == 'string' and sl.onde or ''
    sl.data = type(sl.data) == 'string' and sl.data or ''
    sl.alvo_min = tonumber(sl.alvo_min) or 0
    sl.pausa_padrao = tonumber(sl.pausa_padrao) or 15
    if type(sl.itens) ~= 'table' then sl.itens = {} end
    for _, it in ipairs(sl.itens) do
      it.uid = it.uid or U.uid()
      if it.transicao ~= 'segue' then it.transicao = 'para' end
      it.loop = it.loop == true
      it.pular = it.pular == true
      it.pausa = tonumber(it.pausa)
      it.nota = it.nota or ''
      it.afinacao = type(it.afinacao) == 'string' and it.afinacao or ''
      it.drop = U.clamp(math.floor(tonumber(it.drop) or 0), 0, D.DROP_MAX)   -- semitons que o pedal desce
      it.nota_pausa = it.nota_pausa or ''   -- da pausa que vem depois da música
    end
  end
  if #d.setlists == 0 then
    d.setlists[1] = setlist_vazio('Show')
  end
  local achou = false
  for _, sl in ipairs(d.setlists) do if sl.id == d.ativo then achou = true end end
  if not achou then d.ativo = d.setlists[1].id end
  return d
end

function D.carregar(proj)
  D.proj = proj
  D.erro = nil
  local ok, txt = reaper.GetProjExtState(proj, SECAO, CHAVE)
  local d
  if ok == 1 and txt ~= '' then
    local okj, res = pcall(json.decode, txt)
    if okj then
      d = res
    else
      D.erro = 'Não deu para ler os setlists guardados no projeto: ' .. tostring(res)
    end
  end
  D.dados = normalizar(d)
  D.sujo = false
  D.revisao = D.revisao + 1
end

function D.marcar()
  D.sujo = true
  D.revisao = D.revisao + 1
end

function D.salvar()
  if not D.proj or not D.dados then return end
  reaper.SetProjExtState(D.proj, SECAO, CHAVE, json.encode(D.dados))
  D.sujo = false
  D.ultimo_salvo = reaper.time_precise()
end

-- Grava no máximo a cada meio segundo, para não sujar o undo a cada tecla.
function D.salvar_se_preciso()
  if D.sujo and reaper.time_precise() - D.ultimo_salvo > 0.5 then D.salvar() end
end

function D.ativo()
  for _, sl in ipairs(D.dados.setlists) do
    if sl.id == D.dados.ativo then return sl end
  end
  return D.dados.setlists[1]
end

function D.ativar(id)
  D.dados.ativo = id
  D.marcar()
end

function D.novo(nome)
  local sl = setlist_vazio(nome)
  table.insert(D.dados.setlists, sl)
  D.dados.ativo = sl.id
  D.marcar()
  return sl
end

function D.duplicar(sl)
  local c = U.copiar(sl)
  c.id = U.uid()
  c.nome = sl.nome .. ' (cópia)'
  for _, it in ipairs(c.itens) do it.uid = U.uid() end
  table.insert(D.dados.setlists, c)
  D.dados.ativo = c.id
  D.marcar()
  return c
end

function D.excluir(sl)
  for i, s in ipairs(D.dados.setlists) do
    if s == sl then table.remove(D.dados.setlists, i) break end
  end
  if #D.dados.setlists == 0 then D.dados.setlists[1] = setlist_vazio('Show') end
  D.dados.ativo = D.dados.setlists[1].id
  D.marcar()
end

-- Afinação e drop já escritos para a mesma região, em qualquer setlist (o ativo primeiro).
local function som_conhecido(r)
  local afinacao, drop = '', 0
  for _, sl in ipairs(D.dados and D.dados.setlists or {}) do
    for _, it in ipairs(sl.itens) do
      local mesma = it.guid and r.guid and it.guid == r.guid or not (it.guid and r.guid) and it.nome == r.nome
      if mesma and ((it.afinacao or '') ~= '' or (it.drop or 0) > 0) then
        if sl.id == D.dados.ativo then return it.afinacao, it.drop end
        if afinacao == '' and drop == 0 then afinacao, drop = it.afinacao, it.drop end
      end
    end
  end
  return afinacao, drop
end

-- "Garagem Bar  ·  17/01/2027" ('' se não tem nada).
function D.onde_e_quando(sl)
  local onde, data = U.uma_linha(sl.onde or ''), U.uma_linha(sl.data or '')
  return onde .. (onde ~= '' and data ~= '' and '  ·  ' or '') .. data
end

-- "Afinação Ré  ·  Drop 2" ('' se não tem nada). Por extenso: "Drop 2 semitons".
function D.som(it, extenso)
  local t = {}
  local afinacao = U.uma_linha(it.afinacao or '')
  if afinacao ~= '' then t[1] = 'Afinação ' .. afinacao end
  local n = it.drop or 0
  if n > 0 then t[#t + 1] = 'Drop ' .. n .. (extenso and (n == 1 and ' semitom' or ' semitons') or '') end
  return table.concat(t, '  ·  ')
end

function D.item_da_regiao(r)
  local afinacao, drop = som_conhecido(r)
  return {
    afinacao = afinacao,
    drop = drop,
    uid = U.uid(),
    guid = r.guid,
    nome = r.nome,
    idx = r.idx,
    transicao = 'para',
    loop = false,
    pular = false,
    pausa = nil,
    nota = '',
    nota_pausa = '',
  }
end

-- Mantém nome/número guardados iguais aos da região (se ela foi renomeada no REAPER).
function D.sincronizar_nomes(sl, resolver)
  local mudou = false
  for _, it in ipairs(sl.itens) do
    local r = resolver(it)
    if r then
      if it.nome ~= r.nome then it.nome = r.nome; mudou = true end
      if it.idx ~= r.idx then it.idx = r.idx; mudou = true end
      if not it.guid and r.guid then it.guid = r.guid; mudou = true end
    end
  end
  if mudou then D.marcar() end
end

return D
