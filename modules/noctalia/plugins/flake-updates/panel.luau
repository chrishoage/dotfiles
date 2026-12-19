--!nonstrict
-- Flake Updates details panel: read-only view of the service state.
-- "Check now" only posts a request; the service decides what to run.
--
-- Package rows follow dix: a status letter, the name, then the old and new version with the common parts
-- yellow, the differing parts red (old) and green (new), separators in the text color. The host frame
-- already pads the panel, so nothing here adds an outer margin.

local lib = require("./lib.luau")

local STATE_KEY = "flake-updates.state"
local REQUEST_KEY = "flake-updates.request"
local MAX_PACKAGE_ROWS = 30
-- Relative times ("4 min ago") are redrawn on this interval while the panel is open.
local REFRESH_MS = 30000
local FONT_MONO = "monospace"
-- Packages are laid out as columns (status, name, old, arrow, new) so the host sizes each to its widest cell.
-- Caps keep the worst case inside the ~388 px the panel leaves: a name of NAME_W, versions of VER_CHARS.
local NAME_W = 116
local VER_CHARS = 11
local ARROW_W = 14
local COL_GAP = 6
local TEXT = "on_surface"
local MUTED = "on_surface_variant"
local ACCENT = "primary"
-- The palette has no green, yellow, cyan or magenta role; these read well on a dark surface.
local RED = "error"
local GREEN = "#8bd5a0"
local YELLOW = "#e6c07b"
local CYAN = "#7dcfff"
local MAGENTA = "#c99bf0"
local KIND_COLOR = { same = YELLOW, del = RED, add = GREEN, sep = TEXT, cut = MUTED }
local STATUS_COLOR = { U = CYAN, D = MAGENTA, A = GREEN, R = RED, C = YELLOW }

-- Spacing: 4 inside a section, 10 between sections, 14 between repos.
local GAP_ROWS = 4
local GAP_SECTIONS = 10
local GAP_REPOS = 14
local GAP_ROOT = 12
-- The panel grows with its content up to max_height (760); a scroll takes over when the estimated body
-- would not fit: 760 - header 40 - gap 12 - host frame 52 = 656, less 40 of slack for estimate error.
local BODY_LIMIT = 616
local H_REPO_HEAD = 21
local H_SECTION_HEAD = 18
local H_ROW = 20
local H_LINE = 18
-- A note label next to its 16 px glyph wraps at about this many characters of 13 px text.
local NOTE_CHARS = 46
local NOTE_LINES = 2

local snapshot = nil
local isOpen = false

local function tr(key, subst)
  return noctalia.tr(key, subst)
end

local function muted(text, size)
  return ui.label({ text = text, color = MUTED, fontSize = size or 13, maxLines = 1 })
end

local function glyph(name, color, size)
  return ui.glyph({ name = name, size = size or 16, color = color or MUTED })
end

local function requestCheck()
  noctalia.state.set(REQUEST_KEY, { at = noctalia.nowMs() })
end

local function version(v)
  return v ~= "" and v or tr("panel.no_version")
end

-- Glyph plus a label of up to NOTE_LINES lines: states, notes and errors. Returns the node and its estimated height.
local function note(glyphName, color, text, tooltip)
  local node = ui.row({ gap = 8, align = "center", tooltip = tooltip }, {
    glyph(glyphName, color, 16),
    ui.label({ text = text, fontSize = 13, color = color, maxLines = NOTE_LINES, flexGrow = 1 }),
  })
  return node, lib.noteLines(text, NOTE_CHARS, NOTE_LINES) * H_LINE
end

local function sectionHeader(glyphName, key, count)
  return ui.row({ gap = 6, align = "center" }, {
    glyph(glyphName, MUTED, 14),
    ui.label({ text = tr(key, { count = count }), color = MUTED, fontSize = 13, fontWeight = "bold", maxLines = 1 }),
  })
end

