-- Escritor de PDF mínimo, em Lua puro (vale igual no Mac e no Windows, sem programa de fora).
-- Texto (Helvetica, ou as fontes TrueType de PDF.usar_fontes), retângulos e desenhos em vetor. Cores 0xRRGGBB. Medidas em pontos, com o y contado de cima.

local PDF = {}
PDF.__index = PDF

PDF.LARGURA, PDF.ALTURA = 595.28, 841.89   -- A4
PDF.TINTA = 0x111314                       -- cor de quem não diz a sua (o preto da banda)

-- Largura dos caracteres 32 a 255 (Windows-1252), em milésimos do corpo.
local LARGURAS = {}
LARGURAS.normal = {
  278,278,355,556,556,889,667,191,333,333,389,584,278,333,278,278,556,556,556,556,556,556,556,556,556,556,278,278,584,584,584,556,
  1015,667,667,722,722,667,611,778,722,278,500,667,556,833,722,778,667,778,722,667,611,722,667,944,667,667,611,278,278,278,469,556,
  333,556,556,500,556,556,278,556,556,222,222,500,222,833,556,556,556,556,333,500,278,556,500,722,500,500,500,334,260,334,584,0,
  744,0,222,556,333,1000,556,556,333,1000,667,333,1000,0,611,0,0,222,222,333,333,350,556,1000,333,1000,500,333,944,0,500,667,
  278,333,556,556,556,556,260,556,333,737,370,556,584,333,737,333,400,549,333,333,333,576,537,278,333,333,365,556,834,834,834,611,
  667,667,667,667,667,667,1000,722,667,667,667,667,278,278,278,278,722,722,778,778,778,778,778,584,778,722,722,722,722,667,667,611,
  556,556,556,556,556,556,889,500,556,556,556,556,278,278,278,278,556,556,556,556,556,556,556,549,611,556,556,556,556,500,556,500,
}
LARGURAS.negrito = {
  278,333,474,556,556,889,722,238,333,333,389,584,278,333,278,278,556,556,556,556,556,556,556,556,556,556,333,333,584,584,584,611,
  975,722,722,722,722,667,611,778,722,278,556,722,611,833,722,778,667,778,722,667,611,722,667,944,667,667,611,333,278,333,584,556,
  333,556,611,556,611,556,333,611,611,278,278,556,278,889,611,611,611,611,389,556,333,611,556,778,556,556,500,389,280,389,584,0,
  744,0,278,556,500,1000,556,556,333,1000,667,333,1000,0,611,0,0,278,278,500,500,350,556,1000,333,1000,556,333,944,0,500,667,
  278,333,556,556,556,556,280,556,333,737,370,556,584,333,737,333,400,549,333,333,333,576,556,278,333,333,365,556,834,834,834,611,
  722,722,722,722,722,722,1000,722,667,667,667,667,278,278,278,278,722,722,778,778,778,778,778,584,778,722,722,722,722,667,667,611,
  556,556,556,556,556,556,889,556,556,556,556,556,278,278,278,278,611,611,611,611,611,611,611,549,611,611,611,611,611,556,611,556,
}

-- texto ----------------------------------------------------------------------

-- Windows-1252: o que não está no lugar do Unicode.
local CP1252 = {
  [0x20AC] = 0x80, [0x201A] = 0x82, [0x0192] = 0x83, [0x201E] = 0x84, [0x2026] = 0x85, [0x2020] = 0x86,
  [0x2021] = 0x87, [0x02C6] = 0x88, [0x2030] = 0x89, [0x0160] = 0x8A, [0x2039] = 0x8B, [0x0152] = 0x8C,
  [0x017D] = 0x8E, [0x2018] = 0x91, [0x2019] = 0x92, [0x201C] = 0x93, [0x201D] = 0x94, [0x2022] = 0x95,
  [0x2013] = 0x96, [0x2014] = 0x97, [0x02DC] = 0x98, [0x2122] = 0x99, [0x0161] = 0x9A, [0x203A] = 0x9B,
  [0x0153] = 0x9C, [0x017E] = 0x9E, [0x0178] = 0x9F,
}

-- O que a fonte não tem mas dá para escrever de outro jeito.
local TROCAS = {
  [0x2192] = '->', [0x2190] = '<-', [0x2212] = '-', [0x266D] = 'b', [0x266F] = '#',
  [0x2009] = ' ', [0x202F] = ' ', [0x200B] = '', [0x200D] = '', [0xFE0F] = '', [0xFEFF] = '',
}

