-- LFG Columns: search results -> three sorted role columns. No frames here.
local _, ns = ...

local function isSecret(v) return issecretvalue ~= nil and issecretvalue(v) == true end

-- Result IDs drawn by the last Collect. A result that isn't in here when it updates (its player's
-- details arrived late, or it's new) needs a rebuild to show up; one that is just gets re-greyed.
ns.drawn = {}

-- Solo players from the current search, or nil, "hidden" when the game hides results (dungeons, encounters).
function ns.Collect()
  -- Inside dungeons/encounters the game locks chat-related data, search results included.
  if C_ChatInfo and C_ChatInfo.InChatMessagingLockdown and C_ChatInfo.InChatMessagingLockdown() == true then
    return nil, "hidden"
  end
  local _, ids = C_LFGList.GetFilteredSearchResults()
  if isSecret(ids) then return nil, "hidden" end
  local players, drawn = {}, {}
  for _, id in ipairs(ids or {}) do
    local info = C_LFGList.GetSearchResultInfo(id)
    if isSecret(info) or (info and (isSecret(info.numMembers) or isSecret(info.isDelisted))) then return nil, "hidden" end
    if info and info.numMembers == 1 and not info.isDelisted and not info.hasSelf then
      local p = C_LFGList.GetSearchResultPlayerInfo(id, 1)
      if isSecret(p) or (p and (isSecret(p.name) or isSecret(p.level) or isSecret(p.classFilename))) then return nil, "hidden" end
      local name = p and p.name or info.leaderName
      -- The game fills a player's details in after the results arrive (Blizzard's own list redraws
      -- each row on LFG_LIST_SEARCH_RESULT_UPDATED for this). Until class and level are known, wait.
      if p and name and p.classFilename and p.level then
        drawn[id] = true
        local roles = p.lfgRoles or {}
        local style = info.generalPlaystyle
        -- Where they are right now. Empty while they're offline or loading; a hidden value just shows nothing.
        local zone = p.areaName
        if isSecret(zone) or zone == "" then zone = nil end
        -- The note they wrote on their listing (what Blizzard's tooltip shows in quotes). Same rules as zone.
        local comment = info.comment
        if isSecret(comment) or comment == "" then comment = nil end
        players[#players + 1] = {
          zone = zone, comment = comment,
          resultID = id, name = name, level = p.level or 0, classFilename = p.classFilename,
          className = p.className or p.classFilename or "",
          roles = { tank = roles.tank == true, healer = roles.healer == true, dps = roles.dps == true },
          playstyle = (style and style ~= 0) and GetGeneralPlaystyleString(style) or nil,
        }
      end
    end
  end
  ns.drawn = drawn
  return players
end

-- Whether a result already on screen can still be invited: still listed, still solo, readable.
function ns.IsAvailable(resultID)
  local info = C_LFGList.GetSearchResultInfo(resultID)
  if not info or isSecret(info) or isSecret(info.isDelisted) or isSecret(info.numMembers) then return false end
  return not info.isDelisted and info.numMembers == 1
end

-- Column key -> role flag, and the letter shown for that role in "also" markers (T, H, D order).
local ROLES = { { key = "tank", flag = "tank", letter = "T" }, { key = "healer", flag = "healer", letter = "H" },
  { key = "damage", flag = "dps", letter = "D" } }

local function byClassLevelName(a, b)
  a, b = a.player, b.player
  if a.className ~= b.className then return a.className < b.className end
  if a.level ~= b.level then return a.level > b.level end
  return a.name < b.name
end

function ns.BuildColumns(players)
  local cols = { healer = {}, tank = {}, damage = {} }
  for _, p in ipairs(players) do
    local any = p.roles.tank or p.roles.healer or p.roles.dps
    for _, r in ipairs(ROLES) do
      if p.roles[r.flag] or (not any and r.key == "damage") then
        local other = ""
        for _, o in ipairs(ROLES) do
          if o.key ~= r.key and p.roles[o.flag] then other = other .. o.letter end
        end
        table.insert(cols[r.key], { player = p, also = other ~= "" and ("+" .. other) or nil })
      end
    end
  end
  for _, rows in pairs(cols) do table.sort(rows, byClassLevelName) end
  return cols
end
