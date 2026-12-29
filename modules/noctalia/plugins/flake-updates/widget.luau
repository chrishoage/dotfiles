--!nonstrict
-- Flake Updates bar widget: renders the service state; click opens the details panel.

local lib = require("./lib.luau")

local STATE_KEY = "flake-updates.state"
local PANEL_ID = "chris/flake-updates:details"
local COLOR_PENDING = "primary"
local COLOR_ERROR = "error"
local GLYPH_PENDING = "package"
local GLYPH_ERROR = "alert-triangle"
local STUCK_FAILURES = 3

local snapshot = nil

local function summaryLabels()
  return {
    inputs = function(n)
      return noctalia.trp("tooltip.inputs", n)
    end,
    packages = function(n)
      return noctalia.trp("tooltip.packages", n)
    end,
    pending = noctalia.tr("tooltip.packages_pending"),
  }
end

local function repoValue(r, labels)
  if r.status == "pending" then
    return noctalia.tr("tooltip.checking")
  elseif r.status == "error" then
    return r.reason or ""
  end
  local value = #r.inputs == 0 and noctalia.tr("tooltip.up_to_date") or lib.summary(r, labels)
  if r.stale then
    value = value .. " · " .. noctalia.tr("tooltip.stale", { reason = r.reason or "" })
  end
  return value
end

local function checkedValue(s)
  if s.running then
    return noctalia.tr("tooltip.checking")
  elseif s.evaluating then
    return noctalia.tr("tooltip.evaluating")
  elseif type(s.checkedAt) == "number" then
    return lib.formatChecked(s.checkedAt, os.time(), lib.monthNames(noctalia.tr))
  end
  return nil
end

local function tooltipRows(s)
  local rows = {}
  local labels = summaryLabels()
  for _, name in ipairs(lib.sortedKeys(s.repos)) do
    rows[#rows + 1] = { key = name, value = repoValue(s.repos[name], labels) }
  end
  local checked = checkedValue(s)
  if checked ~= nil then
    rows[#rows + 1] = { key = noctalia.tr("tooltip.checked"), value = checked }
  end
  return rows
end

local function render()
  local s = snapshot
  if type(s) ~= "table" or type(s.repos) ~= "table" or s.configured ~= true then
    barWidget.setVisible(false)
    return
  end

  local count = s.totals.inputs
  local errors, usable, stuck = 0, 0, false
  for _, r in pairs(s.repos) do
    if r.status == "error" then
      errors += 1
    elseif r.status == "ok" then
      usable += 1
      stuck = stuck or (r.stale == true and (r.failures or 0) >= STUCK_FAILURES)
    end
  end

  -- Errors only take over the bar when there is nothing usable to show or a repo keeps failing; otherwise the tooltip and panel carry them.
  local failed = count == 0 and (stuck or (usable == 0 and errors > 0))
  if count == 0 and not failed then
    barWidget.setVisible(false)
    return
  end

  barWidget.setTooltip(tooltipRows(s))
  if failed then
    barWidget.setGlyph(GLYPH_ERROR)
    barWidget.setText("?")
    barWidget.setGlyphColor(COLOR_ERROR)
    barWidget.setColor(COLOR_ERROR)
  else
    barWidget.setGlyph(GLYPH_PENDING)
    barWidget.setText(tostring(count))
    barWidget.setGlyphColor(COLOR_PENDING)
    barWidget.setColor(COLOR_PENDING)
  end
  barWidget.setVisible(true)
end

function onClick()
  noctalia.togglePanel(PANEL_ID)
end

noctalia.state.watch(STATE_KEY, function(value)
  snapshot = value
  render()
end)

snapshot = noctalia.state.get(STATE_KEY)
render()
