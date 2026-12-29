--!nonstrict
-- Flake Updates service: the only entry that fetches, evaluates and persists.
--
-- Input drift: local flake.lock vs the remote lock on main, per repo.
-- Package drift: two `nix eval` runs of a package list (local lock, then remote lock), one at a time
-- through runAsync. A cold eval can outlast its 60 s cap; that is retried on the next check, not reported
-- as a failure. Results go out on the state channel, requests come in on it.

local lib = require("./lib.luau")

local STATE_KEY = "flake-updates.state"
local REQUEST_KEY = "flake-updates.request"
local TICK_MS = 5000
local DEFAULT_INTERVAL_MIN = 60
local RETRY_FIRST_SECS = 60
local RETRY_NEXT_SECS = 300
local WATCHDOG_SECS = 180
local LOCAL_SCAN_SECS = 30
local EVAL_TIMEOUT_MS = 60000
-- A job is two evals; a callback that never arrives frees the queue after both caps and some slack.
local JOB_WATCHDOG_SECS = 2 * EVAL_TIMEOUT_MS / 1000 + 30
local MAX_TIMEOUTS = 3
local RESUME_DELAY_SECS = 15
local LATE_SWEEP_SECS = 120

local tr = noctalia.tr
local sortedKeys = lib.sortedKeys

-- name -> published repo: { status, stale?, relock?, reason?, inputs, packages, url, path, attr }
local repos = {}
-- name -> { localText, localLock, remoteText, remoteLock, lockFile, flakeDir }; in memory only
local cache = {}
-- Package evals wait here and run one at a time. A job is { name, key }; it is still wanted while its
-- repo's packages carry that key in the "pending" status.
local queue = {}
-- The job in flight: { name, key, startedAt }. When its repo no longer wants it, it finishes unobserved.
local active = nil
local running = false
local current = nil
local configured = false
local checkedAt = nil
local nextCheckAt = nil
local retryCount = 0
local recheckWhenDone = false
local scanning = false
local lastScan = 0
local lastRequestAt = 0
local gen = 0
local dataDir = nil
local bootAt = 0
local sweptLate = false
local host = ""
local check
local pump

-- ---------------------------------------------------------------------------
-- Settings

local function stringMap(key)
  local v = noctalia.getConfig(key)
  local out = {}
  if type(v) == "table" then
    for k, val in pairs(v) do
      if type(k) == "string" and type(val) == "string" and val ~= "" then
        out[k] = val
      end
    end
  end
  return out
end

local function readConfig()
  local minutes = noctalia.getConfig("interval_minutes")
  if type(minutes) ~= "number" or minutes < 5 then
    minutes = DEFAULT_INTERVAL_MIN
  end
  return {
    paths = stringMap("repo_paths"),
    urls = stringMap("repo_urls"),
    packages = stringMap("repo_packages"),
    intervalSecs = math.floor(minutes) * 60,
    ignored = lib.parseIgnored(noctalia.getConfig("ignored_inputs")),
  }
end

local function locate(path)
  local full = noctalia.expandPath(path)
  local info = noctalia.fileInfo(full)
  if type(info) == "table" and info.isDir then
    full = (full:gsub("/+$", ""))
    return full .. "/flake.lock", full
  end
  return full, full:match("^(.*)/[^/]*$") or "."
end

local function readHost()
  for _, path in ipairs({ "/proc/sys/kernel/hostname", "/etc/hostname" }) do
    local raw = noctalia.readFile(path)
    if type(raw) == "string" then
      local name = noctalia.string.trim(raw)
      if name ~= "" then
        return name
      end
    end
  end
  return ""
end

-- ---------------------------------------------------------------------------
-- State and persistence

local function wanted(job)
  local r = repos[job.name]
  return r ~= nil and r.status == "ok" and r.packages ~= nil and r.packages.status == "pending" and r.packages.key == job.key
end

