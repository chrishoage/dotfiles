--!nonstrict
-- Rclone Mounts - launcher provider.
--
-- Lists rclone remotes (from the "remotes" setting, else `rclone listremotes`),
-- marks the ones mounted (findmnt, fuse.rclone), and on activation starts or
-- stops the rclone@<remote> user unit.
--
-- Loading is explicit: listremotes decrypts rclone.conf through 1Password, and
-- its prompt is a toplevel the launcher (layer shell) covers. Activating the
-- load entry closes the launcher, runs listremotes, then reopens at `/m`.
-- Cached until reload. Mount state is re-read on every query.

local PLUGIN_TITLE = "Rclone"
local MOUNT_ROOT = "/media/chris"
local RELOAD_ID = "reload"
local LAUNCHER_QUERY = "/m"

local remotes = {} -- array of remote names, no trailing ":"
local mounted = {} -- set: remote name -> true
local state = "idle" -- idle | loading | loaded | failed
local lastQuery = nil

-- ---------------------------------------------------------------------------
-- Data

local function publish()
  if lastQuery == nil then
    return
  end
  local q = string.lower(noctalia.string.trim(lastQuery))
  local items = {}
  for _, name in ipairs(remotes) do
    if q == "" or string.lower(name):find(q, 1, true) ~= nil then
      local on = mounted[name] == true
      items[#items + 1] = {
        id = name,
        title = name,
        subtitle = on and ("Mounted at " .. MOUNT_ROOT .. "/" .. name .. " · Enter to unmount") or "Enter to mount",
        glyph = on and "cloud-check" or "cloud",
      }
    end
  end
  if state == "idle" then
    items[#items + 1] = {
      id = RELOAD_ID,
      title = "Load remotes",
      subtitle = "Closes the launcher to unlock 1Password",
      glyph = "lock-open",
    }
  elseif state == "loading" then
    items[#items + 1] = { id = "", title = "Loading remotes…", subtitle = "Approve the 1Password prompt", glyph = "loader" }
  elseif state == "failed" then
    items[#items + 1] = {
      id = RELOAD_ID,
      title = "Couldn't list remotes",
      subtitle = "Enter to retry",
      glyph = "alert-triangle",
    }
  else
    items[#items + 1] = {
      id = RELOAD_ID,
      title = "↻ Reload remotes",
      subtitle = "Closes the launcher to unlock 1Password",
      glyph = "refresh",
    }
  end
  launcher.setResults(lastQuery, items)
end

local function refreshMounted(after)
  noctalia.runAsync({ "findmnt", "-t", "fuse.rclone", "-n", "-o", "TARGET" }, function(result)
    local next_ = {}
    for target in (result.stdout or ""):gmatch("[^\n]+") do
      local name = target:match("^" .. MOUNT_ROOT:gsub("%p", "%%%0") .. "/(.+)$")
      if name ~= nil then
        next_[name] = true
      end
    end
    mounted = next_
    publish()
    if after ~= nil then
      after()
    end
  end)
end

local function loadConfigured()
  local cfg = noctalia.getConfig("remotes")
  if type(cfg) ~= "table" or #cfg == 0 then
    return false
  end
  local out = {}
  for _, s in ipairs(cfg) do
    if type(s) == "string" and s ~= "" then
      out[#out + 1] = (s:gsub(":$", ""))
    end
  end
  remotes = out
  state = "loaded"
  return true
end

local function reopenLauncher()
  noctalia.runAsync({ "noctalia", "msg", "panel-open", "launcher", LAUNCHER_QUERY }, function() end)
end

local function listRemotes()
  -- Decrypting rclone.conf runs RCLONE_PASSWORD_COMMAND (1Password). A login
  -- shell picks up the Home Manager session variables.
  local started = noctalia.runAsync({ "sh", "-lc", "rclone listremotes" }, function(result)
    if result.timedOut or result.exitCode ~= 0 then
      state = "failed"
      noctalia.log("[rclone-mounts] listremotes failed: " .. tostring(result.stderr))
    else
      local out = {}
      for line in (result.stdout or ""):gmatch("[^\n]+") do
        out[#out + 1] = (line:gsub(":$", ""))
      end
      table.sort(out)
      remotes = out
      state = "loaded"
    end
    publish()
    reopenLauncher()
  end, 60000)
  if not started then
    state = "failed"
    noctalia.log("[rclone-mounts] failed to start rclone listremotes")
    publish()
  end
end

local function loadRemotes()
  if state == "loading" then
    return
  end
  if loadConfigured() then
    publish()
    return
  end
  state = "loading"
  publish()
  -- Launcher must be gone before the 1Password prompt appears.
  local started = noctalia.runAsync({ "noctalia", "msg", "panel-close", "launcher" }, function()
    listRemotes()
  end)
  if not started then
    listRemotes()
  end
end

-- ---------------------------------------------------------------------------
-- Launcher callbacks

function onQuery(text)
  lastQuery = text or ""
  if state == "idle" then
    loadConfigured()
  end
  publish()
  refreshMounted()
end

function onActivate(id)
  if id == nil or id == "" then
    return
  end
  if id == RELOAD_ID then
    if state == "loading" then
      return
    end
    loadRemotes()
    return
  end

  local name = id
  local verb = mounted[name] and "stop" or "start"
  -- systemd-escape keeps remote names with "-" or other specials intact (%I).
  local script = 'exec systemctl --user "$1" "rclone@$(systemd-escape -- "$2").service"'
  local started = noctalia.runAsync({ "sh", "-c", script, "rclone-mounts", verb, name }, function(result)
    if result.timedOut or result.exitCode ~= 0 then
      noctalia.notifyError(PLUGIN_TITLE, "Failed to " .. (verb == "start" and "mount " or "unmount ") .. name
        .. " (journalctl --user -u 'rclone@*')")
      noctalia.log("[rclone-mounts] systemctl " .. verb .. " failed: " .. tostring(result.stderr))
      return
    end
    refreshMounted(function()
      if verb == "start" then
        noctalia.openPath(MOUNT_ROOT .. "/" .. name)
      else
        noctalia.notify(PLUGIN_TITLE, "Unmounted " .. name)
      end
    end)
  end, 90000)
  if not started then
    noctalia.notifyError(PLUGIN_TITLE, "Couldn't run systemctl")
  end
end
