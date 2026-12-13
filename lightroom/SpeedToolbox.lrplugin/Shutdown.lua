-- Plugin shutdown: changing the generation in the preferences stops the
-- Init.lua loop, which then closes its sockets.

local LrPrefs = import 'LrPrefs'

return {
  LrShutdownFunction = function(doneFunction)
    local P = LrPrefs.prefsForPlugin()
    P.generation = (tonumber(P.generation) or 0) + 1
    P.phase = 'stopped'
    doneFunction()
  end,
}
