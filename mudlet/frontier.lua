-- Starfall Frontier soundpack for Mudlet (Mudlet 4.15 or newer, 5.1 or newer is best).
-- Game: adultlife.chrisduffley.com port 4000.
-- The game sends hidden lines like "#$#sp play ship/launch 80" or "#$#sp amb amb/lake 40".
-- This package hides them and plays the matching sound. It uses the same sounds and
-- soundmap.lua as the MUSHclient soundpack (GitHub jlvp1998/frontier-soundpack).
-- Sounds download by themselves the first time (and any missing sound is fetched when
-- the game asks for it). spupdate gets new and changed sounds.

FrontierSP = FrontierSP or {}
local SP = FrontierSP

SP.pkgversion = "2.9"
SP.pkgname = "FrontierSoundpack"
SP.pkgurl = "https://raw.githubusercontent.com/jlvp1998/frontier-soundpack/main/mudlet/FrontierSoundpack.mpackage"
SP.repo = "jlvp1998/frontier-soundpack"
SP.branch = "main"
SP.base = getMudletHomeDir():gsub("\\", "/")
SP.home = SP.base .. "/frontier"
SP.setfile = SP.base .. "/frontier_settings.lua"
SP.idxfile = SP.home .. "/.index.lua"
SP.remfile = SP.home .. "/.remote.lua"

SP.settings = {folder = "", mute = false, version = "", music = 50, firstdone = false, resume = false}
if io.exists(SP.setfile) then pcall(table.load, SP.setfile, SP.settings) end
if SP.settings.music == nil then SP.settings.music = 50 end

local function save() pcall(table.save, SP.setfile, SP.settings) end
-- Plain lines, no colours or symbols, so screen readers read them cleanly.
local function note(s) echo("\n" .. s .. "\n") end
local function clamp(v, lo, hi) return math.max(lo, math.min(hi, v)) end

-- Remove everything an older copy of this script made (when it is reloaded or upgraded).
function SP.cleanup()
  for _, t in ipairs(SP.trigs or {}) do killTrigger(t) end
  for _, a in ipairs(SP.aliases or {}) do killAlias(a) end
  for _, k in ipairs(SP.keys or {}) do killKey(k) end
  for _, h in ipairs(SP.handlers or {}) do killAnonymousEventHandler(h) end
  for _, t in ipairs(SP.timers or {}) do killTimer(t) end
  SP.trigs, SP.aliases, SP.keys, SP.handlers, SP.timers = {}, {}, {}, {}, {}
end
SP.cleanup()

local function trig(re, fn) table.insert(SP.trigs, tempRegexTrigger(re, fn)) end
local function alias(re, fn) table.insert(SP.aliases, tempAlias(re, fn)) end
local function handler(ev, fn) table.insert(SP.handlers, registerAnonymousEventHandler(ev, fn)) end

------------------------------------------------------------------
-- Sound files
------------------------------------------------------------------
-- Where the pack lives: your own folder (spfolder) or Mudlet's frontier folder.
function SP.dir()
  local f = SP.settings.folder
  if f and f ~= "" then return (f:gsub("\\", "/"):gsub("/+$", "")) end
  return SP.home
end

function SP.loadmap()
  spmap = {}
  local p = SP.dir() .. "/soundmap.lua"
  if io.exists(p) then pcall(dofile, p) end
  SP.map = spmap or {}
end

-- Files we have, from the last update: relative path -> git sha. And the list of every
-- sound on GitHub (lowercase path -> real path), so missing ones can be fetched.
SP.idx = {}
if io.exists(SP.idxfile) then pcall(table.load, SP.idxfile, SP.idx) end
SP.remote = nil
if io.exists(SP.remfile) then
  local r = {}
  if pcall(table.load, SP.remfile, r) and next(r) then SP.remote = r end
end
SP.loadmap()
math.randomseed(os.time())

local EXTS = {".ogg", ".wav", ".mp3"}

