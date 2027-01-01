-- Frontier MOO soundpack for MUSHclient.
-- The game sends hidden lines like "#$#sp play ship/launch" or "#$#sp amb amb/lake".
-- This script hides them and plays the matching sound from the sounds folder.
-- Needs the LuaAudio plugin (LuaAudio.xml), which this bundle loads for every world.

-- The LuaAudio plugin can load AFTER this one, so we look for it each time we need it.
PPI = require("ppi")
AUDIO_ID = "aedf0cb0be5bf045860d54b7"
ppi = nil

local function audio()
  if not ppi then ppi = PPI.Load(AUDIO_ID) end
  return ppi
end

-- MUSHclient calls this when plugins are added or reloaded.
function OnPluginListChanged()
  ppi = PPI.Load(AUDIO_ID)
end

-- MUSHclient's Tip of the Day stays off (the bundle has no tips file).
-- Tip_StartUp 1 means "don't show tips at startup" (TipDlg.cpp stores !m_bStartup).
pcall(function()
  local db = sqlite3.open(GetInfo(82))
  if db then
    db:exec("DELETE FROM control WHERE name = 'Tip_StartUp'")
    db:exec("INSERT INTO control (name, value) VALUES ('Tip_StartUp', 1)")
    db:close()
  end
end)

local function snd_play(file, loop, pan, vol)
  local a = audio()
  if not a then return nil end
  local ok, id = pcall(a.play, file, loop, pan, vol)
  if ok then return id end
  return nil
end

local function snd_stop(id)
  local a = audio()
  if a and id then pcall(a.stop, id) end
end

local function snd_fade(id, ms)
  local a = audio()
  if a and id then
    if not pcall(a.fadeout, id, ms) then pcall(a.stop, id) end
  end
end

local function getnum(name, default)
  local v = tonumber(GetVariable(name) or "")
  if v == nil then return default end
  return v
end

