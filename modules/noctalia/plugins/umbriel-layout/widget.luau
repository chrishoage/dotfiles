-- Icon for the active umbriel workspace layout on this bar's output.
-- Live via noctalia.compositor.subscribe (umbriel "workspaces" events).
local GLYPHS = {
  dwindle   = "layout-board-split",
  scrolling = "carousel-horizontal",
  master    = "layout-sidebar-right",
  stacking  = "stack-2",
}
local CYCLE = "dwindle scrolling master" -- keep in sync with Mod+Shift+M

-- barWidget.outputName() is only valid inside entry calls (update/onClick),
-- not in async callbacks, so capture it there.
local myOutput = nil
local workspaces = nil
local current = nil
local subscribed = false

local function render()
  if myOutput == nil or type(workspaces) ~= "table" then return end
  local layout = nil
  for _, ws in ipairs(workspaces) do
    if ws.active and ws.output == myOutput then
      layout = ws.layout
      break
    end
  end
  if layout == current then return end
  current = layout
  if layout == nil then
    barWidget.setVisible(false)
    return
  end
  barWidget.setVisible(true)
  barWidget.setGlyph(GLYPHS[layout] or "layout")
  barWidget.setText("")
  barWidget.setTooltip("Layout: " .. layout)
end

local function subscribe()
  if subscribed then return end
  local id = noctalia.compositor.subscribe({ events = { "workspaces" } }, function(event, data)
    if event == "workspaces" then
      workspaces = data
      render()
    elseif event == "reset" then
      workspaces = nil
    end
  end)
  subscribed = id ~= nil
end

function update()
  noctalia.setUpdateInterval(2000)
  myOutput = barWidget.outputName() or myOutput
  subscribe()
  render()
end

function onClick()
  myOutput = barWidget.outputName() or myOutput
  local cmd = "umbriel msg workspace-set-layout toggle " .. CYCLE
  -- workspace-set-layout acts on the focused output; focus this bar's output first.
  if myOutput ~= nil and noctalia.focusedOutputName() ~= myOutput then
    cmd = "umbriel msg output-focus-next && " .. cmd
  end
  noctalia.runAsync(cmd, function() end)
end
