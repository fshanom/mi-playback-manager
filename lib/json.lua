-- JSON mínimo (encode/decode) para guardar os setlists no projeto.
-- Chaves de objeto saem em ordem alfabética para o texto ficar estável.

local json = {}

json.nulo = setmetatable({}, { __tostring = function() return 'null' end }) -- escreve null (nil some da tabela)

local escapes = {
  ['"'] = '\\"', ['\\'] = '\\\\', ['\b'] = '\\b', ['\f'] = '\\f',
  ['\n'] = '\\n', ['\r'] = '\\r', ['\t'] = '\\t',
}

local function encode_string(s)
  return '"' .. s:gsub('[%c"\\]', function(c)
    return escapes[c] or string.format('\\u%04x', c:byte())
  end) .. '"'
end

local function is_array(t)
  local n = 0
  for k in pairs(t) do
    if type(k) ~= 'number' or k < 1 or k % 1 ~= 0 then return false end
    n = n + 1
  end
  for i = 1, n do if t[i] == nil then return false end end
  return true, n
end

local encode

local function encode_table(t, seen)
  if seen[t] then error('json: referência circular') end
  seen[t] = true
  local out = {}
  local arr, n = is_array(t)
  if arr and n > 0 then
    for i = 1, n do out[i] = encode(t[i], seen) end
    seen[t] = nil
    return '[' .. table.concat(out, ',') .. ']'
  end
  if arr then seen[t] = nil; return '[]' end
  local keys = {}
  for k in pairs(t) do keys[#keys + 1] = tostring(k) end
  table.sort(keys)
  for _, k in ipairs(keys) do
    local v = t[k]
    if v == nil then v = t[tonumber(k)] end
    out[#out + 1] = encode_string(k) .. ':' .. encode(v, seen)
  end
  seen[t] = nil
  return '{' .. table.concat(out, ',') .. '}'
end

encode = function(v, seen)
  if v == json.nulo then return 'null' end
  local tv = type(v)
  if tv == 'nil' then return 'null'
  elseif tv == 'boolean' then return tostring(v)
  elseif tv == 'number' then
    if v ~= v or v == math.huge or v == -math.huge then return 'null' end
    if math.type(v) == 'integer' then return tostring(v) end
    if v % 1 == 0 and math.abs(v) < 1e15 then return string.format('%d', v) end
    local curto = string.format('%.15g', v)
    return tonumber(curto) == v and curto or string.format('%.17g', v)
  elseif tv == 'string' then return encode_string(v)
  elseif tv == 'table' then return encode_table(v, seen)
  end
  error('json: tipo não suportado: ' .. tv)
end

function json.encode(v) return encode(v, {}) end

-- Igual, só com bytes ASCII (SysEx exige < 0x80): o resto vira \uXXXX. Fora do ASCII só
-- existe dentro de texto, então dá para trocar no JSON pronto.
function json.encode_ascii(v)
  local s = json.encode(v):gsub('[\xC2-\xF4][\x80-\xBF]+', function(c)
    if utf8.len(c) ~= 1 then return nil end
    local cp = utf8.codepoint(c)
    if cp < 0x10000 then return string.format('\\u%04x', cp) end
    cp = cp - 0x10000
    return string.format('\\u%04x\\u%04x', 0xD800 + (cp >> 10), 0xDC00 + (cp & 0x3FF))
  end)
  return (s:gsub('[\x80-\xFF]', '\\ufffd'))   -- UTF-8 quebrado
end

-- decode -----------------------------------------------------------------

local function decode_error(str, i, msg)
  error(string.format('json: %s na posição %d', msg, i), 0)
end

local function skip(str, i)
  local _, e = str:find('^[ \n\r\t]*', i)
  return e + 1
end

local function utf8_char(cp)
  return utf8.char(cp)
end

local parse

local function parse_string(str, i)
  local out, j = {}, i + 1
  while true do
    local c = str:sub(j, j)
    if c == '' then decode_error(str, j, 'string sem fim') end
    if c == '"' then return table.concat(out), j + 1 end
    if c == '\\' then
      local e = str:sub(j + 1, j + 1)
      local map = { b = '\b', f = '\f', n = '\n', r = '\r', t = '\t', ['"'] = '"', ['\\'] = '\\', ['/'] = '/' }
      if map[e] then
        out[#out + 1] = map[e]; j = j + 2
      elseif e == 'u' then
        local hex = str:sub(j + 2, j + 5)
        local cp = tonumber(hex, 16)
        if not cp then decode_error(str, j, 'escape \\u inválido') end
        j = j + 6
        if cp >= 0xD800 and cp <= 0xDBFF and str:sub(j, j + 1) == '\\u' then
          local lo = tonumber(str:sub(j + 2, j + 5), 16)
          if lo and lo >= 0xDC00 and lo <= 0xDFFF then
            cp = 0x10000 + (cp - 0xD800) * 0x400 + (lo - 0xDC00)
            j = j + 6
          end
        end
        out[#out + 1] = utf8_char(cp)
      else
        decode_error(str, j, 'escape inválido')
      end
    else
      local s, e = str:find('^[^"\\]+', j)
      out[#out + 1] = str:sub(s, e); j = e + 1
    end
  end
end

parse = function(str, i)
  i = skip(str, i)
  local c = str:sub(i, i)
  if c == '{' then
    local obj = {}
    i = skip(str, i + 1)
    if str:sub(i, i) == '}' then return obj, i + 1 end
    while true do
      i = skip(str, i)
      if str:sub(i, i) ~= '"' then decode_error(str, i, 'chave esperada') end
      local k; k, i = parse_string(str, i)
      i = skip(str, i)
      if str:sub(i, i) ~= ':' then decode_error(str, i, '":" esperado') end
      local v; v, i = parse(str, i + 1)
      obj[k] = v
      i = skip(str, i)
      local d = str:sub(i, i)
      if d == '}' then return obj, i + 1 end
      if d ~= ',' then decode_error(str, i, '"," ou "}" esperado') end
      i = i + 1
    end
  elseif c == '[' then
    local arr = {}
    i = skip(str, i + 1)
    if str:sub(i, i) == ']' then return arr, i + 1 end
    while true do
      local v; v, i = parse(str, i)
      arr[#arr + 1] = v
      i = skip(str, i)
      local d = str:sub(i, i)
      if d == ']' then return arr, i + 1 end
      if d ~= ',' then decode_error(str, i, '"," ou "]" esperado') end
      i = i + 1
    end
  elseif c == '"' then
    return parse_string(str, i)
  elseif str:sub(i, i + 3) == 'true' then return true, i + 4
  elseif str:sub(i, i + 4) == 'false' then return false, i + 5
  elseif str:sub(i, i + 3) == 'null' then return nil, i + 4
  else
    local s, e = str:find('^-?%d+%.?%d*[eE]?[-+]?%d*', i)
    if not s then decode_error(str, i, 'valor inesperado') end
    return tonumber(str:sub(s, e)), e + 1
  end
end

function json.decode(str)
  if type(str) ~= 'string' or str == '' then return nil end
  local v, i = parse(str, 1)
  i = skip(str, i)
  if i <= #str then decode_error(str, i, 'texto sobrando') end
  return v
end

return json
