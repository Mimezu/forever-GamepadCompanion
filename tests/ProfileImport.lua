-- Profile import reads data, never runs it: every string the exporter writes
-- comes back exactly as the old sandboxed load read it (real profiles from a
-- SavedVariables file when one is given or found, plus a tricky corpus), and
-- code is refused.
-- lua5.1 tests/ProfileImport.lua [addon folder] [SavedVariables/GamepadCompanion.lua]
-- The SavedVariables file is only read, into memory.
local root = arg and arg[1] or "."
local svPath = arg and arg[2] or "../../../WTF/Account/118944884#1/SavedVariables/GamepadCompanion.lua"
local checks, failures = 0, 0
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
local function Same(a, b)
    if type(a) ~= type(b) then return false end
    if type(a) ~= "table" then return a == b or (a ~= a and b ~= b) end
    for k, v in pairs(a) do if not Same(v, b[k]) then return false end end
    for k in pairs(b) do if a[k] == nil then return false end end
    return true
end

function CreateFrame()
    local f = {}
    function f:RegisterEvent() end
    function f:SetScript() end
    return f
end
function InCombatLockdown() return false end
local ns = {}
assert(loadfile(root .. "/Profiles.lua"))("GamepadCompanion", ns)
assert(loadfile(root .. "/ClassLayer.lua"))("GamepadCompanion", ns)
local P = ns.Profiles