-- Acento solto (texto colado do Mac às vezes vem com a letra e o acento separados).
local SOLTOS = {
  [0x300] = { A = 0xC0, E = 0xC8, I = 0xCC, O = 0xD2, U = 0xD9 },
  [0x301] = { A = 0xC1, E = 0xC9, I = 0xCD, O = 0xD3, U = 0xDA },
  [0x302] = { A = 0xC2, E = 0xCA, I = 0xCE, O = 0xD4, U = 0xDB },
  [0x303] = { A = 0xC3, N = 0xD1, O = 0xD5 },
  [0x308] = { A = 0xC4, E = 0xCB, I = 0xCF, O = 0xD6, U = 0xDC },
  [0x327] = { C = 0xC7 },
}

-- UTF-8 -> bytes em Windows-1252. O que não existe na fonte vira "?".
function PDF.codificar(s)
  s = s:gsub('\t', '  ')
  if not utf8.len(s) then return (s:gsub('%c', ' ')) end
  local out = {}
  for _, c in utf8.codes(s) do
    local solto = SOLTOS[c]
    local ant = out[#out]
    local junto = solto and ant and solto[ant:upper()]
    if junto then
      out[#out] = string.char(ant:match('%l') and junto + 32 or junto)
    elseif c < 32 or c == 127 then
      out[#out + 1] = ' '
    elseif c < 127 or (c >= 0xA0 and c <= 0xFF) then
      out[#out + 1] = string.char(c)
    elseif not solto then
      out[#out + 1] = CP1252[c] and string.char(CP1252[c]) or TROCAS[c] or '?'
    end
  end
  return table.concat(out)
end

-- fontes ---------------------------------------------------------------------

local PESOS = { 'normal', 'negrito', 'demi' }    -- F1, F2, F3 dentro do PDF
local HELVETICA = { normal = 'Helvetica', negrito = 'Helvetica-Bold', demi = 'Helvetica-Bold' }
LARGURAS.demi = LARGURAS.negrito
local fontes                                     -- { peso = fonte lida }; nil = Helvetica

-- Lê de um .ttf o que o PDF pede para embutir a fonte (só o formato 4 do cmap, o comum no Windows).
local function ler_ttf(caminho)
  local f = assert(io.open(caminho, 'rb'))
  local d = f:read('a')
  f:close()
  local function u16(p) return (('>I2'):unpack(d, p + 1)) end
  local function i16(p) return (('>i2'):unpack(d, p + 1)) end
  local function u32(p) return (('>I4'):unpack(d, p + 1)) end
  assert(u32(0) == 0x00010000, 'não é TrueType')
  local tab = {}
  for i = 0, u16(4) - 1 do
    local p = 12 + 16 * i
    tab[d:sub(p + 1, p + 4)] = u32(p + 8)
  end
  local mapa
  for i = 0, u16(tab.cmap + 2) - 1 do
    local p = tab.cmap + 4 + 8 * i
    if u16(p) == 3 and u16(p + 2) == 1 and u16(tab.cmap + u32(p + 4)) == 4 then mapa = tab.cmap + u32(p + 4) end
  end
  assert(mapa, 'sem cmap de Windows')
  local seg2 = u16(mapa + 6)                     -- 2 × número de segmentos
  local function glifo(c)
    for k = 0, seg2 - 2, 2 do
      if c <= u16(mapa + 14 + k) then
        local ini = u16(mapa + 16 + seg2 + k)
        if c < ini then return 0 end
        local delta, p_ro = u16(mapa + 16 + 2 * seg2 + k), mapa + 16 + 3 * seg2 + k
        local ro = u16(p_ro)
        if ro == 0 then return (c + delta) & 0xFFFF end
        local g = u16(p_ro + ro + 2 * (c - ini))
        return g == 0 and 0 or (g + delta) & 0xFFFF
      end
    end
    return 0
  end
  local mil = 1000 / u16(tab.head + 18)
  local n_hm = u16(tab.hhea + 34)
  local unicode = {}
  for u, b in pairs(CP1252) do unicode[b] = u end
  local larguras = {}
  for b = 32, 255 do
    local g = glifo(unicode[b] or b)
    larguras[b - 31] = math.floor(u16(tab.hmtx + 4 * math.min(g, n_hm - 1)) * mil + 0.5)
  end
  local caixa = {}
  for i = 0, 3 do caixa[i + 1] = math.floor(i16(tab.head + 36 + 2 * i) * mil) end
  return {
    dados = d, larguras = larguras, caixa = caixa,
    sobe = math.floor(i16(tab.hhea + 4) * mil), desce = math.floor(i16(tab.hhea + 6) * mil),
  }
end

-- caminhos: { normal, negrito, demi }. Se faltar uma ou não der para ler, fica tudo em Helvetica.
function PDF.usar_fontes(caminhos)
  fontes = nil
  local lidas = {}
  for _, peso in ipairs(PESOS) do
    local ok, fonte = pcall(ler_ttf, caminhos[peso])
    if not ok then return false end
    lidas[peso] = fonte
  end
  fontes = lidas
  return true
end

-- peso: true (negrito), 'demi' ou nada (normal)
local function nome_peso(peso) return peso == true and 'negrito' or peso or 'normal' end

local function largura_bytes(b, corpo, peso)
  peso = nome_peso(peso)
  local t, n = fontes and fontes[peso].larguras or LARGURAS[peso], 0
  for i = 1, #b do n = n + (t[b:byte(i) - 31] or 0) end
  return n * corpo / 1000
end

-- Quebra um texto UTF-8 em linhas (já codificadas) que cabem na largura. Respeita o Enter.
function PDF.quebrar(s, corpo, largura, negrito)
  local linhas = {}
  for par in (s:gsub('\r\n?', '\n') .. '\n'):gmatch('(.-)\n') do
    local linha = nil
    for espaco, palavra in PDF.codificar(par):gmatch('( *)([^ ]+)') do
      local junta = (linha or '') .. espaco .. palavra
      if largura_bytes(junta, corpo, negrito) <= largura then
        linha = junta
      else
        if linha then linhas[#linhas + 1] = linha end
        -- palavra maior que a linha: corta
        while largura_bytes(palavra, corpo, negrito) > largura do
          local n = #palavra - 1
          while n > 1 and largura_bytes(palavra:sub(1, n), corpo, negrito) > largura do n = n - 1 end
          if n < 1 then break end
          linhas[#linhas + 1] = palavra:sub(1, n)
          palavra = palavra:sub(n + 1)
        end
        linha = palavra
      end
    end
    linhas[#linhas + 1] = linha or ''
  end
  return linhas
end

-- documento ------------------------------------------------------------------

function PDF.novo(titulo)
  return setmetatable({ titulo = titulo or '', paginas = {} }, PDF)
end

function PDF:pagina()
  self.atual = {}
  self.paginas[#self.paginas + 1] = self.atual
end

function PDF:ir_para(n) self.atual = self.paginas[n] end

local function num(v) return (('%.2f'):format(v):gsub(',', '.')) end   -- o sistema pode usar vírgula

local function por(self, fmt, ...)
  self.atual[#self.atual + 1] = fmt:format(...)
end

local FONTE = { normal = 'F1', negrito = 'F2', demi = 'F3' }

local function rgb(c)
  return ('%s %s %s rg'):format(num((c >> 16) / 255), num((c >> 8 & 255) / 255), num((c & 255) / 255))
end

-- op: corpo, negrito (true ou 'demi'), cor, direita (x é o fim do texto), pronto (já codificado)
function PDF:texto(x, y, s, op)
  local b = op.pronto and s or PDF.codificar(s)
  if op.direita then x = x - largura_bytes(b, op.corpo, op.negrito) end
  por(self, 'BT %s /%s %s Tf %s %s Td (%s) Tj ET', rgb(op.cor or PDF.TINTA), FONTE[nome_peso(op.negrito)],
    num(op.corpo), num(x), num(PDF.ALTURA - y), (b:gsub('[\\()]', '\\%0')))
end

function PDF:largura(s, corpo, negrito) return largura_bytes(PDF.codificar(s), corpo, negrito) end

function PDF:retangulo(x, y, w, h, cor)
  por(self, '%s %s %s %s %s re f', rgb(cor or PDF.TINTA), num(x), num(PDF.ALTURA - y - h), num(w), num(h))
end

-- d: { altura, largura, caminho } de marca.lua. x, y é o canto de cima; devolve a largura desenhada.
function PDF:desenho(d, x, y, altura, cor)
  local e = altura / d.altura
  local escala = (('%.6f'):format(e):gsub(',', '.'))
  por(self, 'q %s %s 0 0 %s %s %s cm\n%s\nf Q', rgb(cor or PDF.TINTA), escala, escala, num(x), num(PDF.ALTURA - y - altura), d.caminho)
  return d.largura * e
end

function PDF:gerar()
  local PRIMEIRA = 11          -- 1 catálogo, 2 páginas, 3 a 5 fontes, 6 título, 7 a 12 arquivos das fontes
  local out, tam, pos = {}, 0, {}
  local function escrever(s) out[#out + 1] = s; tam = tam + #s end
  local function objeto(n, corpo)
    pos[n] = tam
    escrever(('%d 0 obj\n'):format(n) .. corpo .. '\nendobj\n')
  end

  escrever('%PDF-1.4\n%\xE2\xE3\xCF\xD3\n')
  local filhos = {}
  for i = 1, #self.paginas do filhos[i] = ('%d 0 R'):format(PRIMEIRA + 2 * i) end
  objeto(1, '<< /Type /Catalog /Pages 2 0 R /Lang (pt-BR) >>')
  objeto(2, ('<< /Type /Pages /Count %d /Kids [%s] >>'):format(#self.paginas, table.concat(filhos, ' ')))
  for i, peso in ipairs(PESOS) do
    local n, desc, arq = 2 + i, 5 + 2 * i, 6 + 2 * i
    local fonte = fontes and fontes[peso]
    if fonte then
      local nome = 'MISetl+Fonte-' .. peso
      objeto(n, ('<< /Type /Font /Subtype /TrueType /BaseFont /%s /Encoding /WinAnsiEncoding /FirstChar 32 '
        .. '/LastChar 255 /Widths [%s] /FontDescriptor %d 0 R >>'):format(nome, table.concat(fonte.larguras, ' '), desc))
      objeto(desc, ('<< /Type /FontDescriptor /FontName /%s /Flags 32 /FontBBox [%s] /ItalicAngle 0 /Ascent %d '
        .. '/Descent %d /CapHeight %d /StemV 90 /FontFile2 %d 0 R >>'):format(nome, table.concat(fonte.caixa, ' '),
        fonte.sobe, fonte.desce, fonte.sobe, arq))
      objeto(arq, ('<< /Length %d /Length1 %d >>\nstream\n'):format(#fonte.dados, #fonte.dados) .. fonte.dados .. '\nendstream')
    else
      objeto(n, ('<< /Type /Font /Subtype /Type1 /BaseFont /%s /Encoding /WinAnsiEncoding >>'):format(HELVETICA[peso]))
      objeto(desc, 'null')
      objeto(arq, 'null')
    end
  end
  local titulo = {}
  for _, c in utf8.codes(utf8.len(self.titulo) and self.titulo or 'Setlist') do
    if c < 0x10000 then titulo[#titulo + 1] = ('%04X'):format(c) end
  end
  objeto(6, '<< /Title <FEFF' .. table.concat(titulo) .. '> /Creator (MI Playback Manager) >>')
  for i, p in ipairs(self.paginas) do
    local corpo = table.concat(p, '\n')
    objeto(PRIMEIRA + 2 * i, ('<< /Type /Page /Parent 2 0 R /MediaBox [0 0 %s %s] /Contents %d 0 R '
      .. '/Resources << /Font << /F1 3 0 R /F2 4 0 R /F3 5 0 R >> >> >>'):format(num(PDF.LARGURA), num(PDF.ALTURA), PRIMEIRA + 1 + 2 * i))
    objeto(PRIMEIRA + 1 + 2 * i, ('<< /Length %d >>\nstream\n'):format(#corpo) .. corpo .. '\nendstream')
  end

  local total = PRIMEIRA + 1 + 2 * #self.paginas
  local xref = tam
  escrever(('xref\n0 %d\n0000000000 65535 f \n'):format(total + 1))
  for n = 1, total do escrever(('%010d 00000 n \n'):format(pos[n])) end
  escrever(('trailer\n<< /Size %d /Root 1 0 R /Info 6 0 R >>\nstartxref\n%d\n%%%%EOF\n'):format(total + 1, xref))
  return table.concat(out)
end

return PDF
