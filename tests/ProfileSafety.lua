-- Profiles never lost: kept copies (delete, reset, restore, a day), a stub at
-- logout never over a profile, a marked file with buttons kept, a blank realm
-- (the account's one realm), the same name with another GUID apart.
local root = arg and arg[1] or "."
local failures, checks = 0, 0
local function check(ok, message)
    checks = checks + 1
    if not ok then failures = failures + 1; io.write("FAIL: ", message, "\n") end
end
local function Copy(v)
    if type(v) ~= "table" then return v end
    local t = {}
    for k, x in pairs(v) do t[k] = Copy(x) end
    return t
end
local frames
function CreateFrame()
    local f = { events = {} }
    function f:RegisterEvent(e) self.events[e] = true end
    function f:SetScript(_, fn) self.handler = fn end
    frames[#frames + 1] = f
    return f
end
local function Fire(event, arg)
    for _, f in ipairs(frames) do if f.events[event] and f.handler then f.handler(f, event, arg) end end
end
local who
function UnitName() return who and who.name end
function GetRealmName() return who and who.realm end
function UnitClass() return who and who.class, who and who.class end
function UnitGUID() return who and who.guid end
function InCombatLockdown() return false end
local clock = 1000000
time = function() return clock end

local disk = { account = {}, chars = {} }
local ns
local function Login(name, realm, class, guid, file)
    who = { name = name, realm = realm, class = class, guid = guid }
    frames = {}
    GamepadCompanionHapticsDB = Copy(disk.account.haptics)
    GamepadCompanionDB = Copy(disk.account.db)
    GamepadCompanionCharDB = Copy(disk.chars[file or guid])
    ns = {}
    assert(loadfile(root .. "/Profiles.lua"))("GamepadCompanion", ns)
    assert(loadfile(root .. "/ClassLayer.lua"))("GamepadCompanion", ns)
    ns.Profiles.reload = function() end
    Fire("ADDON_LOADED", "GamepadCompanion")
    Fire("PLAYER_LOGIN")
    return ns.Profiles
end
local function Logout(file)
    Fire("PLAYER_LOGOUT")
    disk.account.haptics = Copy(GamepadCompanionHapticsDB)
    disk.account.db = Copy(GamepadCompanionDB)
    disk.chars[file or who.guid] = Copy(GamepadCompanionCharDB)
end

-- Alberich today: profiled, his use keyed by the realm
disk.account.haptics = { events = { hit = { on = true } } }
disk.chars.A = { version = 1, keys = { PAD5 = { base = "halo:3" } } }
local P = Login("Alberich", "Realm", "PALADIN", "A")
check(P.Current("controls") == "Alberich", "Alberich profiled")
Logout()
check(disk.account.haptics.profiles.use["Alberich-Realm"].guid == "A", "his GUID stamped")

-- 1. a day copy at login, renewed only after a day
P = Login("Alberich", "", "PALADIN", "A")
local days = 0
for _, e in ipairs(P.DB().kept) do if e.why == "day" then days = days + 1 end end
check(days == 2, "a day copy of each profile in use")
Logout()
P = Login("Alberich", "", "PALADIN", "A"); Logout()
days = 0
for _, e in ipairs(disk.account.haptics.profiles.kept) do if e.why == "day" then days = days + 1 end end
check(days == 2, "not twice the same day")

-- 2. a stub at logout never replaces his buttons
P = Login("Alberich", "", "PALADIN", "A")
GamepadCompanionCharDB = { profiled = 1 }   -- (another addon wrote a stub)
Logout()
check(disk.account.haptics.profiles.controls.Alberich.char.keys.PAD5.base == "halo:3", "stub at logout: buttons kept")

-- 3. reset keeps a copy; bring back gives it a free name
P = Login("Alberich", "", "PALADIN", "A")
P.Reset("controls")
local kept = P.Kept("controls")
check(kept[1] and kept[1].why == "reset" and kept[1].name == "Alberich", "reset: kept first")
local back = P.BringBack(kept[1].index)
check(back == "Alberich 2" and P.DB().controls[back].char.keys.PAD5.base == "halo:3", "brought back as Alberich 2")
check(P.DB().controls.Alberich.char.keys == nil, "the reset one is fresh")
-- delete keeps one too
check(P.Delete("controls", back) and P.Kept("controls")[1].why == "deleted", "delete: kept")
Logout()

-- 4. Mime: blank realm, new to profiles, her file marked but with her buttons
clock = clock + 100000
disk.chars.M = { profiled = 1, version = 2, keys = { PAD1 = { base = "bind:jump" } } }
P = Login("Mime", "", "WARRIOR", "M")
check(P.Current("controls") == "Mime", "Mime gets her own profile (the account's realm)")
check(GamepadCompanionCharDB.keys.PAD1.base == "bind:jump" and not GamepadCompanionCharDB.profiled, "her buttons kept, mark gone")
GamepadCompanionHapticsDB.events.hit.on = false   -- Mime edits her Feel
Logout()
check(disk.account.haptics.profiles.use["Mime-Realm"].guid == "M", "keyed Mime-Realm, her GUID")
P = Login("Alberich", "", "PALADIN", "A")
check(GamepadCompanionHapticsDB.events.hit.on == true, "Alberich's Feel untouched by Mime")
Logout()
P = Login("Mime", "", "WARRIOR", "M")
check(GamepadCompanionHapticsDB.events.hit.on == false, "Mime's edit survived Alberich's session")
Logout()

-- 5. another Mime (other GUID): never Mime Silverstring's profile
P = Login("Mime", "", "MAGE", "M2")
check(P.Key() == "Mime-M2" and P.Current("controls") ~= "Mime", "same name, other GUID: her own")
Logout()

-- 6. kept list capped
P = Login("Alberich", "", "PALADIN", "A")
for i = 1, 20 do P.New("feel", "x" .. i); P.Delete("feel", "x" .. i) end
local n = 0
for _, e in ipairs(P.DB().kept) do if e.why ~= "day" then n = n + 1 end end
check(n == P.KEEP_MAX, "kept copies capped at " .. P.KEEP_MAX .. " (" .. n .. ")")
Logout()

if failures > 0 then io.write(failures, " failures\n"); os.exit(1) end
io.write("ProfileSafety: ", checks, " checks, 0 failures\n")
