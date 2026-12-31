-- Folhas do setlist em PDF (A4): a de produção, com tudo, e a de palco, compacta e de letra grande.

local U = require 'util'
local M = require 'motor'
local D = require 'dados'
local PDF = require 'pdf'
local Marca = require 'marca'

local F = {}

local MARGEM = 48
local COL = MARGEM + 38                       -- onde começa o nome da música
local DIREITA = PDF.LARGURA - MARGEM
local FIM_PAGINA = PDF.ALTURA - 58            -- abaixo disto fica o rodapé

-- Paleta tradicional da banda. O papel fica branco: fundo creme na folha toda gastaria tinta demais.
local PRETO, CREME, CINZA, CLARO = 0x111314, 0xE8E3D1, 0x6F6C64, 0xA9A69D

-- Rodapé da identidade: selo no canto inferior esquerdo, contador no direito.
local function rodape(pdf, margem, altura, base, titulo)
  for p = 1, #pdf.paginas do
    pdf:ir_para(p)
    local w = pdf:desenho(Marca.selo, margem, base - altura, altura, PRETO)
    local meio = base - altura / 2 + 3
    if titulo and p > 1 then
      pdf:texto(margem + w + 10, meio, PDF.quebrar(titulo, 8.5, 340)[1], { corpo = 8.5, cor = CINZA, pronto = true })
    end
    if #pdf.paginas > 1 then
      pdf:texto(PDF.LARGURA - margem, meio, ('%d/%d'):format(p, #pdf.paginas), { corpo = 9.5, negrito = 'demi', direita = true })
    end
  end
end

local function detalhes(i, e, cr)
  local d = {}
  if not e.r then return 'região não encontrada no projeto' end
  -- 10 ms adentro: a mudança de andamento na divisa da região pode cair uma fração depois dela
  local num, den, bpm = reaper.TimeMap_GetTimeSigAtTime(0, e.r.ini + 0.01)
  d[#d + 1] = ('%d BPM'):format(math.floor(bpm + 0.5))
  d[#d + 1] = ('%d/%d'):format(num, den)
  if e.it.pular then
    d[#d + 1] = 'pulada, fora da conta do set'
    return table.concat(d, '  ·  ')
  end
  d[#d + 1] = 'entra em ' .. U.tempo(cr.inicio[i])
  if e.it.loop then d[#d + 1] = 'começa em loop' end
  if not M.passo(i, 1) then
    d[#d + 1] = 'última'
  elseif e.it.transicao == 'segue' then
    d[#d + 1] = 'emenda na próxima'
  else
    d[#d + 1] = 'para no fim'
  end
  return table.concat(d, '  ·  ')
end

-- Faixa creme entre as músicas, com o tempo da pausa e as anotações dela. Devolve o novo y.
local function pausa(pdf, y, it, nova_pagina)
  local FUNDO = CREME
  local nota = it.nota_pausa:gsub('%s+$', '')
  local linhas = nota ~= '' and PDF.quebrar(nota, 11.5, DIREITA - COL - 10) or {}
  local altura = 6 + 20 + #linhas * 15 + 6
  y = y + 6
  if y + math.min(altura, 60) > FIM_PAGINA or (altura <= FIM_PAGINA - MARGEM and y + altura > FIM_PAGINA) then
    y = nova_pagina()
  end
  pdf:retangulo(MARGEM, y, DIREITA - MARGEM, 20, FUNDO)
  pdf:texto(COL, y + 14, 'PAUSA', { corpo = 9.5, negrito = 'demi' })
  pdf:texto(DIREITA - 6, y + 14, U.tempo(M.pausa_de(it)), { corpo = 11, negrito = true, direita = true })
  y = y + 20
  for _, l in ipairs(linhas) do
    if y + 15 > FIM_PAGINA then y = nova_pagina() end
    pdf:retangulo(MARGEM, y - 0.4, DIREITA - MARGEM, 15.4, FUNDO)
    pdf:texto(COL, y + 11, l, { corpo = 11.5, pronto = true })
    y = y + 15
  end
  if #linhas > 0 then
    pdf:retangulo(MARGEM, y - 0.4, DIREITA - MARGEM, 5.4, FUNDO)
    y = y + 5
  end
  return y
end

-- Produção: ordem, duração, BPM, hora de entrada, saída, afinação, drop, pausas e anotações.
local function montar_producao(sl)
  local cr = M.cronograma()
  local pdf = PDF.novo(sl.nome)
  local y

  local function nova_pagina()
    pdf:pagina()
    y = MARGEM
    return y
  end
  nova_pagina()

  -- cabeçalho
  y = MARGEM - 8
  pdf:desenho(Marca.setlist, MARGEM, y, 34, PRETO)
  pdf:texto(DIREITA, y + 34, 'exportado em ' .. os.date('%d/%m/%Y'), { corpo = 8.5, cor = CINZA, direita = true })
  y = y + 40
  for _, l in ipairs(PDF.quebrar(sl.nome, 21, DIREITA - MARGEM, true)) do
    y = y + 25
    pdf:texto(MARGEM, y, l, { corpo = 21, negrito = true, pronto = true })
  end
  local info = D.onde_e_quando(sl)
  if info ~= '' then
    y = y + 3
    for _, l in ipairs(PDF.quebrar(info, 13, DIREITA - MARGEM, 'demi')) do
      y = y + 16
      pdf:texto(MARGEM, y, l, { corpo = 13, negrito = 'demi', pronto = true })
    end
  end
  local n = 0
  for i = 1, #M.lista do if M.tocavel(i) then n = n + 1 end end
  local resumo = ('%d %s  ·  %s de set  (%s de música + %s de pausas)'):format(
    n, n == 1 and 'música' or 'músicas', U.tempo(cr.total), U.tempo(cr.musica), U.tempo(cr.pausas))
  local alvo = (sl.alvo_min or 0) * 60
  if alvo > 0 then
    local dif = cr.total - alvo
    resumo = resumo .. ('  ·  alvo %s, %s %s'):format(U.tempo(alvo), dif >= 0 and 'passa' or 'sobra', U.tempo(math.abs(dif)))
  end
  y = y + 18
  pdf:texto(MARGEM, y, resumo, { corpo = 10.5 })
  y = y + 12
  pdf:retangulo(MARGEM, y, DIREITA - MARGEM, 1.5)
  y = y + 2

  -- músicas
  local ordem = 0
  for i, e in ipairs(M.lista) do
    local tocavel = M.tocavel(i)
    local cor = tocavel and PRETO or CINZA
    if tocavel then ordem = ordem + 1 end
    local dur = e.r and U.tempo(e.r.dur) or '--:--'
    local nomes = PDF.quebrar(e.it.nome or '?', 16, DIREITA - COL - 70, true)
    local nota = (e.it.nota or ''):gsub('%s+$', '')
    local notas = nota ~= '' and PDF.quebrar(nota, 11.5, DIREITA - COL - 10) or {}

    -- a música só se divide entre páginas se as anotações sozinhas não couberem numa folha
    local som = D.som(e.it, true)
    local sons = som ~= '' and PDF.quebrar(som, 11.5, DIREITA - COL, 'demi') or {}
    local topo = 6 + #nomes * 19 + 14 + #sons * 16
    local altura = topo + (#notas > 0 and 6 + #notas * 15 or 0) + 10
    local minimo = altura <= FIM_PAGINA - MARGEM and altura or topo + 40
    if y + minimo > FIM_PAGINA then nova_pagina() end

    y = y + 6
    for k, l in ipairs(nomes) do
      y = y + 19
      if k == 1 then
        pdf:texto(MARGEM, y, tocavel and tostring(ordem) or '–', { corpo = 16, negrito = true, cor = cor })
        pdf:texto(DIREITA, y, dur, { corpo = 16, negrito = true, cor = cor, direita = true })
      end
      pdf:texto(COL, y, l, { corpo = 16, negrito = true, cor = cor, pronto = true })
    end
    y = y + 14
    pdf:texto(COL, y, detalhes(i, e, cr), { corpo = 9.5, cor = CINZA })
    for _, l in ipairs(sons) do
      y = y + 16
      pdf:texto(COL, y, l, { corpo = 11.5, negrito = 'demi', cor = cor, pronto = true })
    end
    if #notas > 0 then
      y = y + 6
      for _, l in ipairs(notas) do
        if y + 15 > FIM_PAGINA then nova_pagina() end
        pdf:retangulo(COL, y + 1, 2, 15.4)   -- sobra um pouco: sem emenda visível entre as linhas
        pdf:texto(COL + 10, y + 12, l, { corpo = 11.5, pronto = true })
        y = y + 15
      end
    end
    y = y + 10
    if M.tem_pausa(i) then
      y = pausa(pdf, y, e.it, nova_pagina)
    elseif i < #M.lista then
      pdf:retangulo(MARGEM, y, DIREITA - MARGEM, 0.5, CLARO)
    end
  end
  if #M.lista == 0 then
    pdf:texto(MARGEM, y + 24, 'Nenhuma música no setlist.', { corpo = 11.5, cor = CINZA })
  end

  -- rodapé, depois de saber quantas páginas são
  rodape(pdf, MARGEM, 26, PDF.ALTURA - 22, sl.nome)
  return pdf:gerar()
end

-- palco ------------------------------------------------------------------------
-- Só o que se lê de longe: música, afinação, drop, comentários e pausas. A letra diminui até
-- caber numa folha; abaixo de ESCALA_MIN ficaria ruim de ler, então continua em outra.

local ESCALA_MIN = 0.6
local MP = 30                                  -- margem da folha de palco
local LARG_P = PDF.LARGURA - 2 * MP
local TOPO_P, FIM_P = 58, PDF.ALTURA - 42

-- Caixa com rótulo pequeno e valor grande, encostada à direita em x. Devolve a largura.
local function etiqueta(pdf, x, y, h, rot, valor, s, fundo, cor, desenhar)
  local cr, cv = 8.5 * s, 19 * s
  local lr = pdf:largura(rot, cr, 'demi')
  while cv > 7 and pdf:largura(valor, cv, true) > LARG_P * 0.4 do cv = cv - 0.5 end
  local lv = pdf:largura(valor, cv, true)
  local w = lr + lv + 19 * s
  if desenhar then
    pdf:retangulo(x - w, y, w, h, fundo)
    pdf:texto(x - w + 7 * s, y + h * 0.72, rot, { corpo = cr, negrito = 'demi', cor = cor })
    pdf:texto(x - 7 * s, y + h * 0.72, valor, { corpo = cv, negrito = true, cor = cor, direita = true })
  end
  return w
end

-- Os pedaços da folha na escala s: { h, desenhar(y), segue = fica com o pedaço seguinte }.
local function pedacos_palco(pdf, s)
  local p, n = {}, 0
  local x_nome = MP + 44 * s
  for i, e in ipairs(M.lista) do
    if M.tocavel(i) then
      n = n + 1
      local ordem, it = n, e.it
      local afinacao, drop = U.maiusculas(U.uma_linha(it.afinacao or '')), it.drop or 0
      local h_et = 26 * s
      local function etiquetas(y, desenhar)
        local x = MP + LARG_P
        if drop > 0 then
          x = x - etiqueta(pdf, x, y, h_et, 'DROP', tostring(drop), s, PRETO, CREME, desenhar) - 5 * s
        end
        if afinacao ~= '' then
          x = x - etiqueta(pdf, x, y, h_et, 'AFINAÇÃO', afinacao, s, CREME, PRETO, desenhar) - 5 * s
        end
        return x
      end
      local nomes = PDF.quebrar(U.maiusculas(it.nome or '?'), 28 * s, etiquetas(0, false) - x_nome - 4 * s, true)
      local notas = {}
      local nota = U.uma_linha(it.nota or '')
      if nota ~= '' then notas = PDF.quebrar(nota, 15 * s, MP + LARG_P - x_nome) end

      p[#p + 1] = { h = 8 * s + #nomes * 30 * s, segue = #notas > 0, desenhar = function(y)
        etiquetas(y + 7 * s, true)
        pdf:texto(MP, y + 30 * s, tostring(ordem), { corpo = 28 * s, negrito = true, cor = CINZA })
        for k, l in ipairs(nomes) do
          pdf:texto(x_nome, y + k * 30 * s, l, { corpo = 28 * s, negrito = true, pronto = true })
        end
      end }
      for _, l in ipairs(notas) do
        p[#p + 1] = { h = 18 * s, desenhar = function(y)
          pdf:texto(x_nome, y + 14 * s, l, { corpo = 15 * s, pronto = true })
        end }
      end
      p[#p + 1] = { h = 7 * s, desenhar = function() end }

      if M.tem_pausa(i) then
        local fala = U.uma_linha(it.nota_pausa)
        local x_fala = x_nome + 100 * s
        local falas = fala ~= '' and PDF.quebrar(fala, 15 * s, MP + LARG_P - x_fala - 6 * s) or { '' }
        for k, l in ipairs(falas) do
          local h = 18 * s + (k == 1 and 3 * s or 0) + (k == #falas and 3 * s or 0)
          p[#p + 1] = { h = h, segue = k == 1 and #falas > 1, desenhar = function(y)
            local base = y + (k == 1 and 3 * s or 0) + 13.5 * s
            pdf:retangulo(MP, y - (k > 1 and 0.4 or 0), LARG_P, h + (k > 1 and 0.4 or 0), CREME)
            if k == 1 then
              pdf:texto(x_nome, base, 'PAUSA', { corpo = 12 * s, negrito = 'demi' })
              pdf:texto(x_nome + 48 * s, base, U.tempo(M.pausa_de(it)), { corpo = 12 * s })
            end
            pdf:texto(x_fala, base, l, { corpo = 15 * s, pronto = true })
          end }
        end
      elseif M.passo(i, 1) then
        p[#p + 1] = { h = 0.75, desenhar = function(y) pdf:retangulo(MP, y, LARG_P, 0.75, CLARO) end }
      end
    end
  end
  return p
end

local function montar_palco(sl)
  local pdf = PDF.novo(sl.nome .. ' - palco')
  local s, p = 1.05, nil
  repeat
    s = math.max(ESCALA_MIN, s - 0.025)
    p = pedacos_palco(pdf, s)
    local total = 0
    for _, b in ipairs(p) do total = total + b.h end
  until total <= FIM_P - TOPO_P or s <= ESCALA_MIN

  local y
  local function nova_pagina()
    pdf:pagina()
    pdf:desenho(Marca.setlist, MP, 25, 20, PRETO)
    local info = D.onde_e_quando(sl)
    pdf:texto(MP + LARG_P, info ~= '' and 34 or 44, PDF.quebrar(U.maiusculas(sl.nome), 13, LARG_P - 150, 'demi')[1],
      { corpo = 13, negrito = 'demi', pronto = true, direita = true })
    if info ~= '' then
      pdf:texto(MP + LARG_P, 46, PDF.quebrar(info, 10, LARG_P - 150)[1], { corpo = 10, pronto = true, direita = true })
    end
    pdf:retangulo(MP, 52, LARG_P, 2)
    y = TOPO_P
  end
  nova_pagina()
  for k, b in ipairs(p) do
    if y + b.h + (b.segue and p[k + 1].h or 0) > FIM_P then nova_pagina() end
    b.desenhar(y)
    y = y + b.h
  end
  if #p == 0 then pdf:texto(MP, y + 24, 'Nenhuma música no setlist.', { corpo = 15, cor = CINZA }) end
  rodape(pdf, MP, 21, PDF.ALTURA - 16)
  return pdf:gerar()
end

-- Devolve os bytes do PDF do setlist que está no motor. versao: 'producao' (completa) ou 'palco'.
function F.montar(sl, versao)
  if versao == 'palco' then return montar_palco(sl) end
  return montar_producao(sl)
end

-- Ao lado do projeto; sem projeto salvo, na pasta de gravação padrão do REAPER.
local ROTULO = { producao = 'produção', palco = 'palco' }

local function caminho(sl, versao)
  local _, arquivo = reaper.EnumProjects(-1)
  local pasta = (arquivo or ''):match('^(.*)[/\\][^/\\]+$') or reaper.GetProjectPath()
  local nome = U.cortar(sl.nome, 80):gsub('[/\\:*?"<>|%c]', '-'):gsub('^[%s.]+', ''):gsub('[%s.]+$', '')
  if nome == '' then nome = 'sem nome' end
  local barra = pasta:find('\\', 1, true) and '\\' or '/'
  return ('%s%sSetlist - %s - %s - %s.pdf'):format(pasta, barra, nome, ROTULO[versao], os.date('%Y-%m-%d'))
end

local function abrir(arquivo)
  if reaper.CF_ShellExecute then return reaper.CF_ShellExecute(arquivo) end
  local programa = reaper.GetOS():find('Win') and 'explorer.exe' or '/usr/bin/open'
  reaper.ExecProcess(('%s "%s"'):format(programa, arquivo), -1)
end

-- Grava e abre o PDF. Devolve o caminho, ou nil e o motivo.
function F.exportar(sl, versao)
  local T = require 'tema'      -- sem a Avant Garde instalada, sai em Helvetica
  PDF.usar_fontes({ normal = T.arquivo_fonte('ITCAvantGardeStd-Md.ttf'), negrito = T.arquivo_fonte('ITCAvantGardeStd-Bold.ttf'),
    demi = T.arquivo_fonte('ITCAvantGardeStd-Demi.ttf') })
  local bytes = F.montar(sl, versao)
  local destino = caminho(sl, versao)
  local f, err = io.open(destino, 'wb')
  if not f then return nil, tostring(err) end
  local ok, err2 = f:write(bytes)
  local fechou, err3 = f:close()
  if not ok or not fechou then return nil, tostring(err2 or err3) end
  abrir(destino)
  return destino
end

return F
