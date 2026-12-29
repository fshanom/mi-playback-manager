-- Comandos MIDI da GP-200 além do patch. Manual da GP-200, firmware 1.8.0, p. 74 a 76.
-- Liga/desliga: 0 a 63 desliga, 64 a 127 liga. No CTRL o manual só diz "0 a 127"; na GP-200 do
-- Filipe ele inverte a cada mensagem, com qualquer valor (medido pelo USB em 2026-12-29).

return {
  ctl = { { 'CTL 1', 69 }, { 'CTL 2', 70 }, { 'CTL 3', 71 }, { 'CTL 4', 72 },
          { 'CTL 5', 76 }, { 'CTL 6', 77 }, { 'CTL 7', 78 }, { 'CTL 8', 79 } },
  modulos = { { 'PRE', 48 }, { 'DST', 49 }, { 'AMP', 50 }, { 'NR', 51 }, { 'CAB', 52 },
              { 'EQ', 53 }, { 'MOD', 54 }, { 'DLY', 55 }, { 'RVB', 56 }, { 'WAH', 57 } },
  valores = { { 'Volume', 7 }, { 'Knob 1', 16 }, { 'Knob 2', 18 }, { 'Knob 3', 20 }, { 'Expressão', 11 } },   -- 0 a 100
}