-- The importer before 2026-12-06 (a denylist, then a sandboxed load): the reference
local function Code(body)
    local out, i, n = {}, 1, #body
    while i <= n do
        local c = body:sub(i, i)
        if c == '"' or c == "'" then
            out[#out + 1] = '""'
            i = i + 1
            while i <= n do
                local d = body:sub(i, i)
                if d == "\\" then i = i + 2
                elseif d == c then i = i + 1; break
                else i = i + 1 end
            end
        else
            out[#out + 1] = c
            i = i + 1
        end
    end
    return table.concat(out)
end
local function OldParse(body)
    local code = Code(body)
    if code:find("function") or code:find("[%a_]+%s*%(") or code:find("--", 1, true) or code:find("%[=*%[") then return nil end
    local fn = loadstring("return " .. body)
    if not fn then return nil end
    setfenv(fn, {})
    local ok, t = pcall(fn)
    if not ok or type(t) ~= "table" then return nil end
    return t
end

local function Body(text) return text:match("^%s*GPC1:%a+:(.+)$") end
local function RoundTrip(kind, name, label)
    local text = P.Export(kind, name)
    check(text ~= nil, label .. ": exported")
    if not text then return end
    local body = Body(text)
    local new, old = P.Parse(body), OldParse(body)
    check(type(old) == "table", label .. ": the old load read it")
    check(type(new) == "table", label .. ": read")
    check(Same(new, old), label .. ": the same as the old load")
    -- and the import stores it (without the feels it carries)
    local saved = Copy(GamepadCompanionHapticsDB.feels)
    local got, gotKind = P.Import(text, "Imported " .. label)
    check(gotKind == kind and got ~= nil, label .. ": imported")
    if got then
        local want = Copy(old); want.feels = nil
        check(Same(P.DB()[kind][got], want), label .. ": imported the same")
        P.DB()[kind][got] = nil
    end
    GamepadCompanionHapticsDB.feels = saved
end

-- 1. A tricky corpus
local every = {}
for b = 0, 255 do every[#every + 1] = string.char(b) end
every = table.concat(every)
local corpus = {
    strings = { every = every, crlf = "a\r\nb\rc\nd", quotes = [[it's "quoted" \ back\slash \\ \"]], zero = "a\0b\0",
        macro = "/cast Fireball(Rank 1)\n/cast [mod:shift] Frost Nova(Rank 2)", digits = "\0001\0012", empty = "",
        brackets = "[[x]] [=[y]=] --comment", call = 'x("a"):rep"9"' },
    numbers = { 0, 1, -1, 0.1, -0.5, 1 / 3, 1e300, -1.5e-7, 2 ^ 53, 123456789012345, 0.375, 1e-300, 100 },
    keys = { [-1] = "neg", [0.5] = "half", [1e10] = "big", ["with space"] = 1, ["\n"] = 2, ['"'] = 3, ["1"] = "string one", [1] = "one" },
    bools = { on = true, off = false, list = { true, false, true } },
    nested = { a = { b = { c = { d = { e = { f = {} } } } } }, empty = {} },
    holes = { [1] = 1, [3] = 3, [10] = 10 },
}
for b = 0, 255 do corpus.strings["b" .. b] = string.char(b) .. "x" .. string.char(b) end
GamepadCompanionHapticsDB = { feels = { ownA = { label = "Mine", attack = 0.2 } } }
P.DB().feel.Corpus = Copy(corpus)
P.DB().feel.Corpus.uses = "ownA"
P.DB().controls.Corpus = { char = { version = 1, keys = { PAD1 = { base = "/cast Fireball(Rank 1)" } } }, bars = corpus.numbers }
RoundTrip("feel", "Corpus", "corpus feel")
RoundTrip("controls", "Corpus", "corpus controls")
check(Same(P.Parse(Body(P.Export("feel", "Corpus"))).strings, corpus.strings), "corpus: every byte of every string")
check(P.Parse(Body(P.Export("feel", "Corpus"))).feels.ownA.attack == 0.2, "corpus: the feels it uses go with it")
-- (a value Serialize cannot write is written nil, and read as nil)
P.DB().feel.Odd = { fn = print, n = 1 }
RoundTrip("feel", "Odd", "a function value")
check(P.Parse(Body(P.Export("feel", "Odd"))).fn == nil, "a function value: nil")

-- 2. The plain forms a hand edit may use: read as the old load read them
local hand = {
    "{a=1,b='x',c=true,d=false,e=nil}", "{1,2,3,}", "{ [1] = 'a' ; [2] = \"b\" ; }", "{x={y={}},z={1,{2},3}}",
    "{a=-1,b=- 2,c=.5,d=5.,e=1e5,f=1E-5,g=0x10,h=-0x1F}", "{['a']=1,[\"b\"]=2,[3]=3}", "  {a=1}  ", "{a=1};", "{a=1} ; ",
    "{\n a = 1,\r\n b = 2\t}", "{a='\\65\\066\\0677',b='\\q\\?',c='x\\\ny'}", "{a=inf,b=x,c=nan}", "{}", "{{},{},{}}",
}
for _, body in ipairs(hand) do
    local old, new = OldParse(body), P.Parse(body)
    check(type(old) == "table" and Same(new, old), "hand edit read as before: " .. body)
end

-- 3. Code is refused (and so is anything that is not plain data)
local refused = {
    "{os.exit()}", '{a=("x"):rep(9)}', "{a='\"',b=(\"x\"):rep(9),c='\"'}", '{a=1 --"\n,b=("x"):rep(9) --"\n}',
    '{a=[["]],b=("x"):rep(9),c=[["]]}', '{a=("x"):rep"999999999"}', "{a=('x'):rep'99'}", '{a=x"9"}', "{a=x{}}",
    "{a=x.y}", "{a=x:y()}", "{a=x[1]}", "{a=1+2}", "{a='x'..'y'}", "{a=#'x'}", "{a=not true}", "{a=-'5'}", "{a=-{}}",
    "{a=function() end}", "{a='unfinished}", "{a='line\nbreak'}", "{a=1", "{a=1}}", "{a=1} x", "{[nil]=1}", "{[[x]]}",
    "{[ [=[x]=] ]=1}", "{a==1}", "{a=1 b=2}", "{1e5x}", "{a='\\256'}", "{true=1}", "({})", "1", "'x'", "",
    "{-- x\n}", "{a=--[[x]]1}", "{a=0x1e+5}", "{a=...}", "{a=1,,b=2}",
}
for _, body in ipairs(refused) do
    check(P.Parse(body) == nil or type(P.Parse(body)) ~= "table", "refused: " .. body:gsub("\n", "\\n"))
    check(P.Import("GPC1:feel:" .. body) == nil, "import refused: " .. body:gsub("\n", "\\n"))
end
-- (deep nesting: refused at once, no stack overflow)
check(P.Parse(string.rep("{", 100000) .. string.rep("}", 100000)) == nil, "a very deep nest: refused")
check(type(P.Parse(string.rep("{", 50) .. string.rep("}", 50))) == "table", "a deep nest: read")

-- 4. Real profiles: every Feel and Controls profile in a SavedVariables file (read only)
local real = 0
local fh = io.open(svPath, "rb")
if fh then
    local src = fh:read("*a")
    fh:close()
    local env = {}
    local fn = assert(loadstring(src, "=SavedVariables"))
    setfenv(fn, env)
    fn()
    if type(env.GamepadCompanionHapticsDB) == "table" and type(env.GamepadCompanionHapticsDB.profiles) == "table" then
        GamepadCompanionHapticsDB = env.GamepadCompanionHapticsDB
        local names = {}
        for _, kind in ipairs({ "feel", "controls" }) do
            for name in pairs(P.DB()[kind]) do names[#names + 1] = { kind, name } end
        end
        for _, kn in ipairs(names) do
            RoundTrip(kn[1], kn[2], "real " .. kn[1] .. " #" .. (real + 1))
            real = real + 1
        end
    end
end

if failures > 0 then io.write(failures, " failures of ", checks, "\n"); os.exit(1) end
io.write("ProfileImport: ", checks, " checks, 0 failures (", real, " real profiles", fh and "" or ", no SavedVariables file", ")\n")