local function publish()
  local inputs, packages = lib.totals(repos)
  noctalia.state.set(STATE_KEY, {
    repos = repos,
    totals = { inputs = inputs, packages = packages },
    checkedAt = checkedAt,
    running = running,
    evaluating = #queue > 0 or (active ~= nil and wanted(active)),
    configured = configured,
  })
end

local function persist()
  if dataDir == nil then
    return
  end
  local out = {}
  for name, r in pairs(repos) do
    if r.status == "ok" then
      local copy = {}
      for k, v in pairs(r) do
        copy[k] = v
      end
      copy.stale, copy.reason, copy.failures = nil, nil, nil
      out[name] = copy
    end
  end
  local encoded = noctalia.json.encode({ version = 1, checkedAt = checkedAt, repos = out })
  if encoded == nil then
    return
  end
  local path = dataDir .. "/last.json"
  local tmp = path .. ".tmp"
  if not (noctalia.writeFile(tmp, encoded) and noctalia.renameFile(tmp, path)) then
    noctalia.removeFile(tmp)
    noctalia.writeFile(path, encoded)
  end
end

local function loadLast()
  local raw = noctalia.readFile(dataDir .. "/last.json")
  if type(raw) ~= "string" or raw == "" then
    return
  end
  local data = noctalia.json.decode(raw)
  local cfg = readConfig()
  local restored, at = lib.restore(data, function(name)
    if cfg.urls[name] == nil or cfg.paths[name] == nil then
      return nil
    end
    return {
      url = cfg.urls[name],
      path = cfg.paths[name],
      attr = lib.resolveAttr(cfg.packages[name], host) or "",
    }
  end)
  repos = restored
  checkedAt = at
  configured = next(repos) ~= nil
end

-- Cleanup of the detached-job and name-based lock files earlier versions left behind; also run once after startup.
local function sweepLegacy()
  local names = noctalia.listDir(dataDir)
  if type(names) ~= "table" then
    return
  end
  for _, file in ipairs(names) do
    if lib.isLegacyFile(file) then
      noctalia.removeFile(dataDir .. "/" .. file)
    end
  end
end

-- ---------------------------------------------------------------------------
-- Package evaluation

local function jobExists(name, key)
  if active ~= nil and active.name == name and active.key == key then
    return true
  end
  for _, j in ipairs(queue) do
    if j.name == name and j.key == key then
      return true
    end
  end
  return false
end

-- The repo needs no package diff (any more): forget its queued work. An eval in flight stops counting
-- once its repo no longer wants it.
local function dropWork(name)
  for i = #queue, 1, -1 do
    if queue[i].name == name then
      table.remove(queue, i)
    end
  end
end

