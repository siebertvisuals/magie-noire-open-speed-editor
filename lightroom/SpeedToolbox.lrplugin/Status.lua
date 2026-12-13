-- "Speed Toolbox: status" menu: shows the server state, read from the
-- plugin preferences that Init.lua keeps up to date (no require: it fails
-- on this Lightroom).

local LrTasks = import 'LrTasks'
local LrDialogs = import 'LrDialogs'
local LrPrefs = import 'LrPrefs'

LrTasks.startAsyncTask(function()
  local P = LrPrefs.prefsForPlugin()
  local beat = tonumber(P.heartbeat)
  local age = beat and (os.time() - beat) or nil

  local lines = {}
  if P.phase == nil then
    table.insert(lines, "Init.lua has never run.")
  end
  table.insert(lines, 'Server: ' .. ((age and age <= 5) and 'running' or 'stopped'))
  table.insert(lines, 'Step: ' .. tostring(P.phase))
  table.insert(lines, 'Last heartbeat: ' .. (age and (age .. ' s ago') or 'never'))
  table.insert(lines, 'App connected: ' .. (P.appConnected and 'yes' or 'no'))
  if P.lastError then table.insert(lines, 'Last error: ' .. tostring(P.lastError)) end
  table.insert(lines, 'Trace: ' .. tostring(P.tracePath))
  table.insert(lines, '')
  table.insert(lines, 'To restart: Plug-in Manager › Reload Plug-in.')

  LrDialogs.message('Speed Toolbox', table.concat(lines, '\n'), 'info')
end)
