-- MimezuChat: where your next talk goes (Say, Party, Guild...) and how (Voice or Normal words),
-- shared by Gamepad Companion, Halo and RP Voice. The same file ships in each; the newest copy
-- loaded wins, as a library would, so the list and the picks live in one place.
--
-- A pick is a secure macro, "/run MimezuChat.Pick("party")", on a pad key, a ring slice or a bar
-- slot. It only saves the choice (RP Voice keeps it, per character). Nothing here opens chat,
-- focuses it or changes its type: done from addon code, that taints the pad's chat bindings.
-- The talk itself (WoW Helper) types "/p " before the line, so the chat box switches as if you
-- had typed it.
local VERSION = 2
local lib = _G.MimezuChat
if type(lib) == "table" and (tonumber(lib.version) or 0) >= VERSION then return end
lib = type(lib) == "table" and lib or {}
_G.MimezuChat = lib
lib.version = VERSION

local I = "Interface\\Icons\\"
-- key, label, icon; chat: the chat type the line goes out as; slash: typed before it, or
-- channel: a numbered channel found by name; talk: a way of talking instead of a channel.
lib.PICKS = {
	{ key = "say", label = "Say", icon = I .. "INV_Misc_Note_04", chat = "SAY", slash = "/s" },
	{ key = "party", label = "Party", icon = I .. "INV_Misc_GroupNeedMore", chat = "PARTY", slash = "/p" },
	{ key = "raid", label = "Raid", icon = I .. "Spell_Holy_PrayerOfFortitude", chat = "RAID", slash = "/ra" },
	{ key = "guild", label = "Guild", icon = I .. "INV_Shirt_GuildTabard_01", chat = "GUILD", slash = "/g" },
	{ key = "general", label = "General", icon = I .. "INV_Misc_Map_02", chat = "CHANNEL", channel = "General" },
	{ key = "trade", label = "Trade", icon = I .. "INV_Misc_Coin_01", chat = "CHANNEL", channel = "Trade" },
	{ key = "yell", label = "Yell", icon = I .. "Ability_Warrior_BattleShout", chat = "YELL", slash = "/y" },
	{ key = "emote", label = "Emote", icon = I .. "Spell_Holy_Heal", chat = "EMOTE", slash = "/e" },
	{ key = "reply", label = "Reply", icon = I .. "INV_Letter_15", chat = "WHISPER", slash = "/r" },
	{ key = "voice", label = "Voice", icon = I .. "Spell_Shadow_Charm", talk = "voice" },
	{ key = "normal", label = "Normal words", icon = I .. "INV_Misc_Note_01", talk = "normal" },
	-- (one key for both: Voice <-> Normal words; its label and icon say which is on)
	{ key = "mode", label = "Voice or words", icon = I .. "Spell_Shadow_Charm", talk = "toggle" },
}
local BY_KEY = {}
for _, p in ipairs(lib.PICKS) do BY_KEY[p.key] = p end

function lib.Get(key) return BY_KEY[key] end
function lib.IsChannel(key) local p = BY_KEY[key]; return p ~= nil and p.chat ~= nil end

-- The secure macro a host puts on its button
function lib.Macro(key)
	if not BY_KEY[key] then return nil end
	return '/run MimezuChat.Pick("' .. key .. '")'
end

-- The keeper of the picks (RP Voice): { get = fn() -> to, talk; set = fn(pick) }.
function lib.SetKeeper(keeper) lib.keeper = keeper end

