-- Class spells per class (Profiles.lua): a Controls profile's generic choices are
-- shared by every character using it, its class spells are kept per class.
--
-- Stored (in the profile): the shared slots hold no class spell; each class's
-- spell slots sit in char.classKeys[CLASS], the same shape as the shared parts
-- (keys, touch, gestures, slotMacros) and the stance bar (padBars.stance, all of
-- it the class's). Live (while pointed): each part is the effective table the
-- modules read and write as before: the shared slots, a shared spell this
-- character doesn't know left out, the class's slots over them.
-- At the release, what changed since the point is routed: a spell (any stance
-- bar value) to this class's layer, anything else (a clear too) to the shared
-- slot, that slot cleared in this class's layer. What didn't change stays where
-- it was stored.
-- Migration (once per profile, char.classLayer): the shared spells (and the
-- stance bar) move to the owner class's layer.
local _, ns = ...
local CL = {}
ns.ClassLayer = CL

local function Copy(v)
    if type(v) ~= "table" then return v end
    local t = {}
    for k, x in pairs(v) do t[k] = Copy(x) end
    return t
end

-- The parts layered: path in char; all: every value is the class's
CL.PARTS = {
    { path = { "keys" } },
    { path = { "touch" } },
    { path = { "gestures" } },
    { path = { "slotMacros" } },
    { path = { "padBars", "stance" }, all = true },
}
CL.VERSION = 1

function CL.IsSpell(v) return type(v) == "string" and v:find("^spell:") ~= nil end
local function Bound(part, v)
    if v == nil then return false end
    return part.all or CL.IsSpell(v)
end

local function secret(v) return issecretvalue ~= nil and issecretvalue(v) or false end

-- The spellbook read yet (early in a load it can be empty: then every spell counts as known).
-- No way to tell: ready
function CL.Ready()
    local book = _G.C_SpellBook
    local fn = book and book.GetNumSpellBookSkillLines or _G.GetNumSpellTabs
    if type(fn) ~= "function" then return true end
    local ok, n = pcall(fn)
    if not ok or secret(n) or type(n) ~= "number" then return true end
    return n > 0
end

-- Does this character know a "spell:<id>" (unknown, unreadable or the spellbook not read yet: known)
function CL.Known(action)
    local id = type(action) == "string" and tonumber(action:match("^spell:(%d+)")) or nil
    if not id then return true end
    if not CL.Ready() then return true end
    local said = false
    for _, name in ipairs({ "IsPlayerSpell", "IsSpellKnownOrOverridesKnown" }) do
        local fn = _G[name]
        if type(fn) == "function" then
            local ok, r = pcall(fn, id)
            if ok and not secret(r) then
                if r then return true end
                if r == false then said = true end
            end
        end
    end
    return not said
end

-- Paths ------------------------------------------------------------------------------------------
local function Get(t, path)
    for _, k in ipairs(path) do
        if type(t) ~= "table" then return nil end
        t = t[k]
    end
    return t
end
local function Set(t, path, v)
    for i = 1, #path - 1 do
        local k = path[i]
        if t[k] == nil then
            if v == nil then return end
            t[k] = {}
        end
        if type(t[k]) ~= "table" then return end
        t = t[k]
    end
    t[path[#path]] = v
end

-- Every leaf (a value that isn't a table): id -> path
local function KeyId(k) return type(k) .. ":" .. tostring(k) end
local function Leaves(t, into, prefix, ids)
    into = into or {}
    if type(t) ~= "table" then return into end
    for k, v in pairs(t) do
        local path = { unpack(prefix or {}) }
        path[#path + 1] = k
        local id = (ids and ids .. "\001" or "") .. KeyId(k)
        if type(v) == "table" then Leaves(v, into, path, id) else into[id] = path end
    end
    return into
end

-- A class's layer (made when made is set)
local function Layer(char, class, made)
    if type(class) ~= "string" then return nil end
    if type(char.classKeys) ~= "table" then
        if not made then return nil end
        char.classKeys = {}
    end
    if type(char.classKeys[class]) ~= "table" then
        if not made then return nil end
        char.classKeys[class] = {}
    end
    return char.classKeys[class]
end
CL.Layer = Layer

-- Migration ---------------------------------------------------------------------------------------
function CL.Migrated(char) return type(char) == "table" and char.classLayer ~= nil end

-- The shared spells (and the stance bar) into owner's layer, once. false: no owner yet
function CL.Migrate(char, owner)
    if type(char) ~= "table" or char.classLayer then return false end
    if type(owner) ~= "string" or owner == "" then return false end
    for _, part in ipairs(CL.PARTS) do
        local shared = Get(char, part.path)
        if type(shared) == "table" then
            for _, path in pairs(Leaves(shared)) do
                local v = Get(shared, path)
                if Bound(part, v) then
                    local layer = Layer(char, owner, true)
                    local full = { unpack(part.path) }
                    for _, k in ipairs(path) do full[#full + 1] = k end
                    if Get(layer, full) == nil then Set(layer, full, v) end
                    Set(shared, path, nil)
                end
            end
        end
    end
    char.classLayer = CL.VERSION
    return true
end

-- Live --------------------------------------------------------------------------------------------
-- The effective tables in place of the stored ones; what the release needs back (nil: no class).
-- reuse: part index -> a live table to fill in place (the modules keep holding it)
function CL.Resolve(char, class, reuse)
    if type(char) ~= "table" or type(class) ~= "string" then return nil end
    local st = { class = class, parts = {} }
    local layer = Layer(char, class)
    for i, part in ipairs(CL.PARTS) do
        local shared = Get(char, part.path)
        local own = layer and Get(layer, part.path)
        local eff
        if type(shared) == "table" or type(own) == "table" then
            eff = Copy(type(shared) == "table" and shared or {})
            -- (a shared spell this character doesn't know: shown empty)
            if not part.all then
                for _, path in pairs(Leaves(eff)) do
                    local v = Get(eff, path)
                    if CL.IsSpell(v) and not CL.Known(v) then Set(eff, path, nil) end
                end
            end
            if type(own) == "table" then
                for _, path in pairs(Leaves(own)) do Set(eff, path, Get(own, path)) end
            end
            local keep = reuse and reuse[i]
            if type(keep) == "table" then
                for k in pairs(keep) do keep[k] = nil end
                for k, v in pairs(eff) do keep[k] = v end
                eff = keep
            end
            Set(char, part.path, eff)
        else
            eff = shared
        end
        st.parts[i] = { shared = shared, base = Copy(eff) }
    end
    return st
end

-- The live tables back to the stored form (char changed in place; st from Resolve).
-- The live tables they were: part index -> table
function CL.Split(char, st)
    if type(char) ~= "table" or type(st) ~= "table" then return nil end
    local live = {}
    for i, part in ipairs(CL.PARTS) do
        local s = st.parts[i]
        local eff = Get(char, part.path)
        live[i] = eff
        if s and (type(eff) == "table" or type(s.shared) == "table") then
            local shared, base = s.shared, s.base
            local out = Copy(type(eff) == "table" and eff or nil) or Copy(shared) or {}
            local ids = Leaves(eff)
            for id, path in pairs(Leaves(base)) do ids[id] = ids[id] or path end
            for id, path in pairs(Leaves(shared)) do ids[id] = ids[id] or path end
            for _, path in pairs(ids) do
                local e, b, was = Get(eff, path), Get(base, path), Get(shared, path)
                local full = { unpack(part.path) }
                for _, k in ipairs(path) do full[#full + 1] = k end
                if e == b then
                    Set(out, path, was)
                elseif Bound(part, e) or (part.all and e == nil) then
                    Set(Layer(char, st.class, true), full, e)
                    Set(out, path, was)
                else
                    Set(out, path, e)
                    local layer = Layer(char, st.class)
                    if layer then Set(layer, full, nil) end
                end
            end
            Set(char, part.path, out)
        end
    end
    return live
end

-- A copy of char as it would be stored (the live one untouched)
function CL.Stored(char, st)
    local c = Copy(char)
    if type(c) == "table" and st then CL.Split(c, st) end
    return c
end

-- The class whose spells a profile's shared slots hold: the one class of the characters using it,
-- else (several, or one not known) mine
function CL.Owner(users, mine)
    local class
    for _, u in ipairs(users or {}) do
        if type(u.class) ~= "string" then return mine end
        if class and class ~= u.class then return mine end
        class = u.class
    end
    return class or mine
end

-- The classes with spells of their own in a profile's char (sorted)
function CL.Classes(char)
    local list = {}
    if type(char) ~= "table" or type(char.classKeys) ~= "table" then return list end
    for class, layer in pairs(char.classKeys) do
        if type(layer) == "table" and next(Leaves(layer)) then list[#list + 1] = class end
    end
    table.sort(list)
    return list
end