local function mono(text, color, extra)
  local props = { text = text, fontSize = 13, fontFamily = FONT_MONO, color = color, maxLines = 1 }
  for k, v in pairs(extra or {}) do
    props[k] = v
  end
  return ui.label(props)
end

local function nameLabel(name)
  return ui.label({ text = name, fontSize = 14, color = TEXT, maxLines = 1, maxWidth = NAME_W })
end

local function statusLabel(letter)
  return mono(letter, STATUS_COLOR[letter], { fontWeight = "bold" })
end

-- One version as a row of colored pieces; its column takes the width of the widest one.
local function versionCell(segs)
  local kids = {}
  for _, s in ipairs(segs) do
    kids[#kids + 1] = mono(s.text, KIND_COLOR[s.kind])
  end
  return ui.row({ gap = 0, align = "center" }, kids)
end

local function plainSegs(v, kind)
  return { { text = version(v), kind = kind } }
end

local function rowTooltip(name, text)
  return name .. "\n" .. text
end

-- Fitted old and new pieces per entry; nil marks the side a one-version row lacks.
local function packageEntries(p)
  local out = {}
  for _, e in ipairs(p.changed) do
    local o, n
    if e.old == "" or e.new == "" then
      o, n = plainSegs(e.old, "del"), plainSegs(e.new, "add")
    else
      o, n = lib.versionDiff(e.old, e.new)
    end
    out[#out + 1] = {
      status = lib.versionStatus(e.old, e.new),
      name = e.name,
      old = lib.fitSegs(o, VER_CHARS),
      new = lib.fitSegs(n, VER_CHARS),
      tooltip = rowTooltip(e.name, version(e.old) .. " → " .. version(e.new)),
    }
  end
  for _, e in ipairs(p.added) do
    out[#out + 1] = { status = "A", name = e.name, new = lib.fitSegs(plainSegs(e.version, "add"), VER_CHARS), tooltip = rowTooltip(e.name, version(e.version)) }
  end
  for _, e in ipairs(p.removed) do
    out[#out + 1] = { status = "R", name = e.name, old = lib.fitSegs(plainSegs(e.version, "del"), VER_CHARS), tooltip = rowTooltip(e.name, version(e.version)) }
  end
  return out
end

-- Every cell has the same height so the columns stay level row to row; an empty cell keeps its slot.
local function cell(child, tooltip)
  return ui.row({ height = H_ROW, align = "center", tooltip = tooltip }, child and { child } or {})
end

-- Columns, not rows: the host sizes each column to its widest cell, so versions line up like dix pads them.
local function packageTable(entries)
  local status, names, olds, arrows, news = {}, {}, {}, {}, {}
  for _, e in ipairs(entries) do
    local both = e.old ~= nil and e.new ~= nil
    status[#status + 1] = cell(statusLabel(e.status), e.tooltip)
    names[#names + 1] = cell(nameLabel(e.name), e.tooltip)
    olds[#olds + 1] = cell(e.old and versionCell(e.old), e.tooltip)
    arrows[#arrows + 1] = cell(both and glyph("arrow-right", MUTED, ARROW_W) or nil, e.tooltip)
    news[#news + 1] = cell(e.new and versionCell(e.new), e.tooltip)
  end
  local function col(kids)
    return ui.column({ gap = GAP_ROWS }, kids)
  end
  return ui.row({ gap = COL_GAP, align = "start" }, {
    col(status),
    col(names),
    ui.spacer({ flexGrow = 1 }),
    col(olds),
    col(arrows),
    col(news),
  })
end

-- A header plus rows; the estimated height comes with it.
local function section(header, nodes)
  local kids = { header }
  for _, n in ipairs(nodes) do
    kids[#kids + 1] = n
  end
  return ui.column({ gap = GAP_ROWS }, kids), H_SECTION_HEAD + #nodes * (H_ROW + GAP_ROWS)
end

-- Node and estimated height, or nil when there is nothing to say about packages.
local function packagesSection(p)
  if p.status == "pending" then
    return note("loader-2", MUTED, tr("panel.packages_pending"))
  elseif p.status == "pending_retry" then
    return note("clock", MUTED, tr("panel.packages_retry"))
  elseif p.status == "error" then
    return note("alert-triangle", "error", tr("panel.packages_failed", { reason = p.reason }))
  elseif p.status ~= "ok" then
    return nil
  end
  local rows = packageEntries(p)
  if #rows == 0 then
    return nil
  end
  local shown = table.move(rows, 1, math.min(#rows, MAX_PACKAGE_ROWS), 1, {})
  local kids = { sectionHeader("package", "panel.packages_title", #rows), packageTable(shown) }
  local height = H_SECTION_HEAD + #shown * (H_ROW + GAP_ROWS)
  if #rows > MAX_PACKAGE_ROWS then
    kids[#kids + 1] = muted(tr("panel.more", { count = #rows - MAX_PACKAGE_ROWS }))
    height += H_ROW + GAP_ROWS
  end
  return ui.column({ gap = GAP_ROWS }, kids), height
end

local function deltaText(days)
  if days == 0 then
    return tr("panel.same_day")
  end
  return noctalia.trp("panel.days", math.abs(days), { sign = days > 0 and "+" or "−" })
end

local function inputDetail(c)
  if c.localRev == nil then
    return tr("panel.input_added")
  elseif c.remoteRev == nil then
    return tr("panel.input_removed")
  elseif c.localDate ~= nil and c.remoteDate ~= nil then
    return deltaText(lib.dayDelta(c.localDate, c.remoteDate))
  end
  return tr("panel.no_version")
end

local function inputTooltip(c, now, months)
  local lines = {}
  if c.source ~= nil then
    lines[#lines + 1] = c.source
  end
  local l = c.localDate ~= nil and lib.formatDate(c.localDate, now, months) or nil
  local r = c.remoteDate ~= nil and lib.formatDate(c.remoteDate, now, months) or nil
  if l ~= nil and r ~= nil then
    lines[#lines + 1] = l .. " → " .. r
  elseif r ~= nil then
    lines[#lines + 1] = r
  end
  if #lines == 0 then
    return nil
  end
  return table.concat(lines, "\n")
end

local function inputsSection(r, now, months)
  local nodes = {}
  for _, c in ipairs(r.inputs) do
    nodes[#nodes + 1] = ui.row({ gap = 8, height = H_ROW, align = "center", tooltip = inputTooltip(c, now, months) }, {
      ui.label({ text = c.input, fontSize = 14, maxLines = 1, maxWidth = 300 }),
      ui.spacer({ flexGrow = 1 }),
      muted(inputDetail(c)),
    })
  end
  return section(sectionHeader("git-branch", "panel.inputs_title", #r.inputs), nodes)
end

-- A flat section per repo: header row, then packages and inputs. Returns the node and its estimated height.
local function repoSection(name, r, now, months)
  local head = {
    glyph(lib.repoGlyph(r.url), ACCENT, 16),
    ui.label({ text = name, fontWeight = "bold", fontSize = 15, flexGrow = 1, maxLines = 1 }),
  }
  local kids = {}
  local height = H_REPO_HEAD
  local function add(node, h)
    kids[#kids + 1] = node
    height += GAP_SECTIONS + h
  end
  if r.status == "pending" then
    head[#head + 1] = muted(tr("tooltip.checking"))
  elseif r.status == "error" then
    add(note("alert-triangle", "error", r.reason or ""))
  else
    if r.stale then
      add(note("wifi-off", MUTED, tr("panel.stale_short"), r.reason))
    end
    if #r.inputs > 0 then
      local pkgs, pkgsH = packagesSection(r.packages)
      if pkgs ~= nil then
        add(pkgs, pkgsH)
      end
      add(inputsSection(r, now, months))
    end
  end
  table.insert(kids, 1, ui.row({ gap = 8, align = "center" }, head))
  return ui.column({ gap = GAP_SECTIONS }, kids), height
end

local function visible(r)
  return r.status ~= "ok" or #r.inputs > 0 or r.stale == true
end

local function emptyState(s)
  if not s.configured then
    return ui.row({ justify = "center", align = "center", paddingV = 12 }, { muted(tr("panel.not_configured"), 12) })
  end
  return ui.row({ justify = "center", align = "center", gap = 8, paddingV = 12 }, {
    glyph("circle-check", ACCENT, 18),
    ui.label({ text = tr("panel.all_up_to_date"), fontSize = 14 }),
  })
end

-- Repos stacked flat with a thin separator between them. Without a fixed height a scroll would claim
-- the whole panel, so one is only used once the content is estimated to outgrow the panel.
local function body(s, now, months)
  local kids = {}
  local height = 0
  for _, name in ipairs(lib.sortedKeys(s.repos)) do
    if visible(s.repos[name]) then
      if #kids > 0 then
        kids[#kids + 1] = ui.separator({ thickness = 1, color = "outline_variant" })
        height += GAP_REPOS + 1
      end
      local node, h = repoSection(name, s.repos[name], now, months)
      kids[#kids + 1] = node
      height += (#kids > 1 and GAP_REPOS or 0) + h
    end
  end
  if #kids == 0 then
    return ui.column({}, { emptyState(s) })
  end
  if height > BODY_LIMIT then
    return ui.scroll({ height = math.min(height, BODY_LIMIT), gap = GAP_REPOS }, kids)
  end
  return ui.column({ gap = GAP_REPOS }, kids)
end

local function checkedText(ts, now, months)
  local kind, n = lib.relativeAge(ts, now)
  if kind == "now" then
    return tr("panel.checked_now")
  elseif kind == "min" then
    return tr("panel.checked_min", { count = n })
  elseif kind == "hour" then
    return tr("panel.checked_hour", { count = n })
  end
  return tr("panel.checked", { time = lib.formatChecked(ts, now, months) })
end

local function header(s, now, months)
  local sub = muted(tr("panel.not_checked"))
  if type(s.checkedAt) == "number" then
    sub = ui.row({ tooltip = lib.formatChecked(s.checkedAt, now, months) }, { muted(checkedText(s.checkedAt, now, months)) })
  end
  local text = tr("panel.check_now")
  if s.running then
    text = tr("panel.checking")
  elseif s.evaluating then
    text = tr("panel.evaluating")
  end
  -- Only the fetch phase blocks a new request; an eval in flight is deduplicated by the service.
  return ui.row({ gap = 8, align = "center" }, {
    glyph("package", ACCENT, 20),
    ui.column({ gap = 1, flexGrow = 1 }, {
      ui.label({ text = tr("panel.title"), fontWeight = "bold", fontSize = 16 }),
      sub,
    }),
    ui.button({
      text = text,
      glyph = "refresh",
      controlSize = "sm",
      enabled = not s.running,
      onClick = requestCheck,
    }),
  })
end

local function render()
  local s = snapshot
  if type(s) ~= "table" or type(s.repos) ~= "table" then
    s = { repos = {}, configured = false }
  end
  local now = os.time()
  local months = lib.monthNames(tr)
  panel.render(ui.column({ gap = GAP_ROOT }, {
    header(s, now, months),
    body(s, now, months),
  }))
end

function onOpen(_context)
  isOpen = true
  snapshot = noctalia.state.get(STATE_KEY)
  render()
end

function onClose()
  isOpen = false
end

function update()
  if isOpen then
    render()
  end
end

noctalia.setUpdateInterval(REFRESH_MS)

noctalia.state.watch(STATE_KEY, function(value)
  snapshot = value
  if isOpen then
    render()
  end
end)
