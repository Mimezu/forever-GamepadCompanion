-- Chat: where a talk goes and how (MimezuChat.lua, shared with Halo and RP Voice), as pad-key
-- actions ("window:chat_<key>", TouchModel.lua). lua5.1 tests/Chat.lua <addon folder>
local root = arg[1] or "."
local failures, checks = 0, 0
local function check(ok, label)
    checks = checks + 1
    if not ok then failures = failures + 1; io.write("FAIL: " .. label .. "\n") end
end
local function eq(a, b, label) check(a == b, label .. " (got " .. tostring(a) .. ", want " .. tostring(b) .. ")") end

local function read(path)
    local f = io.open(path, "rb")
    if not f then return nil end
    local s = f:read("*a"); f:close()
    return (s:gsub("\r\n", "\n"))
end

-- the library
assert(loadfile(root .. "/MimezuChat.lua"))()
local lib = MimezuChat
check(type(lib) == "table" and lib.version == 1, "the library loads as MimezuChat")
local first = lib
assert(loadfile(root .. "/MimezuChat.lua"))()
check(MimezuChat == first, "a second copy of the same version keeps the first")
local mine = read(root .. "/MimezuChat.lua")
for _, other in ipairs({ "/../Halo/MimezuChat.lua", "/../RPVoice/MimezuChat.lua" }) do
    local theirs = read(root .. other)
    if theirs then check(theirs == mine, other .. " is the same file") end
end

-- the picks: only saved; nothing touches chat
local said = {}
UIErrorsFrame = { AddMessage = function(_, msg) said[#said + 1] = msg end }
lib.SetKeeper(nil)
lib.Pick("party")
eq(said[#said], "Needs RP Voice", "a pick without RP Voice says so")
local kept = {}
lib.SetKeeper({ get = function() return kept.to, kept.talk end,
    set = function(p) if p.talk then kept.talk = p.talk else kept.to = p.key end end })
lib.Pick("party")
eq(kept.to, "party", "Party kept")
eq(said[#said], "Talk: Party", "the pick is shown")
lib.Pick("voice")
eq(kept.talk, "voice", "Voice kept")
eq(kept.to, "party", "a way of talking leaves the channel")
lib.Pick("nope")
eq(kept.to, "party", "an unknown pick does nothing")

-- the pad-key actions
local tns = {}
assert(loadfile(root .. "/TouchModel.lua"))("GamepadCompanion", tns)
local T = tns.TouchModel
eq(#T.CHAT, #lib.PICKS, "one action per pick")
local w = T.WINDOW_BY_KEY.chat_guild
check(w ~= nil, "Guild is a window action")
eq(w and w.label, "Guild", "its label")
eq(T.MacroText("window:chat_guild", { button = function() return false end }), '/run MimezuChat.Pick("guild")',
    "its macro only picks")
eq(T.WINDOW_BY_KEY.chat_normal and T.WINDOW_BY_KEY.chat_normal.label, "Normal words", "Normal words")
for _, c in ipairs(T.CHAT) do
    check(not c.macro:find("OpenChat") and not c.macro:find("ChatFrame") and not c.macro:find("SetChatType"),
        c.key .. ": no chat call")
end

io.write(("%d checks, %d failures\n"):format(checks, failures))
os.exit(failures == 0 and 0 or 1)
