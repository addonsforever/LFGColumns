-- LFG Columns: the docked panel. Three columns (Healers, Tanks, Damage), each scrolled with the
-- mouse wheel, one compact row per player. Only our own frames; Blizzard's window is never changed.
local _, ns = ...

local Panel = {}
ns.Panel = Panel

-- WIDTH is the most the panel takes; it shrinks to the space right of the finder (MIN_WIDTH floor).
-- GAP_X clears the finder's Listing/Browse/Who tab icons on its right edge.
local WIDTH, MIN_WIDTH, GAP_X, ROW_H, HEADER_H, PAD = 900, 400, 52, 20, 22, 10
local LEVEL_W, STYLE_W, INVITE_W, ZONE_W = 20, 10, 46, 84
-- Narrowest column that still fits the zone slot plus ~90px of name.
local ZONE_MIN_COL = 270
local COLUMNS = { { key = "healer", label = "Healers" }, { key = "tank", label = "Tanks" }, { key = "damage", label = "Damage" } }
local HIDDEN_TEXT = "Group finder results are hidden inside dungeons"
local GREY, GOLD, UNAVAILABLE, ZONE = "|cff888888", "|cffffd100", "|cff808080", "|cff8c9aa6"

-- What's on screen vs the newest data. While the mouse is over a player's row the screen keeps
-- `shown*` and new data waits in `latest*`, so a row never changes under the cursor.
local shownColumns, shownReason, latestColumns, latestReason

-- Errors never become Lua popups: each distinct message is printed once.
local reported = {}
function ns.Report(err)
  local msg = tostring(err)
  if not reported[msg] then
    reported[msg] = true
    print("LFG Columns: " .. msg)
  end
end
function ns.Safe(fn, ...)
  local ok, err = pcall(fn, ...)
  if not ok then ns.Report(err) end
end
local function Guard(fn) return function(...) ns.Safe(fn, ...) end end

local function ShowTooltip(row)
  local p = row.player
  if not p then return end
  GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
  GameTooltip:AddLine(p.name, 1, 1, 1)
  GameTooltip:AddLine(("Level %d %s"):format(p.level, p.className), 0.8, 0.8, 0.8)
  if p.zone then GameTooltip:AddLine(p.zone, 0.6, 0.65, 0.7) end
  if p.playstyle then GameTooltip:AddLine(p.playstyle, 0.6, 0.6, 0.6) end
  -- Their listing note, quoted and wrapped like in the finder's own tooltip.
  if p.comment then
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine((LFG_LIST_COMMENT_FORMAT or "\"%s\""):format(p.comment), 1, 1, 1, true)
  end
  GameTooltip:Show()
end

local function CreateRow(col, i)
  local row = CreateFrame("Frame", nil, col.frame)
  row:SetHeight(ROW_H)
  row:SetPoint("TOPLEFT", 0, -(HEADER_H + (i - 1) * ROW_H))
  row:SetPoint("TOPRIGHT", 0, -(HEADER_H + (i - 1) * ROW_H))
  row:EnableMouse(true)
  row:SetScript("OnEnter", Guard(ShowTooltip))
  row:SetScript("OnLeave", function() GameTooltip:Hide() end)

  -- Right to left: Invite, play-style letter, level; the name takes what's left and is cut off
  -- with "..." instead of running into the level.
  row.invite = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
  row.invite:SetSize(INVITE_W, ROW_H - 2)
  row.invite:SetPoint("RIGHT", -2, 0)
  row.style = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  row.style:SetWidth(STYLE_W)
  row.style:SetPoint("RIGHT", row.invite, "LEFT", -3, 0)
  row.level = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  row.level:SetWidth(LEVEL_W)
  row.level:SetJustifyH("RIGHT")
  row.level:SetPoint("RIGHT", row.style, "LEFT", -3, 0)
  -- Zone has its own slot so long names can't push it off; it cuts off with "..." on its own.
  row.zone = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  row.zone:SetWidth(ZONE_W)
  row.zone:SetJustifyH("LEFT")
  row.zone:SetWordWrap(false)
  row.zone:SetPoint("RIGHT", row.level, "LEFT", -6, 0)

  row.nameButton = CreateFrame("Button", nil, row)
  row.nameButton:SetHeight(ROW_H)
  row.nameButton:SetPoint("LEFT", 4, 0)
  row.nameButton:SetPoint("RIGHT", row.zone, "LEFT", -4, 0)
  row.name = row.nameButton:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  row.name:SetPoint("LEFT")
  row.name:SetPoint("RIGHT")
  row.name:SetJustifyH("LEFT")
  row.name:SetWordWrap(false)
  row.nameButton:SetScript("OnClick", Guard(function()
    if not row.player then return end
    -- ChatFrameUtil.OpenChat in Forever; ChatFrame_OpenChat is only a deprecated alias.
    local open = (ChatFrameUtil and ChatFrameUtil.OpenChat) or ChatFrame_OpenChat
    if open then open("/w " .. row.player.name .. " ") end
  end))
  row.nameButton:SetScript("OnEnter", Guard(function() ShowTooltip(row) end))
  row.nameButton:SetScript("OnLeave", function() GameTooltip:Hide() end)

  -- Invites whoever this row shows now (set when the row was last drawn).
  -- Remember who was in the row when the button was pressed; invite only if it's still them.
  row.invite:SetScript("OnMouseDown", Guard(function(self) self.armed = row.player and row.player.name end))
  row.invite:SetScript("OnClick", Guard(function(self)
    local armed = self.armed
    self.armed = nil
    if not armed or not row.player or row.player.name ~= armed or row.player.unavailable then return end
    if ns.CanInvite() and not ns.IsInvited(armed) then ns.Invite(armed) end
  end))

  row:Hide()
  return row
