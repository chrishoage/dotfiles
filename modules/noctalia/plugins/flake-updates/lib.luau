--!nonstrict
-- Pure logic; no noctalia globals so it runs under the plain luau CLI.

local M = {}

M.MONTHS = { "Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec" }

-- Evaluates a package list to [{ name, version }]; non-attrs and throwing elements are skipped. tryEval
-- does not catch type errors, hence the isString guard before parseDrvName.
M.APPLY_EXPR = [[ps: let
  pkg = p: let
    r = builtins.tryEval (
      if builtins.isAttrs p then
        let
          n = p.name or "";
          d = builtins.parseDrvName (if builtins.isString n then n else "");
          x = { name = p.pname or d.name; version = p.version or d.version; };
        in builtins.deepSeq x x
      else null
    );
  in if r.success && r.value != null then [ r.value ] else [ ];
in builtins.concatMap pkg ps]]

-- argv for one eval, run directly (no shell). The old side is the local lock; the new side passes the
-- remote lock as the reference lock. nice keeps the eval from competing with the desktop.
function M.evalArgv(target, referenceLock)
  local argv = {
    "nice",
    "-n",
    "19",
    "nix",
    "--extra-experimental-features",
    "nix-command flakes",
    "--option",
    "accept-flake-config",
    "false",
    "--option",
    "allow-unsafe-native-code-during-evaluation",
    "false",
    "--option",
    "allow-import-from-derivation",
    "false",
    "eval",
    "--json",
    "--no-write-lock-file",
  }
  if referenceLock ~= nil then
    argv[#argv + 1] = "--reference-lock-file"
    argv[#argv + 1] = referenceLock
  end
  argv[#argv + 1] = target
  argv[#argv + 1] = "--apply"
  argv[#argv + 1] = M.APPLY_EXPR
  return argv
end

-- ---------------------------------------------------------------------------
-- flake.lock

function M.isLock(lock)
  return type(lock) == "table" and type(lock.nodes) == "table" and type(lock.nodes.root) == "table"
end

local function sourceLabel(node)
  local o = type(node.original) == "table" and node.original or node.locked
  if type(o) ~= "table" then
    return nil
  end
  local t = o.type
  local label
  if t == "github" or t == "gitlab" or t == "sourcehut" then
    if type(o.owner) == "string" and type(o.repo) == "string" then
      label = o.owner .. "/" .. o.repo
    end
  elseif t == "indirect" then
    label = type(o.id) == "string" and o.id or nil
  else
    label = type(o.url) == "string" and o.url or (type(o.path) == "string" and o.path or nil)
  end
  if label == nil then
    return nil
  end
  if type(o.ref) == "string" and o.ref ~= "" then
    label = label .. "@" .. o.ref
  end
  return label
end

-- Root input values that are arrays are `follows` paths; those have no node of their own.
-- name -> { rev, date?, source? }
function M.inputInfo(lock)
  local out = {}
  if not M.isLock(lock) then
    return out
  end
  local inputs = lock.nodes.root.inputs
  if type(inputs) ~= "table" then
    return out
  end
  for name, key in pairs(inputs) do
    if type(key) == "string" then
      local node = lock.nodes[key]
      local locked = type(node) == "table" and node.locked or nil
      if type(locked) == "table" then
        local rev = locked.rev
        if type(rev) ~= "string" or rev == "" then
          rev = locked.narHash
        end
        if type(rev) == "string" and rev ~= "" then
          out[name] = {
            rev = rev,
            date = type(locked.lastModified) == "number" and locked.lastModified or nil,
            source = sourceLabel(node),
          }
        end
      end
    end
  end
  return out
end

-- Entries: "input" (all repos) or "repo:input" (one repo). Returns a set of the raw entries.
function M.parseIgnored(list)
  local set = {}
  if type(list) ~= "table" then
    return set
  end
  for _, entry in ipairs(list) do
    if type(entry) == "string" then
      local trimmed = entry:match("^%s*(.-)%s*$")
      if trimmed ~= "" then
        set[trimmed] = true
      end
    end
  end
  return set
end

function M.ignoredFor(ignored, repo)
  local out = {}
  for entry in pairs(ignored) do
    local scope, input = entry:match("^([^:]+):(.+)$")
    if scope == nil then
      out[entry] = true
    elseif scope == repo then
      out[input] = true
    end
  end
  return out
end

-- ignoredSet: input names already scoped to one repo (see ignoredFor).
-- Entry: { input, localRev?, remoteRev?, localDate?, remoteDate?, source? }
function M.diffLocks(localLock, remoteLock, ignoredSet)
  local localInputs = M.inputInfo(localLock)
  local remoteInputs = M.inputInfo(remoteLock)
  ignoredSet = ignoredSet or {}
  local names = {}
  local seen = {}
  for name in pairs(localInputs) do
    seen[name] = true
    names[#names + 1] = name
  end
  for name in pairs(remoteInputs) do
    if not seen[name] then
      names[#names + 1] = name
    end
  end
  table.sort(names)
  local out = {}
  for _, name in ipairs(names) do
    local l, r = localInputs[name], remoteInputs[name]
    if ignoredSet[name] ~= true and (l and l.rev) ~= (r and r.rev) then
      out[#out + 1] = {
        input = name,
        localRev = l and l.rev or nil,
        remoteRev = r and r.rev or nil,
        localDate = l and l.date or nil,
        remoteDate = r and r.date or nil,
        source = (r and r.source) or (l and l.source) or nil,
      }
    end
  end
  return out
end

-- ---------------------------------------------------------------------------
-- Packages

-- Parses the eval output into [{ name, version }]; nil when it is not a list.
function M.parsePackages(value)
  if type(value) ~= "table" then
    return nil
  end
  local out = {}
  for _, p in ipairs(value) do
    if type(p) == "table" and type(p.name) == "string" and p.name ~= "" then
      out[#out + 1] = { name = p.name, version = type(p.version) == "string" and p.version or "" }
    end
  end
  return out
end

-- Several outputs of one package list the same name and version repeatedly; versions are a set.
local function group(list)
  local by = {}
  local seen = {}
  for _, p in ipairs(list) do
    local g = by[p.name]
    if g == nil then
      g = {}
      by[p.name] = g
      seen[p.name] = {}
    end
    local v = p.version or ""
    if not seen[p.name][v] then
      seen[p.name][v] = true
      g[#g + 1] = v
    end
  end
  for _, g in pairs(by) do
    table.sort(g)
  end
  return by
end

local function sameList(a, b)
  if #a ~= #b then
    return false
  end
  for i = 1, #a do
    if a[i] ~= b[i] then
      return false
    end
  end
  return true
end

-- Same-name packages compare as sorted version lists, shown joined by ", ".
-- Returns { changed = { { name, old, new } }, added = { { name, version } }, removed = { { name, version } } }.
function M.diffPackages(old, new)
  local a, b = group(old or {}), group(new or {})
  local names, seen = {}, {}
  for name in pairs(a) do
    seen[name] = true
    names[#names + 1] = name
  end
  for name in pairs(b) do
    if not seen[name] then
      names[#names + 1] = name
    end
  end
  table.sort(names)
  local out = { changed = {}, added = {}, removed = {} }
  for _, name in ipairs(names) do
    local o, n = a[name], b[name]
    if o == nil then
      out.added[#out.added + 1] = { name = name, version = table.concat(n, ", ") }
    elseif n == nil then
      out.removed[#out.removed + 1] = { name = name, version = table.concat(o, ", ") }
    elseif not sameList(o, n) then
      out.changed[#out.changed + 1] = { name = name, old = table.concat(o, ", "), new = table.concat(n, ", ") }
    end
  end
  return out
end

local function hash(text, mult)
  local h = 5381
  for i = 1, #text do
    h = (h * mult + string.byte(text, i)) % 4294967296
  end
  return h
end

function M.resolveAttr(template, host)
  if type(template) ~= "string" or template == "" then
    return nil
  end
  if not template:find("{host}", 1, true) then
    return template
  end
  if type(host) ~= "string" or host == "" then
    return nil
  end
  local escaped = host:gsub('"', '\\"')
  local out, inQuote, i = {}, false, 1
  while i <= #template do
    if template:sub(i, i + 5) == "{host}" then
      -- Inside "..." the host is literal text; outside it must not split the attr path.
      if inQuote or not host:find('[."]') then
        out[#out + 1] = inQuote and escaped or host
      else
        out[#out + 1] = '"' .. escaped .. '"'
      end
      i += 6
    else
      local ch = template:sub(i, i)
      if ch == '"' then
        inQuote = not inQuote
      end
      out[#out + 1] = ch
      i += 1
    end
  end
  return table.concat(out)
end

-- The flake ref is `dir#attr`; # or ? in the dir would be parsed as ref syntax.
function M.validFlakeDir(dir)
  return type(dir) == "string" and not dir:find("[#?]")
end

-- Hashed so repo names never reach a file name.
function M.remoteLockName(name)
  return string.format("%08x.remote.lock", hash(name, 65599))
end

-- Files written by v2/v3: detached job files and name-based remote locks.
function M.isLegacyFile(file)
  if file:match("^job%-%x+%-%d+%-%x+%.") or file:match("%.j%d+%.") then
    return true
  end
  return file:match("%.remote%.lock$") ~= nil and file:match("^%x%x%x%x%x%x%x%x%.remote%.lock$") == nil
end

-- 4xx is the remote's final answer (bad url, no such file); 408/429, 5xx and anything odd are worth retrying.
function M.httpKind(status)
  if type(status) == "number" and status >= 400 and status < 500 and status ~= 408 and status ~= 429 then
    return "error"
  end
  return "transient"
end

function M.isIfdError(text)
  return type(text) == "string" and text:find("allow-import-from-derivation", 1, true) ~= nil
end

local function hashWords(text)
  local a, b = 5381, 5381
  local padded = text .. string.rep("\0", -#text % 4)
  for i = 1, #padded, 4 do
    local w = string.unpack("<I4", padded, i)
    a = (a * 65599 + w) % 4294967296
    b = (b * 131 + w) % 4294967296
  end
  return a, b
end

local function lockDigest(lock, out)
  for _, name in ipairs(M.sortedKeys(lock.nodes)) do
    local node = lock.nodes[name]
    local locked = type(node.locked) == "table" and node.locked or {}
    out[#out + 1] = name
    out[#out + 1] = tostring(locked.rev)
    out[#out + 1] = tostring(locked.narHash)
    out[#out + 1] = tostring(locked.dir)
    if type(node.inputs) == "table" then
      for _, input in ipairs(M.sortedKeys(node.inputs)) do
        local target = node.inputs[input]
        out[#out + 1] = input
        out[#out + 1] = type(target) == "table" and "/" .. table.concat(target, "/") or tostring(target)
      end
    end
    out[#out + 1] = ""
  end
end

-- Change detection only, not security. Runs inside a host callback capped at 25 ms CPU.
function M.packageKey(localLock, remoteLock, attr)
  local parts = {}
  lockDigest(localLock, parts)
  parts[#parts + 1] = "\1"
  lockDigest(remoteLock, parts)
  parts[#parts + 1] = attr
  local all = table.concat(parts, "\0")
  return string.format("%d-%08x%08x", #all, hashWords(all))
end

-- Nix prints the cause last; warnings come first and are not the failure.
function M.errorLine(text, maxLen)
  maxLen = maxLen or 140
  local last, firstPlain
  for line in tostring(text):gmatch("[^\r\n]+") do
    local msg = line:match("^%s*error:%s*(.-)%s*$")
    if msg ~= nil and msg ~= "" then
      last = msg
    elseif msg == nil and firstPlain == nil and not line:match("^%s*warning:") and line:match("%S") then
      firstPlain = line:match("^%s*(.-)%s*$")
    end
  end
  local out = last or firstPlain
  if out == nil then
    return nil
  end
  if #out > maxLen then
    out = out:sub(1, maxLen - 1) .. "…"
  end
  return out
end

-- ---------------------------------------------------------------------------
-- Counts and formatting

function M.packageTotal(packages)
  if type(packages) ~= "table" or packages.status ~= "ok" then
    return 0
  end
  return #packages.changed + #packages.added + #packages.removed
end

-- Usable results (ok, stale included) only; errors count as nothing.
function M.totals(repos)
  local inputs, packages = 0, 0
  for _, r in pairs(repos) do
    if r.status == "ok" then
      inputs += #r.inputs
      packages += M.packageTotal(r.packages)
    end
  end
  return inputs, packages
end

-- labels: { inputs = fn(n), packages = fn(n), pending = string }; for repos with input changes.
function M.summaryParts(r, labels)
  local parts = { labels.inputs(#r.inputs) }
  local p = r.packages
  if p ~= nil and p.status == "ok" then
    parts[#parts + 1] = labels.packages(M.packageTotal(p))
  elseif p ~= nil and (p.status == "pending" or p.status == "pending_retry") then
    parts[#parts + 1] = labels.pending
  end
  return parts
end

function M.summary(r, labels)
  return table.concat(M.summaryParts(r, labels), " · ")
end

-- Glyph for the remote's host; the url is a raw-file url on a forge.
function M.repoGlyph(url)
  local host = type(url) == "string" and url:match("^%a+://([^/]+)") or nil
  if host ~= nil and host:lower():find("github", 1, true) then
    return "brand-github"
  end
  return "server"
end

-- Version pieces as dix splits them: components are maximal alphanumeric runs, every other character is a
-- separator of its own. Bytes >= 128 count as alphanumeric so UTF-8 sequences stay whole.
function M.versionPieces(v: string)
  local out = {}
  local i = 1
  while i <= #v do
    local run = v:match("^[%w\128-\255]+", i)
    if run ~= nil then
      out[#out + 1] = { text = run, comp = true }
      i += #run
    else
      out[#out + 1] = { text = v:sub(i, i), comp = false }
      i += 1
    end
  end
  return out
end

local function seg(piece, kind)
  return { text = piece.text, kind = piece.comp and kind or "sep" }
end

-- Mirrors dix's fmt_single_version_diff: the common prefix and suffix are "same", the differing middle is
-- "del" on the old side and "add" on the new one, separators are always "sep". Components in the middle
-- are not diffed per character. Returns the old and the new segment lists: { { text, kind } }.
function M.versionDiff(old, new)
  local a, b = M.versionPieces(old), M.versionPieces(new)
  local prefix = 0
  while prefix < #a and prefix < #b and a[prefix + 1].text == b[prefix + 1].text do
    prefix += 1
  end
  local suffix = 0
  if prefix < #a and prefix < #b then
    while suffix < #a - prefix and suffix < #b - prefix and a[#a - suffix].text == b[#b - suffix].text do
      suffix += 1
    end
  end
  local oldSegs, newSegs = {}, {}
  for i = 1, prefix do
    oldSegs[#oldSegs + 1] = seg(a[i], "same")
    newSegs[#newSegs + 1] = seg(b[i], "same")
  end
  for i = 1, math.max(#a - suffix - prefix, #b - suffix - prefix) do
    local o, n = a[prefix + i], b[prefix + i]
    if prefix + i > #a - suffix then
      o = nil
    end
    if prefix + i > #b - suffix then
      n = nil
    end
    if o ~= nil and n ~= nil and o.text == n.text then
      oldSegs[#oldSegs + 1] = seg(o, "same")
      newSegs[#newSegs + 1] = seg(n, "same")
    else
      if o ~= nil then
        oldSegs[#oldSegs + 1] = seg(o, "del")
      end
      if n ~= nil then
        newSegs[#newSegs + 1] = seg(n, "add")
      end
    end
  end
  for i = suffix, 1, -1 do
    oldSegs[#oldSegs + 1] = seg(a[#a - i + 1], "same")
    newSegs[#newSegs + 1] = seg(b[#b - i + 1], "same")
  end
  return oldSegs, newSegs
end

-- Characters, not bytes; UTF-8 continuation bytes do not count.
local function charLen(text: string)
  local _, continuation = text:gsub("[\128-\191]", "")
  return #text - continuation
end

local function takeChars(text, n)
  if n <= 0 then
    return ""
  end
  local count = 0
  for i = 1, #text do
    local b = text:byte(i)
    if b < 128 or b >= 192 then
      count += 1
      if count > n then
        return text:sub(1, i - 1)
      end
    end
  end
  return text
end

local function segsLen(segs)
  local n = 0
  for _, s in ipairs(segs) do
    n += charLen(s.text)
  end
  return n
end

-- At most n characters, the last being a "cut" ellipsis when anything was removed.
local function clipSegs(segs, n)
  if segsLen(segs) <= n then
    return segs
  end
  local out, room = {}, n - 1
  for _, s in ipairs(segs) do
    if room <= 0 then
      break
    end
    local text = takeChars(s.text, room)
    out[#out + 1] = { text = text, kind = s.kind }
    room -= charLen(text)
  end
  if n >= 1 then
    out[#out + 1] = { text = "…", kind = "cut" }
  end
  return out
end

-- Fits a version's segments into maxChars so the differing (del/add) part stays visible: the common prefix
-- collapses to "…" (keeping its last separator), then the suffix is trimmed with "…", and only as a last
-- resort the differing part itself is cut.
function M.fitSegs(segs, maxChars)
  if segsLen(segs) <= maxChars then
    return segs
  end
  local first, last
  for i, s in ipairs(segs) do
    if s.kind == "del" or s.kind == "add" then
      first = first or i
      last = i
    end
  end
  local head, tail = {}, {}
  if first == nil then
    tail = segs
  else
    local region = {}
    for i = 1, first - 1 do
      region[#region + 1] = segs[i]
    end
    if #region > 0 then
      local collapsed = { { text = "…", kind = "cut" } }
      if region[#region].kind == "sep" then
        collapsed[2] = region[#region]
      end
      if segsLen(collapsed) < segsLen(region) then
        region = collapsed
      end
    end
    head = region
    for i = first, last do
      head[#head + 1] = segs[i]
    end
    for i = last + 1, #segs do
      tail[#tail + 1] = segs[i]
    end
  end
  local room = maxChars - segsLen(head)
  tail = room >= 1 and clipSegs(tail, room) or {}
  local out = {}
  for _, s in ipairs(head) do
    out[#out + 1] = s
  end
  for _, s in ipairs(tail) do
    out[#out + 1] = s
  end
  return clipSegs(out, maxChars)
end

-- Mirrors Nix's builtins.compareVersions (nextComponent, componentsLT and compareVersions in nix's
-- src/libutil/util.cc). A component is a run of digits or a run of anything but digits, "." and "-"; those
-- two separators are skipped. A digit run that fits an int is numeric, so 2.3a < 2.3.1 and "pre" sorts lowest.
local INT_MAX = "2147483647"

local function nixInt(c)
  if not c:match("^%d+$") then
    return nil
  end
  local digits = c:gsub("^0+(%d)", "%1")
  if #digits > #INT_MAX or (#digits == #INT_MAX and digits > INT_MAX) then
    return nil
  end
  return tonumber(digits)
end

local function nixComponents(v: string)
  local out, i = {}, 1
  while true do
    i = v:match("^[.%-]*()", i)
    if i > #v then
      return out
    end
    local run = v:sub(i, i):match("%d") and v:match("^%d+", i) or v:match("^[^%d.%-]+", i)
    out[#out + 1] = run
    i += #run
  end
end

local function componentLT(c1, c2)
  local n1, n2 = nixInt(c1), nixInt(c2)
  if n1 and n2 then
    return n1 < n2
  elseif c1 == "" and n2 then
    return true
  elseif c1 == "pre" and c2 ~= "pre" then
    return true
  elseif c2 == "pre" then
    return false
  elseif n2 then
    return true
  elseif n1 then
    return false
  end
  return c1 < c2
end

-- -1, 0 or 1, as builtins.compareVersions.
function M.compareVersions(v1, v2)
  local a, b = nixComponents(v1), nixComponents(v2)
  for i = 1, math.max(#a, #b) do
    local c1, c2 = a[i] or "", b[i] or ""
    if componentLT(c1, c2) then
      return -1
    elseif componentLT(c2, c1) then
      return 1
    end
  end
  return 0
end

-- "U" upgraded, "D" downgraded, "C" changed or not comparable (empty, a list of versions, equal under
-- compareVersions such as 1.09 and 1.9).
function M.versionStatus(old, new)
  if old == "" or new == "" or old:find(",", 1, true) or new:find(",", 1, true) then
    return "C"
  end
  local c = M.compareVersions(old, new)
  return c < 0 and "U" or (c > 0 and "D" or "C")
end

function M.monthNames(tr)
  local out = {}
  for i = 1, 12 do
    out[i] = tr("month." .. i)
  end
  return out
end

function M.sortedKeys(t)
  local keys = {}
  for k in pairs(t) do
    keys[#keys + 1] = k
  end
  table.sort(keys)
  return keys
end

function M.formatDate(ts, now, months)
  months = months or M.MONTHS
  local t, n = os.date("*t", ts), os.date("*t", now)
  local s = months[t.month] .. " " .. t.day
  if t.year ~= n.year then
    s = s .. " " .. t.year
  end
  return s
end

function M.formatChecked(ts, now, months)
  local t, n = os.date("*t", ts), os.date("*t", now)
  local time = os.date("%H:%M", ts)
  if t.year == n.year and t.month == n.month and t.day == n.day then
    return time
  end
  return M.formatDate(ts, now, months) .. " " .. time
end

-- Calendar days between the local dates; noon anchors keep DST shifts out of the rounding.
function M.dayDelta(from, to)
  local function noon(ts)
    local t = os.date("*t", ts)
    return os.time({ year = t.year, month = t.month, day = t.day, hour = 12 })
  end
  return math.floor((noon(to) - noon(from)) / 86400 + 0.5)
end

-- Kind and count for "Checked ..." wording; "date" past a day.
function M.relativeAge(ts, now)
  local d = now - ts
  if d < 60 then
    return "now", 0
  elseif d < 3600 then
    return "min", math.floor(d / 60)
  elseif d < 86400 then
    return "hour", math.floor(d / 3600)
  end
  return "date", 0
end

-- ---------------------------------------------------------------------------
-- Persistence validation

local function optString(v)
  return v == nil or type(v) == "string"
end

local function optNumber(v)
  return v == nil or type(v) == "number"
end

local function validInput(c)
  return type(c) == "table"
    and type(c.input) == "string"
    and c.input ~= ""
    and optString(c.localRev)
    and optString(c.remoteRev)
    and optNumber(c.localDate)
    and optNumber(c.remoteDate)
    and optString(c.source)
end

local function validList(list, check)
  if type(list) ~= "table" then
    return false
  end
  for _, e in ipairs(list) do
    if not check(e) then
      return false
    end
  end
  return true
end

local function validChanged(e)
  return type(e) == "table" and type(e.name) == "string" and type(e.old) == "string" and type(e.new) == "string"
end

local function validNamed(e)
  return type(e) == "table" and type(e.name) == "string" and type(e.version) == "string"
end

local function validPackages(p)
  if type(p) ~= "table" then
    return false
  end
  if p.status == "none" or p.status == "pending" or p.status == "pending_retry" then
    return optString(p.key) and optNumber(p.timeouts)
  end
  if p.status == "error" then
    return type(p.reason) == "string" and optNumber(p.failedAt) and optString(p.key) and optNumber(p.timeouts)
  end
  return p.status == "ok"
    and type(p.key) == "string"
    and validList(p.changed, validChanged)
    and validList(p.added, validNamed)
    and validList(p.removed, validNamed)
end

function M.validRepo(r)
  return type(r) == "table"
    and r.status == "ok"
    and type(r.url) == "string"
    and type(r.path) == "string"
    and type(r.attr) == "string"
    and validList(r.inputs, validInput)
    and validPackages(r.packages)
end

-- expect(name) -> { url, path, attr } or nil. Returns repos, checkedAt.
function M.restore(data, expect)
  local repos = {}
  if type(data) ~= "table" or data.version ~= 1 or type(data.repos) ~= "table" then
    return repos, nil
  end
  for name, r in pairs(data.repos) do
    local want = type(name) == "string" and expect(name) or nil
    if want ~= nil and M.validRepo(r) and r.url == want.url and r.path == want.path and r.attr == want.attr then
      if r.packages.status == "pending" or r.packages.status == "pending_retry" then
        -- The key and the timeout count survive so a restart does not reset the retry limit.
        r.packages = { status = "none", key = r.packages.key, timeouts = r.packages.timeouts }
      end
      r.stale = nil
      r.reason = nil
      repos[name] = r
    end
  end
  return repos, type(data.checkedAt) == "number" and data.checkedAt or nil
end

return M