-- Where talks go and how, as kept: channel key (or nil: the chat box's own) and "voice"|"normal"
function lib.Current()
	if lib.keeper and lib.keeper.get then return lib.keeper.get() end
	return nil, nil
end

-- True when this pick is the one in use (a ring slice lit). The toggle is never lit: its
-- label and icon say which way it is.
function lib.IsOn(key)
	local p = BY_KEY[key]
	if not p or p.talk == "toggle" then return false end
	local to, talk = lib.Current()
	if p.talk then return talk == p.talk end
	return to == key
end

-- The way of talking in use: "voice" (RP voice, the default) or "normal"
function lib.Talk()
	local _, talk = lib.Current()
	return talk == "normal" and "normal" or "voice"
end

-- Who whispered you last, and when (GetTime()): Reply goes to them.
lib.WHISPER_FRESH = 120   -- seconds a whisper keeps Reply on top
function lib.LastWhisper() return lib.whisperFrom, lib.whisperAt end
function lib.WhisperFresh(now)
	now = now or (GetTime and GetTime()) or 0
	return lib.whisperAt ~= nil and now - lib.whisperAt <= lib.WHISPER_FRESH
end

-- Shown name of a pick now: the toggle says which way it is, Reply says to whom.
function lib.Label(key)
	local p = BY_KEY[key]
	if not p then return nil end
	if p.talk == "toggle" then return lib.Talk() == "normal" and "Normal words" or "RP voice" end
	if key == "reply" and lib.whisperFrom and lib.WhisperFresh() then
		return "Reply " .. (lib.whisperFrom:match("^[^-]+") or lib.whisperFrom)
	end
	return p.label
end

-- The channels worth showing now, best first: Reply (whispered in the last 2 minutes), then
-- the group (Raid or Party) or Say, then the rest. Guild only in a guild, the group only in one.
-- env (tests): inRaid, inGroup, inGuild, whisper (bool)
function lib.Smart(env)
	env = env or {}
	local inRaid, inGroup, inGuild, whisper = env.inRaid, env.inGroup, env.inGuild, env.whisper
	if env.inRaid == nil and IsInRaid then inRaid = IsInRaid() == true end
	if env.inGroup == nil and IsInGroup then inGroup = IsInGroup() == true end
	if env.inGuild == nil and IsInGuild then inGuild = IsInGuild() == true end
	if env.whisper == nil then whisper = lib.WhisperFresh() end
	local out = {}
	if whisper then out[#out + 1] = "reply" end
	if inRaid then out[#out + 1] = "raid" end
	if inGroup or inRaid then out[#out + 1] = "party" end
	out[#out + 1] = "say"
	if inGuild then out[#out + 1] = "guild" end
	out[#out + 1] = "emote"
	out[#out + 1] = "yell"
	return out
end

-- Callbacks when Smart's answer may have changed (group, guild, a whisper, or one going stale).
lib.watchers = lib.watchers or {}
function lib.OnChange(fn) lib.watchers[#lib.watchers + 1] = fn end
local function Changed()
	local sig = table.concat(lib.Smart(), ",")
	if sig == lib.lastSmart then return end
	lib.lastSmart = sig
	for _, fn in ipairs(lib.watchers) do pcall(fn) end
end
lib.Changed = Changed   -- (tests)
if CreateFrame and not lib.frame then
	lib.frame = CreateFrame("Frame")
	for _, e in ipairs({ "CHAT_MSG_WHISPER", "CHAT_MSG_BN_WHISPER", "GROUP_ROSTER_UPDATE", "PLAYER_GUILD_UPDATE",
		"PLAYER_ENTERING_WORLD" }) do
		pcall(lib.frame.RegisterEvent, lib.frame, e)
	end
end
if lib.frame then
	lib.frame:SetScript("OnEvent", function(_, event, _, sender)
		if event == "CHAT_MSG_WHISPER" or event == "CHAT_MSG_BN_WHISPER" then
			lib.whisperAt = GetTime()
			if event == "CHAT_MSG_WHISPER" and type(sender) == "string" then lib.whisperFrom = sender
			else lib.whisperFrom = nil end
			local at = lib.whisperAt
			-- (stale after 2 minutes, unless another came since)
			C_Timer.After(lib.WHISPER_FRESH + 1, function() if lib.whisperAt == at then Changed() end end)
		end
		Changed()
	end)
end

local function Say(msg)
	if UIErrorsFrame and UIErrorsFrame.AddMessage then
		UIErrorsFrame:AddMessage(msg, 1, 0.82, 0)
	elseif DEFAULT_CHAT_FRAME then
		DEFAULT_CHAT_FRAME:AddMessage(msg)
	end
end

function lib.Pick(key)
	local p = BY_KEY[key]
	if not p then return end
	if not (lib.keeper and lib.keeper.set) then return Say("Needs RP Voice") end
	if p.talk == "toggle" then
		p = BY_KEY[lib.Talk() == "normal" and "voice" or "normal"]
		lib.keeper.set(p)
		return Say("Talk: " .. lib.Label("mode"))
	end
	lib.keeper.set(p)
	Say("Talk: " .. (lib.Label(key) or p.label))
end

-- The numbered channel whose name starts with name ("Trade" -> 2), or nil
function lib.ChannelNumber(name, getChannelName)
	getChannelName = getChannelName or _G.GetChannelName
	if type(getChannelName) ~= "function" then return nil end
	for i = 1, 20 do
		local ok, id, chName = pcall(getChannelName, i)
		if ok and tonumber(id) and id > 0 and type(chName) == "string" and chName:sub(1, #name) == name then
			return id
		end
	end
	return nil
end

-- What is typed before a talk's line for this channel ("/p", "/2"), or nil (not in that channel)
function lib.Slash(key, getChannelName)
	local p = BY_KEY[key]
	if not (p and p.chat) then return nil end
	if p.slash then return p.slash end
	local n = lib.ChannelNumber(p.channel, getChannelName)
	return n and ("/" .. n) or nil
end

return lib
