-- LFG Columns: who you've invited, keyed by player name (result IDs change every search).
local _, ns = ...

local INVITE_TIMEOUT = 120
local invitedAt = {} -- full name -> GetTime() of the invite

local function shortName(name) return (name:match("^([^-]+)")) end

local function changed()
  if ns.InviteStateChanged then ns.InviteStateChanged() end
end

-- Blizzard's rule: solo, or leader/assistant of your group.
function ns.CanInvite()
  return not IsInGroup() or UnitIsGroupLeader("player") == true or UnitIsGroupAssistant("player") == true
end

function ns.Invite(name)
  if not ns.CanInvite() then return end
  C_PartyInfo.InviteUnit(name)
  invitedAt[name] = GetTime()
  changed()
  -- Redraw once the invite times out, so the row offers Invite again.
  if C_Timer then C_Timer.After(INVITE_TIMEOUT + 0.1, changed) end
end

function ns.IsInvited(name)
  local t = invitedAt[name]
  return t ~= nil and GetTime() - t <= INVITE_TIMEOUT
end

-- Game messages that end an invite. Built lazily: the global strings exist once the client has loaded.
local patterns
local function Patterns()
  if patterns then return patterns end
  patterns = {}
  for _, fmt in ipairs({ ERR_DECLINE_GROUP_S, ERR_ALREADY_IN_GROUP_S, ERR_BAD_PLAYER_NAME_S, ERR_JOINED_GROUP_S }) do
    if type(fmt) == "string" then
      local pat = fmt:gsub("([%^%$%(%)%.%[%]%*%+%-%?])", "%%%1"):gsub("%%s", "(.+)")
      patterns[#patterns + 1] = "^" .. pat .. "$"
    end
  end
  return patterns
end

-- Clears the invite for whoever the message names (it may give the name without the realm).
function ns.OnSystemMessage(text)
  -- Chat text is a secret value inside dungeons; secret strings still have type "string".
  if (issecretvalue and issecretvalue(text)) or type(text) ~= "string" then return end
  for _, pat in ipairs(Patterns()) do
    local who = text:match(pat)
    if who then
      local short = shortName(who)
      local cleared = false
      for name in pairs(invitedAt) do
        if name == who or shortName(name) == short then invitedAt[name] = nil; cleared = true end
      end
      if cleared then changed() end
      return
    end
  end
end
