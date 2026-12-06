-- Menu « Speed Toolbox : état » : affiche l'état du serveur, lu dans les
-- préférences du plugin qu'Init.lua tient à jour (pas de require : il échoue
-- sur ce Lightroom).

local LrTasks = import 'LrTasks'
local LrDialogs = import 'LrDialogs'
local LrPrefs = import 'LrPrefs'

LrTasks.startAsyncTask(function()
  local P = LrPrefs.prefsForPlugin()
  local beat = tonumber(P.heartbeat)
  local age = beat and (os.time() - beat) or nil

  local lines = {}
  if P.phase == nil then
    table.insert(lines, "Init.lua n'a jamais tourné.")
  end
  table.insert(lines, 'Serveur : ' .. ((age and age <= 5) and 'en marche' or 'arrêté'))
  table.insert(lines, 'Étape : ' .. tostring(P.phase))
  table.insert(lines, 'Dernier signe de vie : ' .. (age and ('il y a ' .. age .. ' s') or 'jamais'))
  table.insert(lines, 'App connectée : ' .. (P.appConnected and 'oui' or 'non'))
  if P.lastError then table.insert(lines, 'Dernière erreur : ' .. tostring(P.lastError)) end
  table.insert(lines, 'Trace : ' .. tostring(P.tracePath))
  table.insert(lines, '')
  table.insert(lines, 'Pour relancer : Gestionnaire de modules externes › Charger de nouveau.')

  LrDialogs.message('Speed Toolbox', table.concat(lines, '\n'), 'info')
end)
