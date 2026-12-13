-- Plugin server: two local sockets and a wait loop.
--
-- The SDK only offers one-way sockets, and it is the plugin that listens:
--   127.0.0.1:58761  the app writes, the plugin reads   (commands)
--   127.0.0.1:58762  the plugin writes, the app reads   (values, module)
-- One line per message, terminated by \n.
--
-- Commands received:
--   hello                    → pong + module <name>
--   ping                     → pong
--   get <param>              → value <param> <v>   (and follows this setting)
--   add <param> <delta>      → value <param> <v>   (clamped to the setting's range)
--   set <param> <v>          → value <param> <v>
--   reset <param>            → value <param> <v>
--   do <action> [arg]       → done <action>   (see doAction)
--   presets                  → presets\t<name>\t<name>…   (freezes the original settings)
--   curve-get <channel>      → curve <channel> x,y;x,y…   (channel: rgb, red, green, blue)
--   curve-set <channel> x,y;…  applies the curve (applyDevelopSettings)
--   preset-preview <n>       applies preset n in one undoable transaction → preview-done <n>
--   preset-apply <n>         applies preset n (no preview)
--   preset-name <Folder · Name>  applies this preset to the selected photos
--   preset-names             presetnames\t<name>… (all presets, without touching the photo)
--   preset-commit <n>        confirms the preview (also applied to the other selected photos) / preset-cancel
-- Messages sent spontaneously:
--   module <name>            when the module changes (library, develop…)
--   tool <name>              active develop tool (loupe, crop, masking… ; none outside Develop)
--   range <param> <min> <max>  real bounds of a setting (once per setting)
--   value <param> <v>        when a followed setting changes (mouse included)
--   error <text>
--
-- No require: on this Lightroom, require fails for any plugin module
-- ("Could not load toolkit script"). The state shown by the menu (Status.lua)
-- and the shutdown (Shutdown.lua) go through the plugin preferences (LrPrefs):
--   generation   each start increments it; a loop from another generation stops
--   phase, lastError, appConnected, heartbeat (os.time, every 2 s)

local LrTasks = import 'LrTasks'
local LrSocket = import 'LrSocket'
local LrFunctionContext = import 'LrFunctionContext'
local LrDevelopController = import 'LrDevelopController'
local LrApplicationView = import 'LrApplicationView'
local LrPathUtils = import 'LrPathUtils'
local LrPrefs = import 'LrPrefs'
local LrSelection = import 'LrSelection'
local LrApplication = import 'LrApplication'

local P = LrPrefs.prefsForPlugin()
local ST = { running = false, sender = nil, watched = {} }

local function setStatus(phase, err)
  P.phase = phase
  if err ~= nil then P.lastError = err end
end

-- Trace in pure Lua (io.open), independent of LrLogger.
local tracePath = nil
pcall(function()
  tracePath = LrPathUtils.child(LrPathUtils.getStandardFilePath('home'),
    'Library/Logs/Adobe/Lightroom/LrClassicLogs/SpeedToolbox-trace.txt')
end)
local Trace = {
  write = function(msg)
    if not tracePath then return end
    pcall(function()
      local f = io.open(tracePath, 'a')
      if f then
        local ok, s = pcall(os.date, '%Y-%m-%d %H:%M:%S ')
        f:write((ok and s or '') .. tostring(msg) .. '\n')
        f:close()
      end
    end)
  end,
}
P.tracePath = tracePath
Trace.write('Init.lua executed')

local COMMAND_PORT = 58761
local EVENT_PORT = 58762

local function send(line)
  local sender = ST.sender
  if sender then
    local ok, err = pcall(function() sender:send(line .. '\n') end)
    if not ok then Trace.write('send failed: ' .. tostring(err)) end
  end
end

local function currentModule()
  return LrApplicationView.getCurrentModuleName() or 'unknown'
end

-- Local settings (masks) are called "local_Exposure" or "local_Exposure2012"
-- depending on the version: we try both and keep the one that answers.
local resolved = {}
local rangeSent = {}

local function resolve(id)
  if resolved[id] then return resolved[id] end
  local ok, v = LrTasks.pcall(LrDevelopController.getValue, id)
  if ok and type(v) == 'number' then resolved[id] = id return id end
  if string.sub(id, 1, 6) == 'local_' then
    local alt = id .. '2012'
    local ok2, v2 = LrTasks.pcall(LrDevelopController.getValue, alt)
    if ok2 and type(v2) == 'number' then resolved[id] = alt return alt end
  end
  return id
end

local function pushValue(param)
  local real = resolve(param)
  local ok, v = LrTasks.pcall(LrDevelopController.getValue, real)
  if ok and type(v) == 'number' then
    if not rangeSent[param] then
      local okr, lo, hi = LrTasks.pcall(LrDevelopController.getRange, real)
      if okr and type(lo) == 'number' and type(hi) == 'number' then
        rangeSent[param] = true
        send(string.format('range %s %.6g %.6g', param, lo, hi))
      end
    end
    send(string.format('value %s %.6g', param, v))
  elseif not ok then
    send('error get ' .. param .. ' ' .. tostring(v))
  end
end

local function inDevelop()
  if currentModule() == 'develop' then return true end
  send('error not-develop')
  return false
end

local function clamp(param, v)
  local lo, hi = LrDevelopController.getRange(param)
  if lo and v < lo then v = lo end
  if hi and v > hi then v = hi end
  return v
end

-- One-off actions (Speed Editor keys): culling, navigation, tools.
local labels = { red = true, yellow = true, green = true, blue = true, purple = true, none = true }
local tools = { loupe = true, crop = true, dust = true, redeye = true, masking = true, gradient = true, circularGradient = true, localized = true }

-- Crop to a ratio: "crop-ratio 4:5" (orientation follows the photo) or "crop-ratio original".
-- Largest possible centered rectangle; the photo size is deduced from
-- its cropped dimensions and the current crop (valid with an angle of 0).
local function cropRatio(arg)
  if not inDevelop() then return end
  local function setv(p, v) pcall(LrDevelopController.setValue, p, v) end
  pcall(LrDevelopController.setValue, 'CropConstrainAspectRatio', false)
  if arg == 'original' then
    setv('CropLeft', 0) setv('CropTop', 0) setv('CropRight', 1) setv('CropBottom', 1)
    return
  end
  local rw, rh = string.match(tostring(arg), '^(%d+%.?%d*):(%d+%.?%d*)$')
  rw, rh = tonumber(rw), tonumber(rh)
  if not rw or not rh or rw <= 0 or rh <= 0 then send('error bad-ratio ' .. tostring(arg)) return end
  local ok, err = LrTasks.pcall(function()
    local photo = LrApplication.activeCatalog():getTargetPhoto()
    if not photo then error('no-photo') end
    local d = photo:getRawMetadata('croppedDimensions')
    local l = LrDevelopController.getValue('CropLeft')
    local r = LrDevelopController.getValue('CropRight')
    local t = LrDevelopController.getValue('CropTop')
    local b = LrDevelopController.getValue('CropBottom')
    local fullW = d.width / math.max(r - l, 0.01)
    local fullH = d.height / math.max(b - t, 0.01)
    local big, small = math.max(rw, rh), math.min(rw, rh)
    local ratio = (fullW >= fullH) and (big / small) or (small / big)
    local tw, th
    if fullW / fullH > ratio then th = fullH tw = fullH * ratio else tw = fullW th = fullW / ratio end
    local nw, nh = tw / fullW, th / fullH
    local left, top = (1 - nw) / 2, (1 - nh) / 2
    setv('CropLeft', left) setv('CropRight', left + nw)
    setv('CropTop', top) setv('CropBottom', top + nh)
  end)
  if not ok then send('error crop-ratio ' .. tostring(err)) end
end

-- Tone curve: read and write per channel (rgb, red, green, blue).
-- Points are sent as "x,y;x,y" (0 to 255). Writing goes through
-- applyDevelopSettings; the last send wins while a write is in progress.
local curveKeys = { rgb = 'ToneCurvePV2012', red = 'ToneCurvePV2012Red', green = 'ToneCurvePV2012Green', blue = 'ToneCurvePV2012Blue' }
local curveWanted = nil
local curveWorker = false

local function curveGet(channel)
  local key = curveKeys[channel]
  if not key then send('error bad-channel ' .. tostring(channel)) return end
  if not inDevelop() then return end
  LrTasks.startAsyncTask(function()
    local ok, err = LrTasks.pcall(function()
      local photo = LrApplication.activeCatalog():getTargetPhoto()
      if not photo then error('no-photo') end
      local flat = photo:getDevelopSettings()[key]
      local parts = {}
      if type(flat) == 'table' and #flat >= 4 then
        for i = 1, #flat - 1, 2 do parts[#parts + 1] = string.format('%g,%g', flat[i], flat[i + 1]) end
      else
        parts = { '0,0', '255,255' }
      end
      send('curve ' .. channel .. ' ' .. table.concat(parts, ';'))
    end)
    if not ok then send('error curve-get ' .. tostring(err)) end
  end)
end

local function curveSet(channel, text)
  local key = curveKeys[channel]
  if not key then send('error bad-channel ' .. tostring(channel)) return end
  local flat = {}
  for x, y in string.gmatch(tostring(text), '([%d%.%-]+),([%d%.%-]+)') do
    flat[#flat + 1] = tonumber(x)
    flat[#flat + 1] = tonumber(y)
  end
  if #flat < 4 then send('error bad-curve') return end
  curveWanted = { key = key, flat = flat }
  if curveWorker then return end
  curveWorker = true
  LrTasks.startAsyncTask(function()
    local catalog = LrApplication.activeCatalog()
    while curveWanted ~= nil do
      local want = curveWanted
      curveWanted = nil
      local ok, err = LrTasks.pcall(function()
        local photo = catalog:getTargetPhoto()
        if not photo then error('no-photo') end
        catalog:withWriteAccessDo('Speed Toolbox: curve', function()
          local settings = {}
          settings[want.key] = want.flat
          settings.ToneCurveName2012 = 'Custom'
          photo:applyDevelopSettings(settings)
        end)
      end)
      if not ok then send('error curve-set ' .. tostring(err)) end
    end
    curveWorker = false
  end)
end

local function doAction(action, arg)
  if action == 'rating' then
    local n = tonumber(arg)
    if not n or n < 0 or n > 5 then send('error bad-rating ' .. tostring(arg)) return end
    LrSelection.setRating(n)
  elseif action == 'pick' then
    LrSelection.flagAsPick()
  elseif action == 'reject' then
    LrSelection.flagAsReject()
  elseif action == 'unflag' then
    LrSelection.removeFlag()
  elseif action == 'label' then
    if not labels[arg] then send('error bad-label ' .. tostring(arg)) return end
    LrSelection.setColorLabel(arg)
  elseif action == 'next' then
    LrSelection.nextPhoto()
  elseif action == 'previous' then
    LrSelection.previousPhoto()
  elseif action == 'module' then
    LrApplicationView.switchToModule(arg)
  elseif action == 'toggle-module' then
    LrApplicationView.switchToModule(currentModule() == 'develop' and 'library' or 'develop')
  elseif action == 'autotone' then
    if not inDevelop() then return end
    LrDevelopController.setAutoTone()
  elseif action == 'reset-all' then
    if not inDevelop() then return end
    LrDevelopController.resetAllDevelopAdjustments()
  elseif action == 'crop-ratio' then
    -- Metadata reads must happen inside a task.
    LrTasks.startAsyncTask(function() cropRatio(arg) end)
  elseif action == 'rotate' then
    if arg ~= 'left' and arg ~= 'right' then send('error bad-rotate ' .. tostring(arg)) return end
    LrTasks.startAsyncTask(function()
      local ok, err = LrTasks.pcall(function()
        local catalog = LrApplication.activeCatalog()
        local photo = catalog:getTargetPhoto()
        if not photo then return end
        catalog:withWriteAccessDo('Speed Toolbox: rotate', function()
          if arg == 'left' then photo:rotateLeft() else photo:rotateRight() end
        end)
      end)
      if not ok then send('error rotate ' .. tostring(err)) end
    end)
  elseif action == 'tool' then
    if not tools[arg] then send('error bad-tool ' .. tostring(arg)) return end
    if currentModule() ~= 'develop' then LrApplicationView.switchToModule('develop') end
    LrDevelopController.selectTool(arg)
  else
    send('error unknown-action ' .. tostring(action))
    return
  end
  send('done ' .. action)
end

-- Presets with preview: the preset is applied to the photo as a single
-- undoable step (see below).
local presetList = {}
local originalSettings = nil
local previewPhoto = nil
local targetPhotos = {} -- photos selected at opening: the confirmed preset is applied to all of them
local wantedPreview = nil -- wanted number (0 = original); the last one requested wins
local previewWorker = false

-- The preview is ONE undoable transaction: the app undoes it itself
-- (Edit > Undo) before the next preview, which leaves no trace in the
-- history and no residual mask or setting. The plugin applies, then answers
-- "preview-done n"; it never goes back on its own.
local function runPreviewWorker()
  if previewWorker then return end
  previewWorker = true
  LrTasks.startAsyncTask(function()
    local catalog = LrApplication.activeCatalog()
    while wantedPreview ~= nil do
      local want = wantedPreview
      wantedPreview = nil
      if previewPhoto and want > 0 and presetList[want] then
        local ok, err = LrTasks.pcall(function()
          catalog:withWriteAccessDo('Speed Toolbox: preset preview', function()
            previewPhoto:applyDevelopPreset(presetList[want].preset)
          end)
        end)
        if ok then send('preview-done ' .. want)
        else Trace.write('preview failed: ' .. tostring(err)) send('error preview ' .. tostring(err)) end
      end
    end
    previewWorker = false
  end)
end

local function beginPresets()
  LrTasks.startAsyncTask(function()
    if not inDevelop() then return end
    local catalog = LrApplication.activeCatalog()
    previewPhoto = catalog:getTargetPhoto()
    targetPhotos = catalog:getTargetPhotos() or {}
    if not previewPhoto then send('error no-photo') return end
    originalSettings = previewPhoto:getDevelopSettings()
    presetList = {}
    local names = {}
    for _, folder in ipairs(LrApplication.developPresetFolders()) do
      for _, preset in ipairs(folder:getDevelopPresets()) do
        table.insert(presetList, { preset = preset })
        local name = (folder:getName() .. ' · ' .. preset:getName()):gsub('[\t\r\n]', ' ')
        table.insert(names, name)
      end
    end
    send('presets\t' .. table.concat(names, '\t'))
  end)
end

local function previewPreset(n)
  if not n then return end
  wantedPreview = n
  runPreviewWorker()
end

local function applyToPhotos(n, onlyOthers)
  if not n or not presetList[n] then send('error bad-preset ' .. tostring(n)) return end
  LrTasks.startAsyncTask(function()
    local photo = previewPhoto
    if not photo then send('error no-photo') return end
    local ok, err = LrTasks.pcall(function()
      LrApplication.activeCatalog():withWriteAccessDo('Speed Toolbox: preset', function()
        if not onlyOthers then photo:applyDevelopPreset(presetList[n].preset) end
        for _, other in ipairs(targetPhotos) do
          if other ~= photo then other:applyDevelopPreset(presetList[n].preset) end
        end
      end)
    end)
    if not ok then Trace.write('preset failed: ' .. tostring(err)) send('error preset ' .. tostring(err)) end
  end)
end

local function applyPreset(n) applyToPhotos(n, false) end

local function allPresetNames()
  local names = {}
  for _, folder in ipairs(LrApplication.developPresetFolders()) do
    for _, preset in ipairs(folder:getDevelopPresets()) do
      local full = (folder:getName() .. ' · ' .. preset:getName()):gsub('[\t\r\n]', ' ')
      table.insert(names, full)
    end
  end
  return names
end

-- Applies the preset of this name ("Folder · Name") to the selected photos.
local function applyPresetNamed(name)
  LrTasks.startAsyncTask(function()
    local catalog = LrApplication.activeCatalog()
    local photos = catalog:getTargetPhotos() or {}
    if #photos == 0 then send('error no-photo') return end
    local found
    for _, folder in ipairs(LrApplication.developPresetFolders()) do
      for _, preset in ipairs(folder:getDevelopPresets()) do
        local full = (folder:getName() .. ' · ' .. preset:getName()):gsub('[\t\r\n]', ' ')
        if full == name then found = preset break end
      end
      if found then break end
    end
    if not found then send('error preset-not-found') return end
    local ok, err = LrTasks.pcall(function()
      catalog:withWriteAccessDo('Speed Toolbox: preset', function()
        for _, photo in ipairs(photos) do photo:applyDevelopPreset(found) end
      end)
    end)
    if not ok then Trace.write('preset failed: ' .. tostring(err)) send('error preset ' .. tostring(err)) end
  end)
end

local function endPresets(keep, n)
  -- Confirm: the last requested preview finishes applying, then it is extended to the other chosen photos.
  if keep and n and n > 0 and #targetPhotos > 1 then
    LrTasks.startAsyncTask(function()
      while previewWorker or wantedPreview ~= nil do LrTasks.sleep(0.05) end
      applyToPhotos(n, true)
    end)
  end
end

local function handle(line)
  local cmd, a, b = string.match(line, '^%s*(%S+)%s*(%S*)%s*(%S*)')
  if not cmd then return end

  if cmd == 'hello' then
    send('pong')
    send('module ' .. currentModule())
  elseif cmd == 'ping' then
    send('pong')
  elseif cmd == 'get' then
    ST.watched[a] = true
    pushValue(a)
  elseif cmd == 'add' then
    if not inDevelop() then return end
    local delta = tonumber(b)
    if not delta then send('error bad-number ' .. tostring(b)) return end
    ST.watched[a] = true
    local real = resolve(a)
    local v = LrDevelopController.getValue(real) or 0
    LrDevelopController.setValue(real, clamp(real, v + delta))
    pushValue(a)
  elseif cmd == 'set' then
    if not inDevelop() then return end
    local v = tonumber(b)
    if not v then send('error bad-number ' .. tostring(b)) return end
    ST.watched[a] = true
    local real = resolve(a)
    LrDevelopController.setValue(real, clamp(real, v))
    pushValue(a)
  elseif cmd == 'reset' then
    if not inDevelop() then return end
    ST.watched[a] = true
    LrDevelopController.resetToDefault(resolve(a))
    pushValue(a)
  elseif cmd == 'do' then
    doAction(a, b)
  elseif cmd == 'check' then
    if not inDevelop() then return end
    local function exists(id)
      local ok, v = LrTasks.pcall(LrDevelopController.getValue, id)
      return ok and type(v) == 'number'
    end
    local maskTool = ST.lastTool == 'masking' or ST.lastTool == 'gradient' or ST.lastTool == 'circularGradient' or ST.lastTool == 'localized'
    local found, untested, missing = 0, 0, {}
    for id in string.gmatch(a, '[^,]+') do
      local present = exists(id)
      if not present and string.sub(id, 1, 6) == 'local_' then present = exists(id .. '2012') end
      if present then
        found = found + 1
      elseif string.sub(id, 1, 6) == 'local_' and not maskTool then
        untested = untested + 1
      else
        missing[#missing + 1] = id
      end
    end
    send('check ' .. found .. ' ' .. untested .. ' ' .. (#missing > 0 and table.concat(missing, ',') or '-'))
  elseif cmd == 'curve-get' then
    curveGet(a)
  elseif cmd == 'curve-set' then
    curveSet(a, b)
  elseif cmd == 'presets' then
    beginPresets()
  elseif cmd == 'preset-preview' then
    previewPreset(tonumber(a))
  elseif cmd == 'preset-apply' then
    applyPreset(tonumber(a))
  elseif cmd == 'preset-name' then
    applyPresetNamed(string.match(line, '^%s*%S+%s+(.-)%s*$') or '')
  elseif cmd == 'preset-names' then
    LrTasks.startAsyncTask(function() send('presetnames\t' .. table.concat(allPresetNames(), '\t')) end)
  elseif cmd == 'preset-commit' then
    endPresets(true, tonumber(a))
  elseif cmd == 'preset-cancel' then
    endPresets(false)
  else
    send('error unknown-command ' .. cmd)
  end
end

-- Each socket relaunches itself (socket:reconnect()). NEVER close a
-- socket with close() from the loop: closing waits for the end of
-- the listening (up to 10 s) and freezes Lightroom's whole interface.
local function rebindOnLoss(socket, err)
  if ST.running and (err == nil or err == 'timeout' or err == 'closed') then
    pcall(function() socket:reconnect() end)
  end
end

local function start(plugin, reason)
  ST.running = false
  local myGeneration = (tonumber(P.generation) or 0) + 1
  P.generation = myGeneration
  ST.watched = {}
  P.lastError = nil
  P.appConnected = false
  setStatus('starting (' .. tostring(reason) .. ')')
  Trace.write('start ' .. tostring(reason) .. ', generation ' .. myGeneration)

  LrTasks.startAsyncTask(function()
    LrTasks.sleep(0.6) -- lets the old loop release the ports
    if P.generation ~= myGeneration then return end
    ST.running = true

    local ok, err = LrTasks.pcall(LrFunctionContext.callWithContext, 'SpeedToolbox', function(context)
      setStatus('ouverture du port ' .. COMMAND_PORT)
      local receiver = LrSocket.bind {
        functionContext = context,
        plugin = plugin,
        port = COMMAND_PORT,
        mode = 'receive',
        onConnected = function()
          P.appConnected = true
          Trace.write('app connected (commands)')
        end,
        onMessage = function(_, message)
          local ok, err = LrTasks.pcall(handle, message)
          if not ok then send('error ' .. tostring(err)) end
        end,
        onClosed = function(socket)
          P.appConnected = false
          Trace.write('app gone (commands)')
          rebindOnLoss(socket, nil)
        end,
        onError = function(socket, err)
          if err ~= 'timeout' then Trace.write('commands socket error: ' .. tostring(err)) end
          rebindOnLoss(socket, err)
        end,
      }
      Trace.write('port ' .. COMMAND_PORT .. ' open')

      setStatus('ouverture du port ' .. EVENT_PORT)
      ST.sender = LrSocket.bind {
        functionContext = context,
        plugin = plugin,
        port = EVENT_PORT,
        mode = 'send',
        onConnected = function()
          Trace.write('app connected (events)')
          ST.lastTool = nil
          send('module ' .. currentModule())
        end,
        onClosed = function(socket)
          Trace.write('app gone (events)')
          rebindOnLoss(socket, nil)
        end,
        onError = function(socket, err)
          if err ~= 'timeout' then Trace.write('events socket error: ' .. tostring(err)) end
          rebindOnLoss(socket, err)
        end,
      }
      Trace.write('port ' .. EVENT_PORT .. ' open')

      setStatus('settings observer')
      LrDevelopController.addAdjustmentChangeObserver(context, ST, function()
        for param in pairs(ST.watched) do pushValue(param) end
      end)

      setStatus('listening')
      Trace.write('server started')
      local lastModule = nil
      local lastBeat = 0
      while ST.running and P.generation == myGeneration do
        local now = os.time()
        if now - lastBeat >= 2 then
          lastBeat = now
          P.heartbeat = now
        end
        local m = currentModule()
        if m ~= lastModule then
          lastModule = m
          send('module ' .. m)
        end
        local tool = 'none'
        if m == 'develop' then
          local okt, t = LrTasks.pcall(LrDevelopController.getSelectedTool)
          if okt and type(t) == 'string' then tool = t end
        end
        if tool ~= ST.lastTool then
          ST.lastTool = tool
          send('tool ' .. tool)
        end
        LrTasks.sleep(0.25)
      end

      ST.sender = nil
      receiver:close()
      if P.generation == myGeneration then setStatus('stopped') end
      Trace.write('server stopped (generation ' .. myGeneration .. ')')
    end)
    if not ok then
      ST.running = false
      setStatus('failure: ' .. tostring(P.phase), tostring(err))
      Trace.write('error: ' .. tostring(err))
    end
  end)
end


local ok, err = pcall(start, _PLUGIN, 'Lightroom startup')
if not ok then
  P.lastError = tostring(err)
  Trace.write('Init.lua: error ' .. tostring(err))
end