end

local function CreateColumn(parent, def, index, width, height)
  local col = { key = def.key, label = def.label, index = index, width = width, offset = 0, rows = {} }
  col.frame = CreateFrame("Frame", nil, parent)
  col.frame:SetHeight(height)
  col.frame:EnableMouseWheel(true)
  -- Scrolling is deliberate, so it redraws what's on screen (not newer data).
  col.frame:SetScript("OnMouseWheel", Guard(function(_, delta)
    col.offset = col.offset - delta * 3
    Panel.Draw(shownColumns, shownReason)
  end))
  col.header = col.frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  col.header:SetPoint("TOPLEFT", 4, -2)
  col.visible = math.max(1, math.floor((height - HEADER_H) / ROW_H))
  for i = 1, col.visible do col.rows[i] = CreateRow(col, i) end
  return col
end

-- The space between the finder's right edge (plus the tab gap) and the screen edge, within limits.
local function FitWidth(anchor)
  local right, screen = anchor and anchor:GetRight(), UIParent:GetRight()
  if not right or not screen then return WIDTH end
  return math.max(MIN_WIDTH, math.min(WIDTH, math.floor(screen - right - GAP_X - 6)))
end

function Panel.Create(anchor)
  if Panel.frame then return Panel.frame end
  local height = (anchor and anchor:GetHeight() or 0) > 0 and anchor:GetHeight() or 560
  local f = CreateFrame("Frame", "LFGColumnsFrame", UIParent, "BasicFrameTemplateWithInset")
  f:SetSize(WIDTH, height)
  f:SetClampedToScreen(true) -- on very narrow screens it overlaps the finder rather than leaving the screen
  -- Right of Blizzard's window, past its Listing/Browse/Who tab icons on the right edge.
  f:SetPoint("TOPLEFT", anchor, "TOPRIGHT", GAP_X, 0)
  -- Same strata as Blizzard's window: a higher one would cover the next UI panel opened beside it.
  f:SetFrameStrata(anchor and anchor:GetFrameStrata() or "MEDIUM")
  f:Hide()
  Panel.frame = f

  local title = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  title:SetPoint("TOP", 0, -5)
  title:SetText("Players by role")

  Panel.notice = f:CreateFontString(nil, "OVERLAY", "GameFontDisable")
  Panel.notice:SetPoint("CENTER")
  Panel.notice:Hide()

  Panel.columns = {}
  for i, def in ipairs(COLUMNS) do Panel.columns[def.key] = CreateColumn(f, def, i, 0, height - PAD * 2 - 24) end
  Panel.Fit(anchor)

  -- Invite / Invited labels update in place, even while the list is frozen.
  ns.InviteStateChanged = function() Panel.UpdateButtons() end
  -- Apply waiting updates once the mouse leaves the panel.
  f:SetScript("OnUpdate", Guard(function(self)
    if Panel.paused and not Panel.HoveringRow() then Panel.Render(latestColumns, latestReason) end
  end))
  return f
end

-- Whether the mouse is on a row showing a player. Only then can a redraw move someone under the
-- cursor; over an empty panel, a header or a gap, new results draw straight away.
function Panel.HoveringRow()
  if not Panel.columns then return false end
  for _, col in pairs(Panel.columns) do
    for _, row in ipairs(col.rows) do
      if row.player and row:IsShown() and row:IsMouseOver() then return true end
    end
  end
  return false
