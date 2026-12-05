--!nonstrict
-- Project Launcher - launcher provider.
--
-- Lists projects in the launcher:
--   * scans the configured home-relative roots once at load (and on "Rescan projects"),
--   * fuzzy-ranks the cached paths,
--   * boosts results by launch count ("frecency", persisted in the plugin data dir),
--   * on activation runs `sh -lc <launch_template> project <path>` detached.

local PLUGIN_TITLE = "Project Launcher"
local DEFAULT_ROOTS = { "projects" }
local DEFAULT_IGNORE = { "node_modules", ".cache", "target", ".venv", "dist", "build", "vendor" }
local DEFAULT_TEMPLATE = 'project "$1"'
local SCAN_TIMEOUT_MS = 30000

local RESCAN_ID = "rescan"
local CLEAR_ID = "clear-history"
local LAUNCH_PREFIX = "launch:"

local RESCAN_TITLE = "↻ Rescan projects"
local CLEAR_TITLE = "Clear usage history"

-- In-memory scan cache: array of { path = string, isRepo = bool }.
local projectCache = {}
local scanning = false
local lastQuery = nil -- raw text of the most recent onQuery, to republish after async scans

-- ---------------------------------------------------------------------------
-- Settings

local function stringList(key, fallback)
  local v = noctalia.getConfig(key)
  if type(v) ~= "table" then
    return fallback
  end
  local out = {}
  for _, s in ipairs(v) do
    if type(s) == "string" and s ~= "" then
      out[#out + 1] = s
    end
  end
  return out
end

local function positiveInt(key, fallback)
  local v = noctalia.getConfig(key)
  if type(v) == "number" and v > 0 then
    return math.floor(v)
  end
  return fallback
end

local function launchTemplate()
  local v = noctalia.getConfig("launch_template")
  if type(v) == "string" and v ~= "" then
    return v
  end
  return DEFAULT_TEMPLATE
end

-- ---------------------------------------------------------------------------
-- Frecency (launch counts keyed by home-relative path)

local function frecencyPath()
  local dir = noctalia.pluginDataDir()
  if type(dir) ~= "string" or dir == "" then
    return nil
  end
  return dir .. "/frecency.json"
end

local function loadFrecency()
  local path = frecencyPath()
  if path == nil then
    return {}
  end
  local raw = noctalia.readFile(path)
  if type(raw) ~= "string" or raw == "" then
    return {}
  end
  local data = noctalia.json.decode(raw)
  if type(data) ~= "table" then
    return {}
  end
  local out = {}
  for k, v in pairs(data) do
    if type(k) == "string" and type(v) == "number" then
      out[k] = v
    end
  end
  return out
end

local function saveFrecency(data)
  local path = frecencyPath()
  if path == nil then
    return
  end
  local encoded = noctalia.json.encode(data, true)
  if encoded == nil or next(data) == nil then
    encoded = "{}"
  end
  local ok, err = noctalia.writeFile(path, encoded)
  if not ok then
    noctalia.log("[projectLauncher] failed to save frecency: " .. tostring(err))
  end
end

local function incrementFrecency(path)
  local data = loadFrecency()
  data[path] = (data[path] or 0) + 1
  saveFrecency(data)
end

-- ---------------------------------------------------------------------------
-- Scoring (tokenize also splits on "/")

local function tokenize(text)
  local words = {}
  for w in string.lower(text):gmatch("[^%s%-_/]+") do
    words[#words + 1] = w
  end
  return words
end

local function startsWith(s, prefix)
  return s:sub(1, #prefix) == prefix
end

local function hasWordBoundaryMatch(text, query)
  local textWords = tokenize(text)
  local queryWords = tokenize(query)
  if #queryWords == 0 or #queryWords > #textWords then
    return false
  end
  for i = 1, #textWords - #queryWords + 1 do
    local allMatch = true
    for j = 1, #queryWords do
      if not startsWith(textWords[i + j - 1], queryWords[j]) then
        allMatch = false
        break
      end
    end
    if allMatch then
      return true
    end
  end
  return false
end

local function levenshtein(s1, s2)
  local len1, len2 = #s1, #s2
  local prev, curr = {}, {}
  for j = 0, len2 do
    prev[j] = j
  end
  for i = 1, len1 do
    curr[0] = i
    local c1 = s1:byte(i)
    for j = 1, len2 do
      local cost = (c1 == s2:byte(j)) and 0 or 1
      curr[j] = math.min(prev[j] + 1, curr[j - 1] + 1, prev[j - 1] + cost)
    end
    prev, curr = curr, prev
  end
  return prev[len2]
end

local function fuzzyScore(text, query)
  local qlen = #query
  local maxDistance = (qlen == 3) and 1 or ((qlen <= 6) and 2 or 3)
  local best = 0
  if math.abs(#text - qlen) <= maxDistance then
    local d = levenshtein(text, query)
    if d <= maxDistance then
      best = 1 - d / math.max(#text, qlen)
    end
  end
  local words = tokenize(text)
  local i = 1
  while i <= #words and best < 0.8 do
    local w = words[i]
    if math.abs(#w - qlen) <= maxDistance then
      local d = levenshtein(w, query)
      if d <= maxDistance then
        best = math.max(best, 1 - d / math.max(#w, qlen))
      end
    end
    i = i + 1
  end
  return best
end

-- Both arguments are already lower-cased.
local function textScore(name, query)
  if name == query then
    return 10000
  end
  if startsWith(name, query) then
    return 5000
  end
  if hasWordBoundaryMatch(name, query) then
    return 3000
  end
  if name:find(query, 1, true) ~= nil then
    return 500
  end
  if #query >= 3 then
    local fs = fuzzyScore(name, query)
    if fs > 0 then
      return fs * 100
    end
  end
  return 0
end

-- ---------------------------------------------------------------------------
-- Scan

local buildResults -- forward declaration, defined below

local function parseScan(out)
  local next_ = {}
  local seen = {}
  for line in (out or ""):gmatch("[^\n]+") do
    local tag, path = line:match("^([^\t]*)\t(.+)$")
    if path ~= nil and not seen[path] then
      seen[path] = true
      next_[#next_ + 1] = { path = path, isRepo = tag == "R" }
    end
  end
  return next_
end

local function runScan()
  if scanning then
    return
  end
  local dir = noctalia.pluginDir()
  if type(dir) ~= "string" or dir == "" then
    noctalia.log("[projectLauncher] plugin dir unavailable; cannot scan")
    return
  end

  local roots = stringList("roots", DEFAULT_ROOTS)
  local ignore = stringList("ignore_dirs", DEFAULT_IGNORE)
  local maxDepth = positiveInt("max_depth", 8)
  local skipHidden = noctalia.getConfig("skip_hidden") ~= false

  local argv = { "bash", dir .. "/scan.sh", tostring(maxDepth), skipHidden and "1" or "0", tostring(#ignore) }
  for _, n in ipairs(ignore) do
    argv[#argv + 1] = n
  end
  for _, r in ipairs(roots) do
    argv[#argv + 1] = r
  end

  scanning = true
  local started = noctalia.runAsync(argv, function(result)
    scanning = false
    if result.timedOut then
      noctalia.log("[projectLauncher] scan timed out")
    end
    if result.stdoutTruncated then
      noctalia.log("[projectLauncher] scan output truncated (1 MiB cap); narrow roots or depth")
    end
    projectCache = parseScan(result.stdout)
    noctalia.log(
      "[projectLauncher] scan parsed " .. #projectCache .. " projects (" .. #(result.stdout or "") .. " bytes)"
    )
    if lastQuery ~= nil then
      launcher.setResults(lastQuery, buildResults(lastQuery))
    end
  end, SCAN_TIMEOUT_MS)
  if not started then
    scanning = false
    noctalia.log("[projectLauncher] failed to start scan")
  end
end

-- ---------------------------------------------------------------------------
-- Results

local function makeProjectItem(entry, count, score)
  return {
    id = LAUNCH_PREFIX .. entry.path,
    title = entry.path,
    subtitle = (entry.isRepo and "Git repo" or "Directory") .. (count > 0 and (" · opened " .. count .. "×") or ""),
    glyph = entry.isRepo and "folder-star" or "folder",
    score = score,
  }
end

local function rescanItem(score)
  return {
    id = RESCAN_ID,
    title = RESCAN_TITLE,
    subtitle = scanning and "Scanning…" or "Re-scan project roots for directories",
    glyph = "refresh",
    score = score,
  }
end

buildResults = function(text)
  local items = {}
  local q = string.lower(noctalia.string.trim(text or ""))
  local frecency = loadFrecency()

  if q ~= "" then
    local scored = {}
    for _, entry in ipairs(projectCache) do
      local ts = textScore(string.lower(entry.path), q)
      if ts > 0 then
        local count = frecency[entry.path] or 0
        scored[#scored + 1] = { entry = entry, count = count, score = ts + math.min(count * 50, 2000) }
      end
    end
    table.sort(scored, function(a, b)
      return a.score > b.score
    end)
    for _, s in ipairs(scored) do
      items[#items + 1] = makeProjectItem(s.entry, s.count, s.score)
    end

    -- Let the actions be reachable by typing (e.g. "rescan", "clear").
    local rs = textScore(string.lower(RESCAN_TITLE), q)
    if rs > 0 then
      items[#items + 1] = rescanItem(rs)
    end
    if next(frecency) ~= nil then
      local cs = textScore(string.lower(CLEAR_TITLE), q)
      if cs > 0 then
        items[#items + 1] = { id = CLEAR_ID, title = CLEAR_TITLE, subtitle = "Reset all launch counts", glyph = "trash", score = cs }
      end
    end
    return items
  end

  -- Empty query: used-only projects sorted by count desc, capped at top_n, then the
  -- rescan item. Scores are left unset so the launcher keeps this insertion order.
  local used = {}
  for _, entry in ipairs(projectCache) do
    local count = frecency[entry.path] or 0
    if count > 0 then
      used[#used + 1] = { entry = entry, count = count }
    end
  end
  table.sort(used, function(a, b)
    return a.count > b.count
  end)
  local limit = math.min(positiveInt("top_n", 15), #used)
  for i = 1, limit do
    items[#items + 1] = makeProjectItem(used[i].entry, used[i].count, nil)
  end
  if scanning and #projectCache == 0 then
    items[#items + 1] = { id = "", title = "Scanning projects…", glyph = "loader" }
  end
  items[#items + 1] = rescanItem(nil)
  return items
end

-- ---------------------------------------------------------------------------
-- Launcher callbacks

function onQuery(text)
  lastQuery = text
  launcher.setResults(text, buildResults(text))
end

function onActivate(id)
  if id == nil or id == "" then
    return
  end

  if id == RESCAN_ID then
    runScan()
    noctalia.notify(PLUGIN_TITLE, "Rescanning projects...")
    return
  end

  if id == CLEAR_ID then
    saveFrecency({})
    noctalia.notify(PLUGIN_TITLE, "Usage history cleared")
    return
  end

  if not startsWith(id, LAUNCH_PREFIX) then
    return
  end
  local path = id:sub(#LAUNCH_PREFIX + 1)
  if path == "" then
    return
  end

  incrementFrecency(path)
  local ok = noctalia.runAsync({ "sh", "-lc", launchTemplate(), "project", path })
  if ok then
    noctalia.notify(PLUGIN_TITLE, "Launching: " .. path)
  else
    noctalia.notifyError(PLUGIN_TITLE, "Failed to launch: " .. path)
  end
end

-- Initial scan at load. Settings changes rebuild the provider, which re-runs this.
runScan()
