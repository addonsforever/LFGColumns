-- LFG Columns: wiring. Attaches the panel to Blizzard's group finder (a load-on-demand addon)
-- and redraws it when results, restrictions or invites change. Only hooks; Blizzard's frames are not modified.
local addonName, ns = ...

local FINDER = "Blizzard_GroupFinder_VanillaStyle"
local attached, hookedLoadUI, pending = false, false, false

-- Draws now. If reading results fails, rows are cleared rather than left up with live Invite buttons.
local function Refresh()
  local f = ns.Panel.frame
  if not f or not f:IsShown() then return end
  local ok, players, reason = pcall(ns.Collect)
  if not ok then
    ns.Panel.Render(nil, "hidden")
    ns.Report(players)
  elseif players then
    ns.Panel.Render(ns.BuildColumns(players))
  else
    ns.Panel.Render(nil, reason)
  end
end
ns.Refresh = Refresh

-- Coalesces bursts into one redraw: next frame, or after `delay` seconds (player details trickle
-- in one result at a time, so those wait a moment and redraw once). Also defers restriction
-- changes, which fire just before the restriction applies.
function ns.RequestRefresh(delay)
  if pending then return end
  pending = true
  C_Timer.After(delay or 0, function() pending = false; ns.Safe(Refresh) end)
end

-- A single result changed (delisted, joined a group): grey it in place, no rebuild or re-sort.
local availabilityPending = false
function ns.RequestAvailability()
  if availabilityPending then return end
  availabilityPending = true
  C_Timer.After(0, function() availabilityPending = false; ns.Safe(ns.Panel.UpdateAvailability) end)
end

local function ShowPanel()
  ns.Panel.Fit(LFGParentFrame)
  ns.Panel.frame:Show()
  Refresh()
end

local function Attach()
  if attached then return end
  if not (LFGParentFrame and LFGBrowseFrame) then
    -- The finder loads in two steps (bootstrap, then the full UI): catch the full load.
    if not hookedLoadUI and GroupFinderVanillaStyle_LoadUI then
      hookedLoadUI = true
      hooksecurefunc("GroupFinderVanillaStyle_LoadUI", function() ns.Safe(Attach) end)
    end
    return
  end
  attached = true
  ns.Panel.Create(LFGParentFrame)
  LFGBrowseFrame:HookScript("OnShow", function() ns.Safe(ShowPanel) end)
  LFGBrowseFrame:HookScript("OnHide", function() ns.Safe(function() ns.Panel.frame:Hide() end) end)
  LFGParentFrame:HookScript("OnHide", function() ns.Safe(function() ns.Panel.frame:Hide() end) end)
  if LFGBrowseFrame:IsVisible() then ShowPanel() end
end

local events = CreateFrame("Frame")
for _, e in ipairs({ "ADDON_LOADED", "PLAYER_ENTERING_WORLD", "ADDON_RESTRICTION_STATE_CHANGED",
  "LFG_LIST_SEARCH_RESULTS_RECEIVED", "LFG_LIST_SEARCH_RESULT_UPDATED", "GROUP_ROSTER_UPDATE", "CHAT_MSG_SYSTEM" }) do
  pcall(events.RegisterEvent, events, e) -- an event this client lacks must not break loading
end
events:SetScript("OnEvent", function(_, event, arg1)
  if event == "ADDON_LOADED" then
    if arg1 == addonName or arg1 == FINDER then ns.Safe(Attach) end
  elseif event == "CHAT_MSG_SYSTEM" then
    ns.Safe(ns.OnSystemMessage, arg1)
  elseif event == "LFG_LIST_SEARCH_RESULT_UPDATED" then
    -- On screen already: grey it in place if it left. Not yet (details just arrived): add it.
    if ns.drawn[arg1] then ns.RequestAvailability() else ns.RequestRefresh(0.2) end
  else
    if event == "PLAYER_ENTERING_WORLD" then ns.Safe(Attach) end
    ns.RequestRefresh()
  end
end)
