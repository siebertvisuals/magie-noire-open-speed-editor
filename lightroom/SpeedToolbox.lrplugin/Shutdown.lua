-- Arrêt du plugin : changer la génération dans les préférences arrête la
-- boucle d'Init.lua, qui ferme alors ses sockets.

local LrPrefs = import 'LrPrefs'

return {
  LrShutdownFunction = function(doneFunction)
    local P = LrPrefs.prefsForPlugin()
    P.generation = (tonumber(P.generation) or 0) + 1
    P.phase = 'arrêté'
    doneFunction()
  end,
}