-- A newer key supersedes whatever was queued for the repo; an eval already running just finishes unused.
local function enqueue(name, key)
  if jobExists(name, key) then
    return
  end
  for i = #queue, 1, -1 do
    if queue[i].name == name then
      table.remove(queue, i)
    end
  end
  queue[#queue + 1] = { name = name, key = key }
end

local function setPackages(job, packages)
  if wanted(job) then
    repos[job.name].packages = packages
  end
end

local function jobFailed(job, reason)
  setPackages(job, { status = "error", reason = reason, key = job.key, failedAt = os.time() })
end

-- A timeout is retried on the next check; MAX_TIMEOUTS in a row for one key end as an error. The count
-- rides in the packages state (so it persists) and starts over with a new key or after a success.
local function timedOut(job)
  if not wanted(job) then
    return
  end
  local n = (repos[job.name].packages.timeouts or 0) + 1
  if n >= MAX_TIMEOUTS then
    setPackages(job, { status = "error", reason = tr("error.eval_timeout"), key = job.key, failedAt = os.time(), timeouts = n })
  else
    setPackages(job, { status = "pending_retry", key = job.key, timeouts = n })
  end
end

-- Returns the package list, or nil with "timeout" or "error" and a reason.
local function readResult(res)
  if type(res) ~= "table" then
    return nil, "error", tr("error.eval_failed")
  end
  if res.timedOut then
    return nil, "timeout"
  end
  if res.exitCode ~= 0 then
    local err = type(res.stderr) == "string" and res.stderr or ""
    local line = lib.errorLine(err)
    if lib.isIfdError(err) then
      line = tr("error.eval_ifd")
    end
    return nil, "error", line or tr("error.eval_failed")
  end
  local list = nil
  if res.stdoutTruncated ~= true and type(res.stdout) == "string" then
    list = lib.parsePackages(noctalia.json.decode(res.stdout))
  end
  if list == nil then
    return nil, "error", tr("error.eval_failed")
  end
  return list
end

local function runJob(job, r, c)
  local lockPath = dataDir .. "/" .. lib.remoteLockName(job.name)
  local target = c.flakeDir .. "#" .. r.attr
  local mine = { name = job.name, key = job.key, startedAt = os.time() }
  active = mine

  local function conclude()
    if active == mine then
      active = nil
    end
    pump()
    publish()
    persist()
  end
  local function fail(kind, reason)
    if kind == "timeout" then
      timedOut(job)
    else
      jobFailed(job, reason)
    end
    conclude()
  end
  -- A callback that throws must not leave the job active; one that arrives after the watchdog gave up is ignored.
  local function launch(argv, cb)
    local function guarded(res)
      if active ~= mine then
        return
      end
      local ok, err = pcall(cb, res)
      if not ok then
        noctalia.log("flake-updates: eval callback failed: " .. tostring(err))
        pcall(jobFailed, job, tr("error.eval_failed"))
        pcall(conclude)
      end
    end
    if not noctalia.runAsync(argv, guarded, EVAL_TIMEOUT_MS) then
      fail("error", tr("error.eval_launch"))
    end
  end

  launch(lib.evalArgv(target, nil), function(res)
    local old, kind, reason = readResult(res)
    if old == nil then
      fail(kind, reason)
      return
    end
    if not wanted(job) then
      conclude()
      return
    end
    if not noctalia.writeFile(lockPath, c.remoteText) then
      fail("error", tr("error.eval_failed"))
      return
    end
    launch(lib.evalArgv(target, lockPath), function(res2)
      local new, kind2, reason2 = readResult(res2)
      if new == nil then
        fail(kind2, reason2)
        return
      end
      local d = lib.diffPackages(old, new)
      setPackages(job, { status = "ok", key = job.key, changed = d.changed, added = d.added, removed = d.removed })
      conclude()
    end)
  end)
end

function pump()
  while active == nil and #queue > 0 do
    local job = table.remove(queue, 1)
    if wanted(job) then
      local c = cache[job.name]
      if c == nil or dataDir == nil then
        jobFailed(job, tr("error.eval_failed"))
      else
        runJob(job, repos[job.name], c)
      end
    end
  end
end

-- ---------------------------------------------------------------------------
-- Diffing

-- retryTimeouts: re-evaluate a package diff that timed out with an unchanged key.
-- retryErrors: the same for one that failed.
local function applyDiff(name, cfg, retryTimeouts, retryErrors)
  local c = cache[name]
  local prev = repos[name]
  local inputs = lib.diffLocks(c.localLock, c.remoteLock, lib.ignoredFor(cfg.ignored, name))
  local attr = lib.resolveAttr(cfg.packages[name], host)
  local r = {
    status = "ok",
    inputs = inputs,
    url = cfg.urls[name],
    path = cfg.paths[name],
    attr = attr or "",
    packages = { status = "none" },
  }
  local needed = attr ~= nil and #inputs > 0
  if needed and not lib.validFlakeDir(c.flakeDir) then
    r.packages = { status = "error", reason = tr("error.flake_dir"), failedAt = os.time() }
    needed = false
  end
  local pp = prev ~= nil and prev.status == "ok" and prev.packages or nil
  if pp ~= nil and needed then
    r.packages.key, r.packages.timeouts = pp.key, pp.timeouts
  end
  -- Published before the key is computed: a callback cut off by the host's CPU budget keeps the input count.
  repos[name] = r
  publish()
  if needed then
    local key = lib.packageKey(c.localLock, c.remoteLock, attr)
    local st = pp ~= nil and pp.key == key and pp.status or nil
    local reusable = st == "ok"
      or (st == "pending" and jobExists(name, key))
      or (st == "pending_retry" and not retryTimeouts)
      or (st == "error" and not retryErrors)
    if reusable then
      r.packages = pp
    else
      r.packages = { status = "pending", key = key, timeouts = pp ~= nil and pp.key == key and pp.timeouts or nil }
      enqueue(name, key)
    end
  else
    dropWork(name)
  end
  pump()
end

-- ---------------------------------------------------------------------------
-- Checking

local function readLocal(path, cb)
  -- The async queue is bounded (4 per plugin); a small lock is fine to read synchronously.
  if not noctalia.readFileAsync(path, cb) then
    local data, err = noctalia.readFile(path)
    cb(data, err)
  end
end

-- Outcome kinds: "ok"; "error" (config, local file or a remote that answered for good; waits for a change);
-- "transient" (network or a remote that does not serve a lock right now, retried soon). relock: the local
-- lock is the problem, so a lock that reads again is worth a re-check. badBody: a 200 that is not a lock,
-- an error unless an earlier result exists.
local function fetchRepo(url, path, done)
  local lockFile, flakeDir = locate(path)
  local localText, remoteText, localFailed, remoteFail
  local pending = 2

  local function settle()
    pending -= 1
    if pending > 0 then
      return
    end
    if localFailed then
      done({ kind = "error", relock = true, reason = tr("error.local_read") })
      return
    end
    local localLock = noctalia.json.decode(localText)
    if not lib.isLock(localLock) then
      done({ kind = "error", relock = true, reason = tr("error.local_json") })
      return
    end
    if remoteFail ~= nil then
      done(remoteFail)
      return
    end
    local remoteLock = noctalia.json.decode(remoteText)
    if not lib.isLock(remoteLock) then
      done({ kind = "transient", badBody = true, reason = tr("error.remote_json") })
      return
    end
    done({
      kind = "ok",
      localText = localText,
      localLock = localLock,
      remoteText = remoteText,
      remoteLock = remoteLock,
      lockFile = lockFile,
      flakeDir = flakeDir,
    })
  end

  readLocal(lockFile, function(contents)
    if type(contents) ~= "string" then
      localFailed = true
    else
      localText = contents
    end
    settle()
  end)

  local started = noctalia.http({ url = url, follow_redirects = true }, function(res)
    if type(res) ~= "table" then
      remoteFail = { kind = "transient", reason = tr("error.request") }
    elseif type(res.status) == "number" and res.status ~= 0 and res.status ~= 200 then
      remoteFail = { kind = lib.httpKind(res.status), reason = tr("error.http", { status = res.status }) }
    elseif res.ok ~= true or type(res.body) ~= "string" then
      remoteFail = { kind = "transient", reason = tr("error.request") }
    else
      remoteText = res.body
    end
    settle()
  end)
  if not started then
    remoteFail = { kind = "transient", reason = tr("error.request") }
    settle()
  end
end

-- Offline keeps the last good result, marked stale; only a repo without one shows the error.
local function applyOutcome(name, cfg, outcome, retryErrors)
  if outcome.kind == "ok" then
    cache[name] = outcome
    applyDiff(name, cfg, true, retryErrors)
    return true
  end
  local prev = repos[name]
  if outcome.kind == "transient" and prev ~= nil and prev.status == "ok" then
    prev.stale = true
    prev.reason = outcome.reason
    prev.failures = (prev.failures or 0) + 1
  else
    repos[name] = { status = "error", reason = outcome.reason, relock = outcome.relock }
    cache[name] = nil
    dropWork(name)
  end
  noctalia.log("flake-updates: " .. name .. ": " .. outcome.reason)
  return false
end

local function finishCheck(cur, anyFresh)
  running = false
  current = nil
  if anyFresh then
    checkedAt = os.time()
  end
  local now = os.time()
  if cur.transient then
    retryCount += 1
    nextCheckAt = now + (retryCount == 1 and RETRY_FIRST_SECS or RETRY_NEXT_SECS)
  else
    retryCount = 0
    nextCheckAt = now + cur.cfg.intervalSecs
  end
  pump()
  publish()
  persist()
  if recheckWhenDone then
    recheckWhenDone = false
    check("manual")
  end
end

-- A repo whose url, path or attr changed starts over; nothing of its old result applies.
local function dropChanged(cfg)
  for name, r in pairs(repos) do
    local changed = cfg.urls[name] == nil
    if not changed and r.status == "ok" then
      local attr = lib.resolveAttr(cfg.packages[name], host) or ""
      changed = r.url ~= cfg.urls[name] or r.path ~= cfg.paths[name] or r.attr ~= attr
    end
    if changed then
      repos[name] = nil
      cache[name] = nil
      dropWork(name)
    end
  end
end

function check(reason)
  if running then
    if reason == "manual" or reason == "config" then
      recheckWhenDone = true
    end
    return
  end
  local cfg = readConfig()
  local names = sortedKeys(cfg.urls)
  gen += 1
  local myGen = gen
  configured = #names > 0

  dropChanged(cfg)

  if #names == 0 then
    nextCheckAt = os.time() + cfg.intervalSecs
    pump()
    publish()
    persist()
    return
  end

  -- A failed package eval with an unchanged key reruns only on an explicit request.
  local retryErrors = reason == "manual" or reason == "config"
  local cur = { cfg = cfg, startedAt = os.time(), unsettled = {}, remaining = #names, anyFresh = false, transient = false }
  current = cur
  running = true
  for _, name in ipairs(names) do
    cur.unsettled[name] = true
    if repos[name] == nil then
      repos[name] = { status = "pending" }
    end
  end
  publish()

  for _, name in ipairs(names) do
    local path = cfg.paths[name]
    local function settle(outcome)
      if myGen ~= gen or not cur.unsettled[name] then
        return
      end
      local prev = repos[name]
      if outcome.badBody and not (prev ~= nil and prev.status == "ok") then
        outcome.kind = "error"
      end
      if outcome.kind == "transient" then
        cur.transient = true
      end
      if applyOutcome(name, cfg, outcome, retryErrors) then
        cur.anyFresh = true
      end
      cur.unsettled[name] = nil
      cur.remaining -= 1
      if cur.remaining == 0 then
        finishCheck(cur, cur.anyFresh)
      end
    end
    if path == nil then
      settle({ kind = "error", relock = true, reason = tr("error.no_path") })
    else
      fetchRepo(cfg.urls[name], path, settle)
    end
  end
end

local function abandonCheck()
  local cur = current
  gen += 1
  cur.transient = true
  for name in pairs(cur.unsettled) do
    cur.unsettled[name] = nil
    applyOutcome(name, cur.cfg, { kind = "transient", reason = tr("error.timeout") }, false)
  end
  finishCheck(cur, cur.anyFresh)
end

-- Re-diffs against the cached remote locks when a local lock changed (git pull). A repo stuck on a
-- local lock error is re-checked in full once its lock reads and parses again.
local function scanLocals(now)
  if (scanning and now - lastScan < 60) or now - lastScan < LOCAL_SCAN_SECS then
    return
  end
  local cfg = readConfig()
  local jobs = {}
  for _, name in ipairs(sortedKeys(cache)) do
    jobs[#jobs + 1] = { name = name, lockFile = cache[name].lockFile, c = cache[name] }
  end
  for _, name in ipairs(sortedKeys(repos)) do
    local r = repos[name]
    if r.status == "error" and r.relock and cfg.paths[name] ~= nil then
      jobs[#jobs + 1] = { name = name, lockFile = (locate(cfg.paths[name])) }
    end
  end
  if #jobs == 0 then
    return
  end
  lastScan = now
  scanning = true
  local myGen = gen
  local remaining = #jobs
  local changed = false
  local recheck = false

  for _, job in ipairs(jobs) do
    readLocal(job.lockFile, function(contents)
      if myGen == gen and type(contents) == "string" then
        if job.c ~= nil then
          if cache[job.name] == job.c and contents ~= job.c.localText then
            local lock = noctalia.json.decode(contents)
            if lib.isLock(lock) and cfg.urls[job.name] ~= nil then
              job.c.localText = contents
              job.c.localLock = lock
              applyDiff(job.name, cfg, false, false)
              changed = true
            end
          end
        elseif lib.isLock(noctalia.json.decode(contents)) then
          recheck = true
        end
      end
      remaining -= 1
      if remaining == 0 then
        scanning = false
        if myGen == gen then
          if changed then
            pump()
            publish()
            persist()
          end
          if recheck and not running then
            check("local")
          end
        end
      end
    end)
  end
end

-- Frees the queue when an eval callback never arrives; counts as a timeout.
local function abandonJob()
  local job = active
  active = nil
  noctalia.log("flake-updates: " .. job.name .. ": eval did not finish in time")
  timedOut(job)
  pump()
  publish()
  persist()
end

local function tick()
  local now = os.time()
  if active ~= nil and now - active.startedAt > JOB_WATCHDOG_SECS then
    abandonJob()
  end
  if running and now - current.startedAt > WATCHDOG_SECS then
    abandonCheck()
  end
  -- A v3 detached job may still have been writing when the startup sweep ran.
  if not sweptLate and dataDir ~= nil and now - bootAt >= LATE_SWEEP_SECS then
    sweptLate = true
    sweepLegacy()
  end
  if not running then
    if nextCheckAt == nil or now >= nextCheckAt then
      check("scheduled")
    else
      scanLocals(now)
    end
  end
end

function update()
  local ok, err = pcall(tick)
  if not ok then
    noctalia.log("flake-updates: tick failed: " .. tostring(err))
  end
end

function onConfigChanged()
  check("config")
end

-- Timers use wall-clock time, so the sleep counts as elapsed: restart the watchdog, and let an overdue
-- check wait for the network to come back instead of firing into it.
function onResume()
  local now = os.time()
  if active ~= nil then
    active.startedAt = now
  end
  if running and current ~= nil then
    current.startedAt = now
  elseif nextCheckAt ~= nil and nextCheckAt < now + RESUME_DELAY_SECS then
    nextCheckAt = now + RESUME_DELAY_SECS
  end
end

local function onRequest(value)
  if type(value) ~= "table" or type(value.at) ~= "number" or value.at <= lastRequestAt then
    return
  end
  lastRequestAt = value.at
  check("manual")
end

local function bootstrap()
  dataDir = noctalia.pluginDataDir()
  bootAt = os.time()
  host = readHost()
  if dataDir ~= nil then
    sweepLegacy()
    loadLast()
  end
  local req = noctalia.state.get(REQUEST_KEY)
  if type(req) == "table" and type(req.at) == "number" then
    lastRequestAt = req.at
  end
  noctalia.state.watch(REQUEST_KEY, onRequest)
  publish()
  check("startup")
end

noctalia.setUpdateInterval(TICK_MS)
local ok, err = pcall(bootstrap)
if not ok then
  noctalia.log("flake-updates: bootstrap failed: " .. tostring(err))
end