sp_vol = getnum("sp_vol", 100)      -- sound effects volume, 0 to 100
sp_ambvol = getnum("sp_ambvol", 40) -- background (ambience) volume, 0 to 100
sp_mute = getnum("sp_mute", 0)      -- 1 = all sounds off
sp_music = getnum("sp_music", 50)   -- intro music volume, 0 to 100 (set from the game's F2 menu: Music)
amb_id = nil
amb_name = nil
sp_shots = {}                       -- one-shot sounds that may still be playing (stopped by spmute)

local function packdir()
  return string.gsub(GetInfo(56), "[\\/]+$", "") .. "\\worlds\\frontier\\"
end

local function sounddir()
  return packdir() .. "sounds\\"
end

local function exists(p)
  local f = io.open(p, "rb")
  if f then f:close() return true end
  return false
end

-- Load the sound map (soundmap.lua next to this file).
spmap = {}
pcall(dofile, packdir() .. "soundmap.lua")
math.randomseed(os.time())

-- Finds the file for a game sound: first from soundmap.lua, then sounds\group\name.ogg/.wav/.mp3.
-- Returns nil if there's no file, so that sound just stays quiet.
local function findsound(name)
  local m = spmap[name]
  if type(m) == "table" then m = m[math.random(#m)] end
  if type(m) == "string" then
    local p = sounddir() .. m:gsub("/", "\\")
    if exists(p) then return p end
    -- same name with another file type (.ogg, .wav or .mp3)
    local b = p:gsub("%.%w+$", "")
    for _, ext in ipairs({".ogg", ".wav", ".mp3"}) do
      if exists(b .. ext) then return b .. ext end
    end
  end
  local base = sounddir() .. name:gsub("/", "\\")
  for _, ext in ipairs({".ogg", ".wav", ".mp3"}) do
    if exists(base .. ext) then return base .. ext end
  end
  return nil
end

local function stopamb()
  if amb_id then
    snd_stop(amb_id)
  end
  amb_id = nil
end

amb_vol = nil

local function startamb(name, vol)
  stopamb()
  amb_name = name
  amb_vol = vol or sp_ambvol
  if sp_mute == 1 or name == "none" then return end
  local f = findsound(name)
  if f then
    amb_id = snd_play(f, 1, 0, amb_vol)
  end
end

-- The game adds your volume (0-100) at the end of each tag: "ship/launch 80".
-- You set the volumes in the game's sound settings (F2, or type spsettings).
local function splitvol(arg)
  local n, v = arg:match("^(.-)%s+(%d+)$")
  if n then return n, tonumber(v) end
  return arg, nil
end

-- Trigger: ^#\$#sp (\w+) ?(.*)$
function sp_tag(name, line, wc)
  local kind, arg = wc[1], wc[2]
  if kind == "play" then
    if sp_mute == 1 then return end
    local n, v = splitvol(arg)
    local f = findsound(n)
    if f then
      -- kept so spmute / Control+F12 also stops a sound that's still playing, like the rift sound (Raznicof)
      local h = snd_play(f, 0, 0, v or sp_vol)
      if h then
        table.insert(sp_shots, h)
        if #sp_shots > 40 then table.remove(sp_shots, 1) end
      end
    end
  elseif kind == "amb" then
    local n, v = splitvol(arg)
    if n ~= amb_name then
      startamb(n, v)
    elseif v and v ~= amb_vol then
      -- same background, new volume: change it without restarting
      amb_vol = v
      local a = audio()
      if not (amb_id and a and pcall(a.setVol, v, amb_id)) then startamb(n, v) end
    end
  elseif kind == "loop" then
    -- "#$#sp loop <id> <name> <vol>": a looping sound besides the background, like a siren.
    local id, rest = arg:match("^(%S+)%s+(.+)$")
    if not id then return end
    local n, v = splitvol(rest)
    if sp_loops[id] then snd_stop(sp_loops[id]) end
    sp_loops[id] = nil
    if sp_mute == 1 then return end
    local f = findsound(n)
    if f then sp_loops[id] = snd_play(f, 1, 0, v or sp_vol) end
  elseif kind == "loopvol" then
    -- "#$#sp loopvol <id> <vol>": change a playing loop's volume without restarting it (the songs, when you change the music volume).
    local id, v = arg:match("^(%S+)%s+(%d+)")
    local a = audio()
    if id and v and sp_loops[id] and a then pcall(a.setVol, tonumber(v), sp_loops[id]) end
  elseif kind == "stoploop" then
    -- "#$#sp stoploop <id>": stop it right away.
    local id = arg:match("^(%S+)")
    if id and sp_loops[id] then snd_stop(sp_loops[id]) end
    if id then sp_loops[id] = nil end
  elseif kind == "stereo" then
    -- "#$#sp stereo <player page link>" / "#$#sp stereo stop": the ship and vehicle stereo (Raznicof 2026-12-27).
    if arg == "stop" or arg == "" then
      sp_stereo("stop")
    elseif sp_mute ~= 1 then
      sp_stereo(arg)
    end
  elseif kind == "ping" then
    -- "#$#sp ping <token>": the lag command; answer straight away so the game can time it.
    SendNoEcho("soundpack pong " .. (arg or ""))
  elseif kind == "hello" then
    amb_name = nil
  elseif kind == "reload" then
    -- "#$#sp reload": new sounds were added; read soundmap.lua again (no restart needed).
    sp_reloadmap(true)
  elseif kind == "musicvol" then
    -- "#$#sp musicvol <0-100>": the music volume from the F2 menu, saved for the intro music.
    local n = tonumber(arg or "")
    if n then
      sp_music = math.max(0, math.min(100, n))
      SetVariable("sp_music", tostring(sp_music))
      SaveState()
    end
  end
end

-- The stereo plays in stereo\sfstereo.exe, a small window that never takes the keyboard.
-- Only links to the game's own player page are sent to it.
sp_stereo_on = false
function sp_stereo(what)
  local dir = string.gsub(GetInfo(56), "[\\/]+$", "") .. "\\stereo\\"
  local exe = dir .. "sfstereo.exe"
  if not exists(exe) then
    if what ~= "stop" and what ~= "quit" then Note("The stereo needs a soundpack update. Type spupdate.") end
    return
  end
  if what == "stop" or what == "quit" then
    if not sp_stereo_on then return end
    sp_stereo_on = false
    utils.shellexecute(exe, what, dir, "open", 0)
    return
  end
  if not what:match("^https://adultlife%.chrisduffley%.com/starfallfrontier/radio/") then return end
  sp_stereo_on = true
  os.remove(dir .. "missing.txt")
  utils.shellexecute(exe, '"' .. what .. '"', dir, "open", 0)
  DoAfterSpecial(8, "sp_stereocheck()", sendto.script)
end

function sp_stereocheck()
  local dir = string.gsub(GetInfo(56), "[\\/]+$", "") .. "\\stereo\\"
  if exists(dir .. "missing.txt") then
    os.remove(dir .. "missing.txt")
    Note("The stereo needs the Microsoft Edge WebView2 Runtime. You can get it free from Microsoft.")
  end
end

-- Re-read soundmap.lua so newly added sounds work without restarting MUSHclient.
function sp_reloadmap(quiet)
  spmap = {}
  pcall(dofile, packdir() .. "soundmap.lua")
  if not quiet then Note("Starfall Frontier sound list reloaded.") end
end

-- Alias: spreload
function sp_reload(name, line, wc)
  sp_reloadmap(false)
end

sp_loops = {}

local function stoploops()
  for id, h in pairs(sp_loops) do snd_stop(h) end
  sp_loops = {}
end

-- Hotkeys. They open the game's sound settings.
local sp_keys = {
  {"F2", "spsettings"},
  {"F4", "spsettings master"},
  {"F5", "spsettings general"},
  {"F6", "spsettings ambience"},
  {"F7", "spsettings comms"},
  {"Shift+F5", "spsettings combat"},
  {"Shift+F6", "spsettings ship"},
  {"Shift+F7", "spsettings movement"},
  {"Shift+F8", "spsettings vehicles"},
  {"Alt+F6", "spsettings activities"},
  {"Ctrl+F7", "spsettings socials"},
  {"Ctrl+F8", "spsettings menus"},
  {"Ctrl+F12", "spmute"},  -- mute or unmute every game sound (Camthalion Covack)
}
for _, k in ipairs(sp_keys) do Accelerator(k[1], k[2]) end

-- Manual piloting and walking keys (Justin Miller). The numpad flies a ship in manual
-- piloting mode (the game says if you aren't in manual mode); walking moves to Alt keys.
local sp_movekeys = {
  {"Numpad1", "mpilot 1"}, {"Numpad2", "mpilot 2"}, {"Numpad3", "mpilot 3"},
  {"Numpad4", "mpilot 4"}, {"Numpad5", "mpilot 5"}, {"Numpad6", "mpilot 6"},
  {"Numpad7", "mpilot 7"}, {"Numpad8", "mpilot 8"}, {"Numpad9", "mpilot 9"},
  {"Add", "mpilot +"}, {"Subtract", "mpilot -"},
  {"Alt+U", "northwest"}, {"Alt+I", "north"}, {"Alt+O", "northeast"},
  {"Alt+J", "west"}, {"Alt+K", "look"}, {"Alt+L", "east"},
  {"Alt+M", "southwest"}, {"Alt+R", "up"}, {"Alt+F", "down"},
  {"Alt+E", "stand"}, {"Alt+D", "sit"}, {"Alt+X", "sleep"},
}
for _, k in ipairs(sp_movekeys) do pcall(Accelerator, k[1], k[2]) end
-- Punctuation keys aren't in MUSHclient's documented key list, so try the names it might take.
local sp_punct = {
  {{"Alt+,", "Alt+Comma", "Alt+Oem_comma", "Alt+0xBC"}, "south"},
  {{"Alt+.", "Alt+Period", "Alt+Oem_period", "Alt+0xBE"}, "southeast"},
  {{"Alt+[", "Alt+Oem_4", "Alt+0xDB"}, "in"},
  {{"Alt+]", "Alt+Oem_6", "Alt+0xDD"}, "out"},
}
for _, k in ipairs(sp_punct) do
  for _, name in ipairs(k[1]) do
    local ok, r = pcall(Accelerator, name, k[2])
    if ok and r == 0 then break end
  end
end
-- Your own keys (Justin Miller + Tim Jones): worlds\frontier\mykeys.txt, one key per line like
--   F2 = say hello
-- Loaded after the built-in keys, so yours win. The pack never ships this file, so spupdate never
-- touches it. It is made with a short how-to the first time.
local function sp_mykeys()
  local file = packdir() .. "mykeys.txt"
  local f = io.open(file, "r")
  if not f then
    local w = io.open(file, "w")
    if w then
      w:write("# Your own keys. One per line: key = command\n")
      w:write("# Example: F2 = say hello\n")
      w:write("# Keys: F1-F12, Ctrl+, Alt+, Shift+ and letters, Numpad0-9.\n")
      w:write("# Updates never change this file. Lines starting with # are skipped.\n")
      w:close()
    end
    return
  end
  for line in f:lines() do
    if not string.match(line, "^%s*#") then
      local key, cmd = string.match(line, "^%s*([^=]-)%s*=%s*(.-)%s*$")
      if key and key ~= "" and cmd ~= "" then pcall(Accelerator, key, cmd) end
    end
  end
  f:close()
end
sp_mykeys()

-- Up and down arrows bring back what you typed before (command history). The world file had this off.
SetOption("arrows_change_history", 1)

-- Trigger: the game's welcome line after you log in. Turns the game's sound tags on.
function sp_login(name, line, wc)
  if intro_id then
    snd_fade(intro_id, 2000)
    intro_id = nil
  end
  if sp_sent then return end
  sp_sent = true
  SetVariable("sp_in", "1")
  Send("soundpack on")
  DoAfterSpecial(2, "sp_version()", sendto.script)
end

-- Tell the game which soundpack version is installed (updater\installed.txt), so it only
-- announces updates to people who don't have them yet. Only after logging in.
function sp_version()
  if not sp_sent or not IsConnected() then return end
  local dir = string.gsub(GetInfo(56), "[\\/]+$", "") .. "\\updater\\"
  local f = io.open(dir .. "installed.txt", "r")
  if not f then return end
  local sha = f:read("*l")
  f:close()
  if sha and #sha >= 7 then SendNoEcho("soundpack version " .. sha) end
end

-- Intro music when you connect. It fades out when you log in.
-- Also checks (hidden) if there's a soundpack update.
function OnPluginConnect()
  sp_sent = false
  SetVariable("sp_in", "0")
  if not audio() then
    Note("Starfall Frontier soundpack: the LuaAudio plugin isn't loaded, so sounds can't play.")
  end
  local f = findsound("music/intromusic/defaultintro")
  if f and sp_mute ~= 1 and sp_music > 0 then intro_id = snd_play(f, 0, 0, sp_music) end
  sp_runupdater("check", true)
end

function OnPluginDisconnect()
  SetVariable("sp_in", "0")
  stopamb()
  stoploops()
  amb_name = nil
  if intro_id then snd_stop(intro_id) intro_id = nil end
  if sp_stereo_on then sp_stereo("quit") end
end

Note("Starfall Frontier soundpack loaded. Type sphelp for its commands.")

------------------------------------------------------------------
-- Updates. The updater (updater\update.ps1) gets new files from GitHub
-- and writes updater\status.txt when it's done; we wait for that file.
------------------------------------------------------------------
local function updir()
  return string.gsub(GetInfo(56), "[\\/]+$", "") .. "\\updater\\"
end

sp_upmode = nil
sp_upwait = 0
sp_upquiet = false

function sp_runupdater(mode, quiet)
  if sp_upmode then
    if not quiet then Note("The updater is already running. Please wait.") end
    return
  end
  local script = updir() .. "update.ps1"
  if not exists(script) then
    if not quiet then Note("The updater is missing (updater\\update.ps1).") end
    return
  end
  os.remove(updir() .. "status.txt")
  sp_upmode = mode
  sp_upwait = 0
  sp_upquiet = quiet
  local show = 1
  if mode == "check" then show = 0 end
  utils.shellexecute("powershell.exe",
    '-NoProfile -ExecutionPolicy Bypass -File "' .. script .. '" -Mode ' .. mode,
    updir(), "open", show)
  DoAfterSpecial(2, "sp_uppoll()", sendto.script)
end

function sp_uppoll()
  local f = io.open(updir() .. "status.txt", "r")
  if not f then
    sp_upwait = sp_upwait + 2
    if sp_upwait > 1800 then
      sp_upmode = nil
      if not sp_upquiet then Note("The updater is taking too long. Try spupdate again later.") end
      return
    end
    DoAfterSpecial(2, "sp_uppoll()", sendto.script)
    return
  end
  local lines = {}
  for l in f:lines() do table.insert(lines, l) end
  f:close()
  local mode, state = sp_upmode, lines[1] or "error"
  sp_upmode = nil
  if mode == "check" then
    if state == "available" then
      local s = findsound("general/notify")
      if s and sp_mute ~= 1 then snd_play(s, 0, 0, sp_vol) end
      Note("A Starfall Frontier soundpack update is ready.")
      for i = 2, math.min(#lines, 16) do Note(lines[i]) end
      -- MUSHclient.exe checks for program updates itself, so no box here.
      Note("Type spupdate to get it.")
    elseif state == "uptodate" then
      sp_version()
      if not sp_upquiet then Note("Your Starfall Frontier soundpack is up to date.") end
    elseif not sp_upquiet then
      Note(lines[2] or "Couldn't check for updates.")
    end
    return
  end
  -- finished spupdate
  for i = 2, math.min(#lines, 30) do Note(lines[i]) end
  if state == "done" then
    sp_version()
    SaveState()
    Note("Reloading the Starfall Frontier soundpack...")
    DoAfterSpecial(1, 'ReloadPlugin("' .. GetPluginID() .. '")', sendto.script)
  end
end

-- Trigger: channel lines go into the Channel History plugin's buffers (Alt+Right/Left picks
-- a buffer, Alt+1..0 and Alt+Up/Down read it). "All" gets every one, like the iPhone app.
-- Nothing filed them before, so Alt+Right only said no categories (Raznicof 2027-01-01).
local HIST = "6000a4c6f0e71d31fecf523d"

function sp_hist(name, line, wc)
  if not IsPluginInstalled(HIST) then return end
  local cat = string.match(line, "^%[([A-Z][A-Za-z0-9' %-]*)%]")
  if cat then
    cat = string.gsub(cat, "%s+$", "")
  elseif string.find(line, "^New text from ") then
    cat = "Texts"
  else
    cat = "Pages"
  end
  if cat == "" then return end
  local function add(c)
    -- An old Channel History plugin (not reloaded since spupdate) has no hist_add yet:
    -- fall back to its history_add alias.
    if CallPlugin(HIST, "hist_add", c, line) ~= 0 and string.find(c, "^[%w ]+$") then
      Execute("history_add " .. c .. "=" .. string.gsub(line, ";", ","))
    end
  end
  add("All")
  if cat ~= "All" then add(cat) end
end

-- Alias: spupdate
function sp_update(name, line, wc)
  Note("Updating the Starfall Frontier soundpack. A window will show what it's downloading.")
  stopamb()
  sp_runupdater("update", false)
end

-- Alias: spcheck
function sp_check(name, line, wc)
  Note("Checking for a Starfall Frontier soundpack update...")
  sp_runupdater("check", false)
end

-- Alias: sphelp
-- Links: remember the last 10 web links the game sent. links lists them, openlink [n] opens one in your browser.
sp_linklist = sp_linklist or {}
function sp_link(name, line, wc)
  for u in string.gmatch(line, "[hH][tT][tT][pP][sS]?://[^%s<>\"]+") do
    u = u:gsub("[%.,;:!%?%)%]]+$", "")
    table.insert(sp_linklist, 1, u)
  end
  if not line:lower():find("https?://") then
    for u in string.gmatch(line, "[wW][wW][wW]%.[^%s<>\"]+") do
      u = u:gsub("[%.,;:!%?%)%]]+$", "")
      table.insert(sp_linklist, 1, "https://" .. u)
    end
  end
  while #sp_linklist > 10 do table.remove(sp_linklist) end
end

function sp_links(name, line, wc)
  if #sp_linklist == 0 then
    Note("No links yet. When the game shows a web link, it's kept here.")
    return
  end
  Note("Your last links (openlink <number> opens one, openlink opens the newest):")
  for i, u in ipairs(sp_linklist) do
    Note("  " .. i .. ". " .. u)
  end
end

function sp_openlink(name, line, wc)
  local n = tonumber((wc[1] or ""):match("%d+")) or 1
  local u = sp_linklist[n]
  if not u then
    Note("There's no link number " .. n .. ". Type links to see them.")
    return
  end
  Note("Opening " .. u .. " in your web browser.")
  OpenBrowser(u)
end

function sp_help(name, line, wc)
  Note("Starfall Frontier soundpack commands:")
  Note("  F2 (or spsettings)  sound settings menu: volume for each kind of sound")
  Note("  F4 master, F5 general, F6 ambience, F7 radio and phone")
  Note("  Shift+F5 combat, Shift+F6 ship, Shift+F7 ship movement, Shift+F8 vehicles")
  Note("  Alt+F6 jobs, Ctrl+F7 says and socials, Ctrl+F8 menu sounds")
  Note("  Alt+E stand up, Alt+D sit down, Alt+X sleep")
  Note("  spvol <0-100>   master volume       ambvol <0-100>  background volume")
  Note("  spmute          all sounds off or on (also Control+F12)")
  Note("  spupdate        get new sounds and soundpack files")
  Note("  spcheck         see if there is a soundpack update")
  Note("  mushupdate      update the MUSHclient program itself (it closes, installs and starts again)")
  Note("  mushcheck       see if there is a new MUSHclient program (also Help menu, Check for Updates)")
  Note("  links           the last 10 web links the game showed you")
  Note("  openlink [n]    open link n (or the newest) in your web browser")
end

-- Alias: spvol <0-100>. The game keeps your volumes, so this just asks it.
function sp_setvol(name, line, wc)
  Send("spsettings master " .. wc[1])
end

-- Alias: ambvol <0-100>
function sp_setambvol(name, line, wc)
  Send("spsettings ambience " .. wc[1])
end

-- Alias: spmute
function sp_togglemute(name, line, wc)
  if sp_mute == 1 then sp_mute = 0 else sp_mute = 1 end
  SetVariable("sp_mute", tostring(sp_mute))
  if sp_mute == 1 then
    stopamb()
    stoploops()
    for _, h in ipairs(sp_shots) do snd_stop(h) end
    sp_shots = {}
    sp_stereo("stop")
    Note("Sounds muted.")
  else
    local cur = amb_name
    if cur then startamb(cur, amb_vol) end
    Note("Sounds on.")
  end
end

-- After spupdate reloads the soundpack while you're logged in, turn the game's sounds
-- back on right away, so you don't need to reconnect.
if IsConnected() and GetVariable("sp_in") == "1" then
  sp_sent = true
  DoAfterSpecial(2, 'Send("soundpack on")', sendto.script)
  DoAfterSpecial(4, "sp_version()", sendto.script)
end
