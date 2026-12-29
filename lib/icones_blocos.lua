-- Ícones dos blocos da GP-200, em traço, desenhados num quadrado de 28 x 28 com o canto em (x, y).

return function(ImGui)
  local I = {}
  local G = 1.8            -- espessura do traço

  local function linha(dl, cor, pontos, x, y, fechada)
    for i = 1, #pontos, 2 do ImGui.DrawList_PathLineTo(dl, x + pontos[i], y + pontos[i + 1]) end
    ImGui.DrawList_PathStroke(dl, cor, fechada and ImGui.DrawFlags_Closed or 0, G)
  end
  local function circulo(dl, cor, x, y, r) ImGui.DrawList_AddCircle(dl, x, y, r, cor, 0, G) end
  local function ponto(dl, cor, x, y, r) ImGui.DrawList_AddCircleFilled(dl, x, y, r, cor) end
  local function caixa(dl, cor, x, y, x2, y2, r) ImGui.DrawList_AddRect(dl, x, y, x2, y2, cor, r, 0, G) end
  local function arco(dl, cor, x, y, r, de, ate)
    ImGui.DrawList_PathArcTo(dl, x, y, r, math.rad(de), math.rad(ate))
    ImGui.DrawList_PathStroke(dl, cor, 0, G)
  end

  function I.PRE(dl, c, x, y)        -- botão de girar
    circulo(dl, c, x + 14, y + 15, 7)
    linha(dl, c, { 14, 15, 18, 10.5 }, x, y)
    for _, a in ipairs { 150, 210, 270, 330, 30 } do
      local cs, sn = math.cos(math.rad(a)), math.sin(math.rad(a))
      ponto(dl, c, x + 14 + 11.5 * cs, y + 15 + 11.5 * sn, 1.2)
    end
  end
  function I.WAH(dl, c, x, y)        -- pedal de pisar
    linha(dl, c, { 3, 23, 25, 23 }, x, y)
    linha(dl, c, { 4, 17, 23, 7, 25, 10.5, 6, 20.5 }, x, y, true)
    linha(dl, c, { 15, 16.5, 15, 23 }, x, y)
  end
  function I.DST(dl, c, x, y)        -- raio
    linha(dl, c, { 16, 3, 7, 16, 13, 16, 11, 25, 21, 11.5, 14.5, 11.5 }, x, y, true)
  end
  function I.AMP(dl, c, x, y)        -- cabeçote
    caixa(dl, c, x + 2.5, y + 7, x + 25.5, y + 22, 2.5)
    linha(dl, c, { 10, 7, 10, 4, 18, 4, 18, 7 }, x, y)
    for i = 0, 3 do ponto(dl, c, x + 7 + i * 4.7, y + 12, 1.5) end
    linha(dl, c, { 6.5, 17.5, 21.5, 17.5 }, x, y)
  end
  function I.NR(dl, c, x, y)         -- ruído que vira silêncio
    linha(dl, c, { 2, 14, 4, 8, 6.5, 21, 9, 6, 11.5, 20, 13.5, 14, 26, 14 }, x, y)
  end
  function I.CAB(dl, c, x, y)        -- caixa com o falante
    caixa(dl, c, x + 4, y + 3.5, x + 24, y + 24.5, 2.5)
    circulo(dl, c, x + 14, y + 14, 7)
    ponto(dl, c, x + 14, y + 14, 2.4)
  end
  function I.EQ(dl, c, x, y)         -- três faders
    for i, alto in ipairs { 17, 9, 14 } do
      local px = 6 + (i - 1) * 8
      linha(dl, c, { px, 4, px, 24 }, x, y)
      ImGui.DrawList_AddRectFilled(dl, x + px - 3.2, y + alto - 2, x + px + 3.2, y + alto + 2, c, 1.2)
    end
  end
  function I.MOD(dl, c, x, y)        -- duas ondas
    for _, desce in ipairs { 0, 7 } do
      local p = {}
      for i = 0, 24 do p[#p + 1] = 2 + i; p[#p + 1] = 10.5 + desce - 4 * math.sin(i / 12 * 2 * math.pi) end
      linha(dl, c, p, x, y)
    end
  end
  function I.DLY(dl, c, x, y)        -- repetições cada vez menores
    for i, h in ipairs { 10, 7, 4.5, 2.5, 1.2 } do
      local px = 3.5 + (i - 1) * 5.2
      linha(dl, c, { px, 14 - h, px, 14 + h }, x, y)
    end
  end
  function I.RVB(dl, c, x, y)        -- som se abrindo no espaço
    ponto(dl, c, x + 5, y + 14, 2.4)
    for _, r in ipairs { 8, 13.5, 19 } do arco(dl, c, x + 5, y + 14, r, -40, 40) end
  end

  return I
end