-- Possible files for a game sound, in order: the soundmap.lua file, the same name with
-- another file type, then sounds/<name>.ogg/.wav/.mp3. Paths are relative to the pack folder.
function SP.candidates(name)
  local list, seen = {}, {}
  local function add(p) if not seen[p] then seen[p] = true table.insert(list, p) end end
  local m = SP.map[name]
  if type(m) == "table" then m = m[math.random(#m)] end
  if type(m) == "string" then
    add("sounds/" .. m)
    local b = m:gsub("%.%w+$", "")
    for _, e in ipairs(EXTS) do add("sounds/" .. b .. e) end
  end
  for _, e in ipairs(EXTS) do add("sounds/" .. name .. e) end
  return list
end

-- The local file for a sound, or nil.
function SP.find(name)
  local d = SP.dir() .. "/"
  for _, rel in ipairs(SP.candidates(name)) do
    if io.exists(d .. rel) then return d .. rel end
  end
  return nil
end

------------------------------------------------------------------
-- Downloads (4 at a time). Files go to <name>.part first, then are renamed.
------------------------------------------------------------------
SP.dl = SP.dl or {}
SP.dl.queue = {}
SP.dl.active = {}
SP.dl.byrel = {}
SP.dl.max = 4

local function enc(p)
  return (p:gsub("[^%w%-%._~/]", function(c) return string.format("%%%02X", c:byte()) end))
end

local function mkdirs(path)
  local cur = ""
  for part in path:gmatch("[^/]+") do
    if cur == "" then
      cur = (path:sub(1, 1) == "/" and "/" or "") .. part
    else
      cur = cur .. "/" .. part
    end
    if not cur:match("^%a:$") then lfs.mkdir(cur) end
  end
end

local function norm(p) return (tostring(p or ""):gsub("\\", "/")) end

local function count(t) local n = 0 for _ in pairs(t) do n = n + 1 end return n end

-- Ask for a file: rel = path inside the pack (sounds/..., soundmap.lua), sha = git sha or nil,
-- ref = commit or branch to fetch from, front = true to get it before the rest, cb(ok) when done.
function SP.fetch(rel, sha, ref, front, cb)
  local job = SP.dl.byrel[rel]
  if job then
    if cb then table.insert(job.cbs, cb) end
    if front and not job.started then
      for i, j in ipairs(SP.dl.queue) do
        if j == job then table.remove(SP.dl.queue, i) break end
      end
      table.insert(SP.dl.queue, 1, job)
    end
    SP.pump()
    return
  end
  job = {rel = rel, sha = sha, cbs = {}, dest = SP.home .. "/" .. rel,
    url = "https://raw.githubusercontent.com/" .. SP.repo .. "/" .. (ref or SP.branch) .. "/" .. enc("worlds/frontier/" .. rel)}
  if cb then table.insert(job.cbs, cb) end
  SP.dl.byrel[rel] = job
  if front then table.insert(SP.dl.queue, 1, job) else table.insert(SP.dl.queue, job) end
  SP.pump()
end

function SP.pump()
  while count(SP.dl.active) < SP.dl.max and #SP.dl.queue > 0 do
    local job = table.remove(SP.dl.queue, 1)
    job.started = os.time()
    job.part = job.dest .. ".part"
    mkdirs(job.dest:match("^(.*)/[^/]+$"))
    SP.dl.active[job.part] = job
    downloadFile(job.part, job.url)
  end
end

-- Is the downloaded file really a sound (or the sound list), not an error page?
local function looksright(job)
  local f = io.open(job.part, "rb")
  if not f then return false end
  local head = f:read(8) or ""
  f:close()
  if job.rel:lower():find("%.lua$") then return head:find("^%-%-") or head:find("^spmap") end
  return head:find("^OggS") or head:find("^RIFF") or head:find("^ID3") or head:byte(1) == 255
end

local function finish(job, ok, err)
  SP.dl.active[job.part] = nil
  SP.dl.byrel[job.rel] = nil
  if ok and not looksright(job) then ok = false err = "not found" end
  if ok then
    os.remove(job.dest)
    if not os.rename(job.part, job.dest) then ok = false err = "could not save the file" end
  end
  if not ok then os.remove(job.part) end
  if ok and job.sha then SP.idx[job.rel] = job.sha end
  if job.bulk and SP.bulk then
    local b = SP.bulk
    b.done = b.done + 1
    if not ok then
      b.fails = b.fails + 1
      table.insert(b.failed, job.rel .. " (" .. tostring(err) .. ")")
    end
    if b.done % 250 == 0 and b.done < b.total then
      pcall(table.save, SP.idxfile, SP.idx)
      note("Soundpack: " .. b.done .. " of " .. b.total .. " sounds downloaded.")
    end
  end
  for _, cb in ipairs(job.cbs) do pcall(cb, ok) end
  SP.pump()
  if SP.bulk and SP.bulk.done >= SP.bulk.total then SP.bulkdone() end
end

handler("sysDownloadDone", function(_, file)
  local job = SP.dl.active[norm(file)]
  if job then finish(job, true) end
end)

handler("sysDownloadError", function(_, err, file)
  local job = SP.dl.active[norm(file)]
  if not job and file == nil and count(SP.dl.active) == 1 then
    local _, j = next(SP.dl.active)
    job = j
  end
  if job then finish(job, false, err) end
end)

-- A download that never answers counts as failed after 2 minutes.
table.insert(SP.timers, tempTimer(15, function()
  local now = os.time()
  for _, job in pairs(SP.dl.active) do
    if now - job.started > 120 then finish(job, false, "timed out") end
  end
end, true))

-- Get a sound file, downloading it if needed, then call cb(path) (or cb(nil)).
function SP.getsound(name, cb)
  local f = SP.find(name)
  if f then return cb(f) end
  if SP.settings.folder ~= "" then return cb(nil) end
  local list = {}
  for _, rel in ipairs(SP.candidates(name)) do
    if SP.remote then
      local real = SP.remote[rel:lower()]
      if real then table.insert(list, real) end
    else
      table.insert(list, rel)
    end
  end
  local i = 0
  local function try()
    i = i + 1
    local rel = list[i]
    if not rel then return cb(nil) end
    SP.fetch(rel, nil, SP.branch, true, function(ok)
      if ok then cb(SP.home .. "/" .. rel) else try() end
    end)
  end
  try()
end

------------------------------------------------------------------
-- Playing
------------------------------------------------------------------
local function play(file, vol, loops, key)
  playSoundFile({name = file, volume = clamp(vol or 100, 1, 100), loops = loops or 1, key = key, tag = "frontier"})
end

local function setvol(key, vol)
  if updateSounds then
    return pcall(updateSounds, {key = key, volume = clamp(vol, 1, 100)})
  end
  return false
end

local function splitvol(arg)
  local n, v = arg:match("^(.-)%s+(%d+)$")
  if n then return n, tonumber(v) end
  return arg, nil
end

SP.amb, SP.ambvol, SP.ambon = nil, 40, false
SP.loops = {}

-- Each background gets its own key (frontier_amb_N): on Mudlet 5.1.2 a new background
-- played with the same key as the one just stopped kept the old one going (Kevin Roberts 2026-12-24).
SP.ambkey = nil

function SP.stopamb()
  if SP.ambkey then stopSounds({key = SP.ambkey}) end
  stopSounds({key = "frontier_amb"})
  SP.ambkey = nil
  SP.ambon = false
end

function SP.startamb(name, vol)
  SP.stopamb()
  SP.amb, SP.ambvol = name, vol or SP.ambvol or 40
  if SP.settings.mute or name == "none" or name == "" or SP.ambvol <= 0 then return end
  SP.ambn = ((SP.ambn or 0) % 100000) + 1
  local k = "frontier_amb_" .. SP.ambn
  SP.getsound(name, function(f)
    if f and SP.amb == name and not SP.ambon and not SP.settings.mute then
      if SP.ambkey then stopSounds({key = SP.ambkey}) end
      play(f, SP.ambvol, -1, k)
      SP.ambkey = k
      SP.ambon = true
    end
  end)
end

local function loopkey(id) return "frontier_loop_" .. id end

function SP.startloop(id, name, vol)
  stopSounds({key = loopkey(id)})
  local l = {name = name, vol = vol or 100, on = false}
  SP.loops[id] = l
  if SP.settings.mute or l.vol <= 0 then return end
  SP.getsound(name, function(f)
    if f and SP.loops[id] == l and not l.on and not SP.settings.mute then
      play(f, l.vol, -1, loopkey(id))
      l.on = true
    end
  end)
end

function SP.stoploops(forget)
  for id, l in pairs(SP.loops) do
    stopSounds({key = loopkey(id)})
    l.on = false
  end
  if forget then SP.loops = {} end
end

-- Ship and vehicle stereo (#$#sp stereo <radio page link> | stop, Raznicof 2026-12-28).
-- Starfall Mudlet 1.0.4+ has sfStereoPlay/sfStereoStop built in: radio stations and song files
-- play there. Starfall Mudlet 1.0.5+ also has sfStereoPage: YouTube, SoundCloud and playlists
-- play in its small web player window (the game's own player page).
local function urldecode(s)
  return (s:gsub("%+", " "):gsub("%%(%x%x)", function(h) return string.char(tonumber(h, 16)) end))
end

function SP.stereoplay()
  if not sfStereoPlay and not sfStereoPage then return end
  local l = SP.stereolink
  if not l or SP.settings.mute then
    if sfStereoStop then sfStereoStop() end
    return
  end
  local q = {}
  for k, v in (l:match("%?(.*)$") or ""):gmatch("([^&=]+)=([^&]*)") do q[k] = urldecode(v) end
  local vol = tonumber(q.v) or SP.settings.music or 60
  local src = q.url or q.file
  if src and src:find("^https?://") and sfStereoPlay then
    -- sfStereoPlay stops the web player itself (1.0.5+); 1.0.4 has only this one
    if not sfStereoPage and sfStereoStop then sfStereoStop() end
    pcall(sfStereoPlay, src, vol, q.file and tonumber(q.t) or 0)
  elseif sfStereoPage and (q.yt or q.ids or q.sc or q.list) then
    local ok, res, err = pcall(sfStereoPage, l, vol)
    if ok and not res and err and SP.stereowarned ~= err then
      SP.stereowarned = err
      note(err)
    end
  elseif sfStereoStop then
    sfStereoStop()
  end
end

function SP.stereo(arg)
  arg = (arg or ""):match("^%s*(.-)%s*$")
  if arg:find("^https://adultlife%.chrisduffley%.com/starfallfrontier/radio/") then
    SP.stereolink = arg
  else
    SP.stereolink = nil
  end
  SP.stereoplay()
end

-- One hidden sound line from the game.
function SP.tag(kind, arg)
  arg = arg or ""
  if kind == "play" then
    if SP.settings.mute then return end
    local n, v = splitvol(arg)
    if v == 0 then return end
    local asked = os.time()
    SP.getsound(n, function(f)
      -- a sound that took too long to download is skipped this time (it's there next time)
      -- Each one-shot sound gets its own key: Mudlet's stopSounds({key = "frontier_amb"}) also stops
      -- every sound that has NO key, so a background change right after a sound (ship power up/down)
      -- cut it off at once (Kevin Roberts 2026-12-24).
      SP.fxn = ((SP.fxn or 0) % 100000) + 1
      if f and os.time() - asked <= 4 and not SP.settings.mute then play(f, v or 100, 1, "frontier_fx_" .. SP.fxn) end
    end)
  elseif kind == "amb" then
    local n, v = splitvol(arg)
    if n ~= SP.amb then
      SP.startamb(n, v)
    elseif v and v ~= SP.ambvol then
      -- same background, new volume: change it without restarting when Mudlet can
      SP.ambvol = v
      if v <= 0 then SP.stopamb()
      elseif not (SP.ambon and SP.ambkey and setvol(SP.ambkey, v)) then SP.startamb(n, v) end
    elseif not SP.ambon then
      SP.startamb(n, v)
    end
  elseif kind == "loop" then
    -- "#$#sp loop <id> <name> <vol>": a looping sound besides the background, like a siren or a song.
    local id, rest = arg:match("^(%S+)%s+(.+)$")
    if not id then return end
    local n, v = splitvol(rest)
    SP.startloop(id, n, v)
  elseif kind == "loopvol" then
    -- "#$#sp loopvol <id> <vol>": change a playing loop's volume without restarting it.
    local id, v = arg:match("^(%S+)%s+(%d+)")
    local l = id and SP.loops[id]
    if not l then return end
    v = tonumber(v)
    l.vol = v
    if v <= 0 then
      stopSounds({key = loopkey(id)})
      l.on = false
    elseif not (l.on and setvol(loopkey(id), v)) then
      SP.startloop(id, l.name, v)
    end
  elseif kind == "stoploop" then
    local id = arg:match("^(%S+)")
    if id then
      stopSounds({key = loopkey(id)})
      SP.loops[id] = nil
    end
  elseif kind == "ping" then
    -- the lag command: answer straight away so the game can time it
    send("soundpack pong " .. arg, false)
  elseif kind == "stereo" then
    SP.stereo(arg)
  elseif kind == "hello" then
    SP.amb = nil
  elseif kind == "reload" then
    -- new sounds were added: get the new sound list (the sounds come when they're needed)
    SP.reloadmap(true)
  elseif kind == "input" then
    -- the game is waiting for an answer (a menu, a yes or no, a prompt): Enter on an empty line must go as it is
    SP.waiting = (arg == "on")
  elseif kind == "musicvol" then
    local n = tonumber(arg)
    if n then
      SP.settings.music = clamp(n, 0, 100)
      save()
    end
  end
  -- "ui" and "art" are for the web client; nothing to do here.
end

-- Get soundmap.lua again (from GitHub unless you use your own folder) and read it.
function SP.reloadmap(quiet)
  if SP.settings.folder ~= "" then
    SP.loadmap()
    if not quiet then note("Sound list reloaded.") end
    return
  end
  SP.fetch("soundmap.lua", nil, SP.branch, true, function(ok)
    SP.loadmap()
    if not quiet then note(ok and "Sound list reloaded." or "Couldn't get the new sound list. Using the one you have.") end
  end)
end

------------------------------------------------------------------
-- Game lines
------------------------------------------------------------------
-- Hide every out-of-band line (#$#sp sounds, #$#mcp and others) and play the sounds.
trig([[^#\$#]], function()
  local line = line or getCurrentLine()
  deleteLine()
  local kind, arg = line:match("^#%$#sp (%w+) ?(.*)$")
  if kind then SP.tag(kind, arg) end
end)
trig([[^Soundpack is on\.$]], function() deleteLine() end)

-- After logging in: turn the game's sounds on and say which soundpack this is.
trig([[^(Welcome to the game .+!|Last connected .+|\*\*\* (Connected|Reconnected|Redirecting connection to new port) \*\*\*)$]], function()
  stopSounds({key = "frontier_intro", fadeaway = true, fadeout = 2000})
  -- Sent again when you pick a character after the account login (the game starts each
  -- character with sounds off), but not twice within a few seconds.
  local l = line or getCurrentLine() or ""
  local welcome = l:find("^Welcome to the game ") ~= nil
  if SP.sent and not welcome and SP.senttime and os.time() - SP.senttime < 5 then return end
  if welcome and SP.welcometime and os.time() - SP.welcometime < 2 then return end
  if welcome then SP.welcometime = os.time() end
  SP.sent = true
  SP.senttime = os.time()
  send("soundpack on", false)
  tempTimer(2, function() SP.sendversion() end)
end)

function SP.sendversion()
  if not SP.sent then return end
  local v = SP.settings.version
  if v == nil or v == "" then v = "none" end
  send("soundpack version " .. v .. " mudlet", false)
end

-- Links: the last 10 web links the game showed. They are also made clickable.
SP.linklist = SP.linklist or {}
trig([[(?i)(https?://|www\.)[^\s<>"]+]], function()
  local line = getCurrentLine()
  local found = {}
  for u in string.gmatch(line, "[hH][tT][tT][pP][sS]?://[^%s<>\"]+") do
    table.insert(found, {(u:gsub("[%.,;:!%?%)%]]+$", ""))})
  end
  if #found == 0 then
    for u in string.gmatch(line, "[wW][wW][wW]%.[^%s<>\"]+") do
      local s = (u:gsub("[%.,;:!%?%)%]]+$", ""))
      table.insert(found, {s, "https://" .. s})
    end
  end
  for _, f in ipairs(found) do
    local shown, url = f[1], f[2] or f[1]
    table.insert(SP.linklist, 1, url)
    local s = line:find(shown, 1, true)
    if s and selectSection(s - 1, #shown) then
      pcall(setLink, function() openUrl(url) end, "Open " .. url)
      deselect()
      resetFormat()
    end
  end
  while #SP.linklist > 10 do table.remove(SP.linklist) end
end)

------------------------------------------------------------------
-- Connecting
------------------------------------------------------------------
function SP.intro()
  if SP.settings.mute or SP.settings.music <= 0 then return end
  SP.getsound("music/intromusic/defaultintro", function(f)
    if f and not SP.sent then play(f, SP.settings.music, 1, "frontier_intro") end
  end)
end

handler("sysConnectionEvent", function()
  SP.sent = false
  SP.amb = nil
  SP.intro()
  tempTimer(8, function() SP.check(true) end)
end)

handler("sysDisconnectionEvent", function()
  SP.sent = false
  SP.waiting = false
  SP.stopamb()
  SP.stoploops(true)
  SP.amb = nil
  stopSounds({key = "frontier_intro"})
  SP.stereolink = nil
  if sfStereoStop then sfStereoStop() end
end)

-- Auto retyping (Justin 2026-12-31, like OpenMud and the other clients, on by default):
-- pressing Enter on an empty command line sends the last command again.
-- autotype turns it off or on.
if SP.settings.autotype == nil then SP.settings.autotype = true end
SP.lasttyped = SP.lasttyped or ""
handler("sysDataSendRequest", function(_, cmd)
  cmd = cmd or ""
  if cmd:match("^%s*$") then
    if SP.settings.autotype and SP.lasttyped ~= "" and not SP.waiting then
      denyCurrentSend()
      send(SP.lasttyped)
    end
  else
    if not SP.waiting then SP.lasttyped = cmd end
  end
  SP.waiting = false
end)

alias([[^autotype(?: (on|off))?$]], function()
  local w = matches[2]
  if w == "on" then SP.settings.autotype = true
  elseif w == "off" then SP.settings.autotype = false
  else SP.settings.autotype = not SP.settings.autotype end
  save()
  note(SP.settings.autotype and "Auto retyping is on. Enter on an empty line sends your last command again." or "Auto retyping is off.")
end)

-- Uninstalling: remove the triggers, keys and sounds.
handler("sysUninstallPackage", function(_, pkg)
  if pkg ~= SP.pkgname then return end
  stopSounds({tag = "frontier"})
  SP.cleanup()
end)

------------------------------------------------------------------
-- Keys (like the MUSHclient soundpack)
------------------------------------------------------------------
local MK = (mudlet and mudlet.keymodifier) or {}
local NONE, SHIFT, CTRL, ALT, PAD = MK.None or 0, MK.Shift or 0x02000000, MK.Control or 0x04000000, MK.Alt or 0x08000000, MK.Keypad or 0x20000000
local FK = function(n) return 0x0100002F + n end  -- Qt key code for F1..F12
local CH = function(c) return string.byte(c:upper()) end

local keylist = {
  {NONE, FK(2), "spsettings"}, {NONE, FK(4), "spsettings master"}, {NONE, FK(5), "spsettings general"},
  {NONE, FK(6), "spsettings ambience"}, {NONE, FK(7), "spsettings comms"},
  {SHIFT, FK(5), "spsettings combat"}, {SHIFT, FK(6), "spsettings ship"}, {SHIFT, FK(7), "spsettings movement"},
  {SHIFT, FK(8), "spsettings vehicles"}, {ALT, FK(6), "spsettings activities"},
  {CTRL, FK(7), "spsettings socials"}, {CTRL, FK(8), "spsettings menus"},
  {CTRL, FK(12), function() SP.togglemute() end},
  -- manual piloting: the number pad (Num Lock on or off), or Alt with the top-row numbers
  {PAD, CH("+"), "mpilot +"}, {PAD, CH("-"), "mpilot -"},
  {ALT, CH("="), "mpilot +"}, {ALT, CH("-"), "mpilot -"},
  -- walking and positions
  {ALT, CH("u"), "northwest"}, {ALT, CH("i"), "north"}, {ALT, CH("o"), "northeast"},
  {ALT, CH("j"), "west"}, {ALT, CH("k"), "look"}, {ALT, CH("l"), "east"},
  {ALT, CH("m"), "southwest"}, {ALT, CH(","), "south"}, {ALT, CH("."), "southeast"},
  {ALT, CH("r"), "up"}, {ALT, CH("f"), "down"}, {ALT, CH("["), "in"}, {ALT, CH("]"), "out"},
  {ALT, CH("e"), "stand"}, {ALT, CH("d"), "sit"}, {ALT, CH("x"), "sleep"},
}
-- Number pad keys with Num Lock off: End Down PageDown Left Clear Right Home Up PageUp.
local padoff = {0x01000011, 0x01000015, 0x01000017, 0x01000012, 0x0100000B, 0x01000014, 0x01000010, 0x01000013, 0x01000016}
-- On a Mac, Qt marks the arrow keys as keypad keys and Macs have no Num Lock,
-- so the Num Lock off keys would catch the arrows. Skip them there.
local okos, osname = pcall(getOS)
local onmac = okos and type(osname) == "string" and (osname == "mac" or osname == "macos" or osname:find("mac") ~= nil)
for n = 1, 9 do
  table.insert(keylist, {PAD, CH(tostring(n)), "mpilot " .. n})
  if not onmac then table.insert(keylist, {PAD, padoff[n], "mpilot " .. n}) end
  table.insert(keylist, {ALT, CH(tostring(n)), "mpilot " .. n})
end
for _, k in ipairs(keylist) do
  local what = k[3]
  local fn = type(what) == "function" and what or function() send(what) end
  local ok, id = pcall(tempKey, k[1], k[2], fn)
  if ok and id then table.insert(SP.keys, id) end
end

------------------------------------------------------------------
-- Commands
------------------------------------------------------------------
function SP.togglemute()
  SP.settings.mute = not SP.settings.mute
  save()
  if SP.settings.mute then
    SP.stopamb()
    SP.stoploops(false)
    stopSounds({tag = "frontier"})
    if sfStereoStop then sfStereoStop() end
    note("Sounds muted.")
  else
    if SP.amb then SP.startamb(SP.amb, SP.ambvol) end
    for id, l in pairs(SP.loops) do SP.startloop(id, l.name, l.vol) end
    SP.stereoplay()
    note("Sounds on.")
  end
end

alias([[^sphelp$]], function()
  note("Starfall Frontier soundpack commands:")
  echo("F2 or spsettings: sound settings menu, a volume for each kind of sound.\n")
  echo("F4 master, F5 general, F6 ambience, F7 radio and phone.\n")
  echo("Shift F5 combat, Shift F6 ship, Shift F7 ship movement, Shift F8 vehicles.\n")
  echo("Alt F6 jobs, Control F7 says and socials, Control F8 menu sounds.\n")
  echo("Control F12 or spmute: all sounds off or on.\n")
  echo("Number pad, or Alt with 1 to 9, equals and minus: manual piloting.\n")
  echo("Alt U I O J L M comma period: walk. Alt K look. Alt R up, Alt F down, Alt left and right bracket in and out.\n")
  echo("Alt E stand, Alt D sit, Alt X sleep.\n")
  echo("spvol and a number: master volume. ambvol and a number: background volume.\n")
  echo("spcheck: see if there's an update. spupdate: get new sounds and the newest soundpack.\n")
  echo("spcancel: stop a download. spstatus: what the soundpack has.\n")
  echo("spfolder and a path: use a soundpack folder you already have.\n")
  echo("autotype: Enter on an empty line sends your last command again, on or off. It starts on.\n")
  echo("links: the last 10 web links. openlink and a number: open one in your browser.\n")
end)

alias([[^links$]], function()
  if #SP.linklist == 0 then note("No links yet. When the game shows a web link, it's kept here.") return end
  note("Your last links. openlink and a number opens one, openlink alone opens the newest.")
  for i, u in ipairs(SP.linklist) do echo(i .. ". " .. u .. "\n") end
end)

alias([[^openlink(?: (\d+))?$]], function()
  local n = tonumber(matches[2] or "") or 1
  local u = SP.linklist[n]
  if not u then note("There's no link number " .. n .. ". Type links to see them.") return end
  note("Opening " .. u .. " in your web browser.")
  openUrl(u)
end)

alias([[^spvol (\d+)$]], function() send("spsettings master " .. matches[2]) end)
alias([[^ambvol (\d+)$]], function() send("spsettings ambience " .. matches[2]) end)
alias([[^spmute$]], function() SP.togglemute() end)
alias([[^spreload$]], function() SP.reloadmap(false) end)
alias([[^spcheck$]], function() SP.check(false) end)
alias([[^spupdate$]], function() SP.update() end)

alias([[^spcancel$]], function()
  if not SP.bulk then note("Nothing is downloading.") return end
  local left = 0
  for i = #SP.dl.queue, 1, -1 do
    local j = SP.dl.queue[i]
    if j.bulk then
      table.remove(SP.dl.queue, i)
      SP.dl.byrel[j.rel] = nil
      left = left + 1
    end
  end
  pcall(table.save, SP.idxfile, SP.idx)
  SP.bulk = nil
  note("Download stopped. " .. left .. " sounds were left. Type spupdate to go on later.")
end)

alias([[^spstatus$]], function()
  note("Soundpack for Mudlet, version " .. SP.pkgversion .. ".")
  echo("Sounds folder: " .. SP.dir() .. "\n")
  echo("Sound files you have: " .. count(SP.idx) .. ".\n")
  if SP.bulk then echo("Downloading: " .. SP.bulk.done .. " of " .. SP.bulk.total .. " done.\n") end
  echo("Sounds are " .. (SP.settings.mute and "muted" or "on") .. ". Intro music volume " .. SP.settings.music .. ".\n")
end)

alias([[^spfolder ?(.*)$]], function()
  local p = matches[2]
  if p == "" then
    note("Sounds come from " .. SP.dir() .. ". Type spfolder and a path to use another folder, or spfolder default.")
    return
  end
  if p == "default" then p = "" end
  SP.settings.folder = p
  save()
  SP.loadmap()
  note("Sounds now come from " .. SP.dir() .. (io.exists(SP.dir() .. "/soundmap.lua") and "." or ". There's no soundmap.lua there."))
  SP.amb = nil
  SP.turnon()
end)

------------------------------------------------------------------
-- Updates from GitHub: the sounds and soundmap.lua (only what changed), and this package.
------------------------------------------------------------------
local function gethttp(url, fn)
  local h1, h2
  h1 = registerAnonymousEventHandler("sysGetHttpDone", function(_, u, body)
    if u ~= url then return end
    killAnonymousEventHandler(h1) killAnonymousEventHandler(h2)
    fn(body)
  end)
  h2 = registerAnonymousEventHandler("sysGetHttpError", function(_, e, u)
    if u ~= url then return end
    killAnonymousEventHandler(h1) killAnonymousEventHandler(h2)
    fn(nil, e)
  end)
  getHTTP(url, {["User-Agent"] = "StarfallFrontierSoundpack"})
end

function SP.latest(fn)
  gethttp("https://api.github.com/repos/" .. SP.repo .. "/commits/" .. SP.branch, function(body)
    if not body then return fn(nil) end
    local ok, t = pcall(yajl.to_value, body)
    if not ok or type(t) ~= "table" or not t.sha then return fn(nil) end
    local msg = (t.commit and t.commit.message or ""):gsub("\n.*", ""):gsub("%s+$", "")
    fn(t.sha, msg)
  end)
end

-- Newest package version number (mudlet/version.txt on GitHub).
function SP.pkglatest(fn)
  gethttp("https://raw.githubusercontent.com/" .. SP.repo .. "/" .. SP.branch .. "/mudlet/version.txt", function(body)
    fn(body and body:match("^%s*([%d%.]+)") or nil)
  end)
end

local function newer(a, b)
  -- is version a newer than version b?
  local x, y = {}, {}
  for n in tostring(a):gmatch("%d+") do table.insert(x, tonumber(n)) end
  for n in tostring(b):gmatch("%d+") do table.insert(y, tonumber(n)) end
  for i = 1, math.max(#x, #y) do
    local p, q = x[i] or 0, y[i] or 0
    if p ~= q then return p > q end
  end
  return false
end

function SP.check(quiet)
  if not quiet then note("Checking for a soundpack update...") end
  SP.pkglatest(function(pv)
    SP.latest(function(sha, msg)
      if not sha then
        if not quiet then note("Couldn't reach GitHub to check for updates.") end
        return
      end
      local pkg = pv and newer(pv, SP.pkgversion)
      if pkg or (SP.settings.folder == "" and sha ~= SP.settings.version) then
        local s = SP.find("general/notify")
        if s and not SP.settings.mute then play(s, 100, 1) end
        note("A Starfall Frontier soundpack update is ready" .. ((msg and msg ~= "") and (": " .. msg) or "") .. ". Type spupdate to get it.")
      elseif not quiet then
        note("Your soundpack is up to date.")
      end
    end)
  end)
end

-- Reinstall this package from GitHub. The new copy then goes on with the sound update.
function SP.upgrade()
  note("Installing the newest soundpack for Mudlet...")
  SP.settings.resume = true
  save()
  stopSounds({tag = "frontier"})
  local url = SP.pkgurl
  tempTimer(0.5, function()
    uninstallPackage(SP.pkgname)
    installPackage(url)
  end)
end

function SP.update()
  if SP.bulk then return note("The update is already running. Type spstatus to see how far it is.") end
  if SP.settings.folder ~= "" then
    return note("You're using your own soundpack folder, " .. SP.dir() .. ". Update it with that soundpack, or type spfolder default to let this one download its own sounds.")
  end
  note("Checking GitHub for new sounds...")
  SP.pkglatest(function(pv)
    if pv and newer(pv, SP.pkgversion) and SP.settings.upgradedto ~= pv then
      SP.settings.upgradedto = pv
      return SP.upgrade()
    end
    SP.settings.resume = false
    save()
    SP.sounds()
  end)
end

function SP.sounds()
  SP.bulk = {total = math.huge, done = 0, fails = 0, failed = {}}
  SP.latest(function(sha)
    if not sha then SP.bulk = nil return note("Couldn't reach GitHub. Try spupdate again later.") end
    gethttp("https://api.github.com/repos/" .. SP.repo .. "/git/trees/" .. sha .. "?recursive=1", function(body)
      local ok, t = pcall(yajl.to_value, body or "")
      if not ok or type(t) ~= "table" or not t.tree then SP.bulk = nil return note("Couldn't read the file list from GitHub. Try spupdate again later.") end
      local want, remote = {}, {}
      for _, e in ipairs(t.tree) do
        local p = e.path
        local lp = p:lower()
        if e.type == "blob" and ((p:find("^worlds/frontier/sounds/") and (lp:find("%.ogg$") or lp:find("%.wav$") or lp:find("%.mp3$"))) or p == "worlds/frontier/soundmap.lua") then
          local rel = p:gsub("^worlds/frontier/", "")
          remote[rel:lower()] = rel
          if SP.idx[rel] ~= e.sha or not io.exists(SP.home .. "/" .. rel) then
            table.insert(want, {rel = rel, sha = e.sha})
          end
        end
      end
      SP.remote = remote
      mkdirs(SP.home)
      pcall(table.save, SP.remfile, remote)
      SP.bulk.sha = sha
      SP.bulk.total = #want
      if #want == 0 then return SP.bulkdone() end
      if SP.settings.firstdone then
        note("Downloading " .. #want .. " new or changed sound files.")
      else
        note("Downloading " .. #want .. " sound files. You can keep playing; this takes a while the first time. Type spstatus to see how far it is.")
      end
      for _, w in ipairs(want) do
        SP.fetch(w.rel, w.sha, sha, w.rel == "soundmap.lua", nil)
        local j = SP.dl.byrel[w.rel]
        if j then j.bulk = true j.sha = w.sha end
      end
    end)
  end)
end

function SP.bulkdone()
  local b = SP.bulk
  if not b then return end
  SP.bulk = nil
  pcall(table.save, SP.idxfile, SP.idx)
  if b.fails == 0 then
    SP.settings.version = b.sha
    SP.settings.firstdone = true
  end
  save()
  SP.loadmap()
  SP.sendversion()
  if SP.amb and not SP.ambon then SP.startamb(SP.amb, SP.ambvol) end
  if b.total == 0 then
    note("Your sounds are up to date.")
  elseif b.fails == 0 then
    note("Soundpack update finished: " .. b.total .. " files.")
    local s = SP.find("general/notify")
    if s and not SP.settings.mute then play(s, 100, 1) end
  else
    note("Soundpack update finished, but " .. b.fails .. " of " .. b.total .. " files failed. Type spupdate again to retry them.")
    for i = 1, math.min(#b.failed, 10) do echo("Failed: " .. b.failed[i] .. "\n") end
  end
end

-- Installed (or reloaded) while already logged in: turn the game's sounds on now.
function SP.turnon()
  local ok, host, port, connected = pcall(getConnectionInfo)
  if ok and connected then
    SP.sent = true
    send("soundpack on", false)
    tempTimer(2, function() SP.sendversion() end)
  end
end
table.insert(SP.timers, tempTimer(1, function() SP.turnon() end))

if SP.settings.resume then
  SP.settings.resume = false
  save()
  note("Starfall Frontier soundpack for Mudlet " .. SP.pkgversion .. " installed. Getting new sounds now.")
  table.insert(SP.timers, tempTimer(3, function() SP.update() end))
elseif SP.settings.folder == "" and not SP.settings.firstdone then
  note("Welcome to the Starfall Frontier soundpack. The sounds are downloading now; the first time takes a while, and you can play meanwhile. Type sphelp for the commands.")
  table.insert(SP.timers, tempTimer(3, function() SP.update() end))
else
  note("Starfall Frontier soundpack loaded. Type sphelp for its commands.")
end