end

local function UpdateButton(row)
  if not row.player then return end
  if row.player.unavailable then
    row.invite:SetText("Invite")
    row.invite:Disable()
  elseif ns.IsInvited(row.player.name) then
    row.invite:SetText("Invited")
    row.invite:Disable()
  else
    row.invite:SetText("Invite")
    row.invite:SetEnabled(ns.CanInvite())
  end
end

function Panel.UpdateButtons()
  if not Panel.columns then return end
  for _, col in pairs(Panel.columns) do
    for _, row in ipairs(col.rows) do UpdateButton(row) end
  end
end

local function DrawRow(row, entry)
  local p = entry.player
  if row.player ~= p then row.invite.armed = nil end -- a different player: an earlier press doesn't count
  row.player, row.entry = p, entry
  local color = RAID_CLASS_COLORS[p.classFilename]
  -- Unavailable players (delisted, joined a group) stay in place, greyed out.
  local nameColor = p.unavailable and UNAVAILABLE or ("|c" .. (color and color.colorStr or "ffffffff"))
  row.name:SetText(nameColor .. p.name .. "|r" .. (entry.also and (" " .. GREY .. entry.also .. "|r") or ""))
  -- "The Barrens" -> "Barrens": the article only costs width. The tooltip keeps the full name.
  local zone = p.zone and p.zone:gsub("^The ", "") or ""
  row.zone:SetText((p.unavailable and UNAVAILABLE or ZONE) .. zone .. "|r")
  row.level:SetText(p.unavailable and (UNAVAILABLE .. p.level .. "|r") or tostring(p.level))
  row.style:SetText(p.playstyle and p.playstyle:sub(1, 1) or "")
  UpdateButton(row)
  row:Show()
end

-- Re-checks every player on screen and greys out anyone no longer available. Rows don't move,
-- so this is safe while the list is frozen under the cursor.
function Panel.UpdateAvailability()
  if not Panel.columns then return end
  for _, col in pairs(Panel.columns) do
    for _, row in ipairs(col.rows) do
      if row.player and row.entry then
        row.player.unavailable = not ns.IsAvailable(row.player.resultID)
        DrawRow(row, row.entry)
      end
    end
  end
end

-- Sizes the panel and its columns to the space right of the finder. Called on create and on every
-- show, because the finder may not have a screen position when the panel is first built.
function Panel.Fit(anchor)
  local f = Panel.frame
  if not f then return end
  local width = FitWidth(anchor)
  f:SetWidth(width)
  local colWidth = math.floor((width - PAD * 4) / 3)
  for _, def in ipairs(COLUMNS) do
    local col = Panel.columns[def.key]
    col.width = colWidth
    col.frame:SetWidth(colWidth)
    col.frame:ClearAllPoints()
    col.frame:SetPoint("TOPLEFT", PAD + (col.index - 1) * (colWidth + PAD), -PAD - 18)
    -- Too narrow for a zone slot and a readable name: zone goes to the tooltip only.
    local showZone = colWidth >= ZONE_MIN_COL
    for _, row in ipairs(col.rows) do
      row.zone:SetWidth(showZone and ZONE_W or 1)
      row.zone:SetShown(showZone)
    end
  end
end

-- columns from ns.BuildColumns, or nil with reason "hidden" when the game hides results.
-- While the mouse is over a player's row, new rows wait (Panel.paused) so nothing moves under the
-- cursor; clearing the list (results hidden) still applies at once, since it can't mis-invite.
function Panel.Render(columns, reason)
  latestColumns, latestReason = columns, reason
  if not Panel.frame then return end
  if columns and shownColumns and Panel.HoveringRow() then
    Panel.paused = true
    Panel.UpdateButtons()
    return
  end
  Panel.paused = false
  Panel.Draw(columns, reason)
end

function Panel.Draw(columns, reason)
  shownColumns, shownReason = columns, reason
  if not Panel.frame then return end
  Panel.notice:SetShown(columns == nil and reason == "hidden")
  Panel.notice:SetText(HIDDEN_TEXT)
  for _, def in ipairs(COLUMNS) do
    local col = Panel.columns[def.key]
    local list = columns and columns[def.key] or {}
    col.header:SetText(("%s%s|r %s%d|r"):format(GOLD, def.label, GREY, #list))
    col.offset = math.max(0, math.min(col.offset, #list - col.visible))
    for i, row in ipairs(col.rows) do
      local entry = list[col.offset + i]
      if entry then DrawRow(row, entry) else row.player = nil; row:Hide() end
    end
  end
end
