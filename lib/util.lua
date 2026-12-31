-- Utilidades: tempo, texto e identificadores.

local U = {}

-- 245.4 -> "4:05"; 3725 -> "1:02:05"
function U.tempo(seg, sinal)
  if seg == nil then return '--:--' end
  local neg = seg < 0
  seg = math.floor(math.abs(seg) + 0.5)
  local h = seg // 3600
  local m = (seg % 3600) // 60
  local s = seg % 60
  local txt
  if h > 0 then
    txt = string.format('%d:%02d:%02d', h, m, s)
  else
    txt = string.format('%d:%02d', m, s)
  end
  if neg then return '-' .. txt end
  if sinal then return '+' .. txt end
  return txt
end

-- Duração por extenso curta: 3725 -> "1h02", 1520 -> "25 min"
function U.duracao_curta(seg)
  seg = math.floor((seg or 0) + 0.5)
  local h = seg // 3600
  local m = (seg % 3600) // 60
  if h > 0 then return string.format('%dh%02d', h, m) end
  return string.format('%d min', m)
end

-- Hora do relógio daqui a `seg` segundos: "22:41"
function U.relogio(seg)
  return os.date('%H:%M', os.time() + math.floor((seg or 0) + 0.5))
end

local acentos = {
  ['á'] = 'Á', ['à'] = 'À', ['â'] = 'Â', ['ã'] = 'Ã', ['ä'] = 'Ä',
  ['é'] = 'É', ['è'] = 'È', ['ê'] = 'Ê', ['ë'] = 'Ë',
  ['í'] = 'Í', ['ì'] = 'Ì', ['î'] = 'Î', ['ï'] = 'Ï',
  ['ó'] = 'Ó', ['ò'] = 'Ò', ['ô'] = 'Ô', ['õ'] = 'Õ', ['ö'] = 'Ö',
  ['ú'] = 'Ú', ['ù'] = 'Ù', ['û'] = 'Û', ['ü'] = 'Ü',
  ['ç'] = 'Ç', ['ñ'] = 'Ñ',
}

-- Caixa alta que respeita acentos (string.upper só mexe em ASCII).
function U.maiusculas(s)
  s = s:upper()
  return (s:gsub('[\xC3][\x80-\xBF]', function(c) return acentos[c] or c end))
end

-- Anotação de várias linhas numa só, para listas e textos corridos.
function U.uma_linha(s)
  return (s:gsub('^%s+', ''):gsub('%s+$', ''):gsub('%s*\n%s*', ' / '))
end

-- Os primeiros n caracteres, sem partir um acento no meio.
function U.cortar(s, n)
  if not utf8.len(s) then return s:sub(1, n) end
  local fim = utf8.offset(s, n + 1)
  return fim and s:sub(1, fim - 1) or s
end

function U.uid()
  return string.format('%08x%04x', math.random(0, 0x7fffffff), math.random(0, 0xffff))
end

function U.copiar(t)
  if type(t) ~= 'table' then return t end
  local c = {}
  for k, v in pairs(t) do c[k] = U.copiar(v) end
  return c
end

function U.clamp(v, a, b)
  if v < a then return a end
  if v > b then return b end
  return v
end

return U
