if type(getgenv) ~= "function" then
    getgenv = function()
        return _G
    end
end

if not game:IsLoaded() then
    game.Loaded:Wait()
end

local CONFIG = {
    Folder = "DUMP MX",
    AutoStartSpy = true,
    Options = { Decompile = true, Modules = true, Getters = true, Environments = true, Memory = true, RemoteMap = true, AntiCheat = true },
    BundlePartBytes = 700000,
    BundleSourceBudget = 3000000,
    BundleSourceCap = 150000,
    BriefRemoteSamples = 2,
    MapContainerChildren = 40,
    DecompileTimeout = 10,
    DecompileRetryTimeout = 30,
    RequireTimeout = 5,
    InvokeTimeout = 5,
    TreeRepeatCollapse = 12,
    TreeMaxInstances = 250000,
    SerializeDepth = 6,
    SerializeMaxEntries = 80,
    ValueDepth = 10,
    ValueMaxEntries = 800,
    YieldEvery = 300,
    IncludeBindables = true,
    ListLimit = 4000,
    CallSiteLimitPerScript = 60,
    GCMinMatch = 3,
    GCMaxTables = 40,
    SpyMaxLogsPerRemote = 10,
    SpyMaxVariantKeys = 300,
    ACMonitor = true,
    ACMonitorMaxEvents = 400,
    ACJumpStuds = 25,
    ACSpeedFactor = 1.6,
    ACFlySeconds = 1.5,
    SpyInspectLimit = 1500,
    SpyStackSamples = 25,
    SpyTimingSamples = 60,
    RemoteUseSamples = 4,
    ACLinesPerCategory = 12,
    ACMaxHitsPerCategory = 200,
    ACNameLimit = 200,
    ACScoreCapPerCategory = 3,
    ACGcSeconds = 20,
    WatcherPerSignal = 20,
    SpyIgnoreDuplicateArgs = true,
    SpyLogOwnCalls = false,
    SpyIgnore = {},
    SkipServices = {
        CoreGui = true,
        CorePackages = true,
        RobloxPluginGuiService = true,
        NetworkClient = true,
        Stats = true,
    },
    GetterAllow = { "^get", "state", "data", "info", "stats", "profile", "inventory", "fetch" },
    GetterDeny = {
        "buy", "purchase", "claim", "collect", "sell", "equip", "rebirth", "open", "spin",
        "reward", "teleport", "trade", "delete", "remove", "gift", "redeem", "craft",
    },
    GCKeywords = {
        "coins", "cash", "gold", "gems", "money", "wins", "rebirths", "level", "exp", "xp",
        "inventory", "pets", "eggs", "items", "stats", "data", "settings", "equipped",
        "owned", "ownedpets", "ownedauras", "ownedpasses", "trophies", "kills", "deaths",
        "multiplier", "luck", "chakra", "eyes", "zone", "quests", "codes",
    },
}

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ReplicatedFirst = game:GetService("ReplicatedFirst")
local CollectionService = game:GetService("CollectionService")
local MarketplaceService = game:GetService("MarketplaceService")
local UserInputService = game:GetService("UserInputService")
local CoreGui = game:GetService("CoreGui")
local CorePackages = game:GetService("CorePackages")
local env = getgenv()

repeat
    task.wait()
until Players.LocalPlayer
local LocalPlayer = Players.LocalPlayer

if type(env.MeowXDump) == "table" and type(env.MeowXDump.Destroy) == "function" then
    pcall(env.MeowXDump.Destroy)
end

local HAS_WRITE = type(writefile) == "function"
local HAS_APPEND = type(appendfile) == "function"
local newClosure = type(newcclosure) == "function" and newcclosure or function(f)
    return f
end

local NETWORK_CLASS = { RemoteEvent = true, RemoteFunction = true, UnreliableRemoteEvent = true }
local REMOTE_CLASS = {
    RemoteEvent = true,
    RemoteFunction = true,
    UnreliableRemoteEvent = true,
    BindableEvent = true,
    BindableFunction = true,
}
local SPY_METHODS = { FireServer = true, InvokeServer = true, fireServer = true, invokeServer = true }
local KEYWORDS = {}
for _, word in ipairs({
    "and", "break", "do", "else", "elseif", "end", "false", "for", "function", "if", "in",
    "local", "nil", "not", "or", "repeat", "return", "then", "true", "until", "while", "continue",
}) do
    KEYWORDS[word] = true
end

local state = {
    alive = true,
    busy = false,
    cancel = false,
    spyOn = false,
    current = nil,
    writeFailures = 0,
}
local connections = {}
local ui = {}
local report, errors = {}, {}
local lastPayload = setmetatable({}, { __mode = "k" })
local findings = {
    scripts = {},
    remoteRefs = {},
    modules = {},
    flags = {},
    interact = nil,
    map = nil,
    bundle = nil,
}

local function setStatus(text, fraction)
    if ui.status and ui.status.Parent then
        ui.status.Text = tostring(text)
    end
    if fraction and ui.bar and ui.bar.Parent then
        ui.bar.Size = UDim2.new(math.clamp(fraction, 0, 1), 0, 1, 0)
    end
end

local function globalFn(name)
    local value = env[name]
    if value == nil then
        local ok, scope = pcall(getfenv)
        if ok and type(scope) == "table" then
            value = scope[name]
        end
    end
    return value
end

local function safeName(text, limit)
    local cleaned = tostring(text):gsub("[^%w_%-%.]", "_")
    return cleaned:sub(1, limit or 80)
end

local function trim(text)
    return (text:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function prop(inst, name)
    local ok, value = pcall(function()
        return inst[name]
    end)
    if ok then
        return value
    end
    return nil
end

local gameName = "Game"
do
    local ok, info = pcall(function()
        return MarketplaceService:GetProductInfo(game.PlaceId)
    end)
    if ok and type(info) == "table" and info.Name then
        gameName = info.Name
    end
end

local ROOT = CONFIG.Folder .. "/" .. safeName(gameName, 40) .. "_" .. tostring(game.PlaceId)

local function ensureFolder(path)
    if type(makefolder) ~= "function" then
        return
    end
    if type(isfolder) == "function" and isfolder(path) then
        return
    end
    pcall(makefolder, path)
end

ensureFolder(CONFIG.Folder)
ensureFolder(ROOT)
ensureFolder(ROOT .. "/ServiceTrees")
ensureFolder(ROOT .. "/Scripts")
ensureFolder(ROOT .. "/RemoteSpy")

local function newWriter(relativePath)
    local path = ROOT .. "/" .. relativePath
    local buffer, started = {}, false
    local writer = { path = path, lines = 0 }

    function writer:flush()
        if #buffer == 0 then
            return
        end
        local chunk = table.concat(buffer, "\n") .. "\n"
        buffer = {}
        if not HAS_WRITE then
            return
        end
        local ok
        if not started then
            ok = pcall(writefile, path, chunk)
            started = true
        elseif HAS_APPEND then
            ok = pcall(appendfile, path, chunk)
        else
            local okRead, old = pcall(readfile, path)
            ok = pcall(writefile, path, (okRead and old or "") .. chunk)
        end
        if not ok then
            state.writeFailures = state.writeFailures + 1
        end
    end

    function writer:line(text)
        buffer[#buffer + 1] = text
        self.lines = self.lines + 1
        if #buffer >= 1000 then
            self:flush()
        end
    end

    function writer:close()
        self:flush()
        if not started and HAS_WRITE then
            pcall(writefile, path, "")
            started = true
        end
        return path
    end

    return writer
end

local ESCAPES = { ["\n"] = "\\n", ["\r"] = "\\r", ["\t"] = "\\t", ['"'] = '\\"', ["\\"] = "\\\\" }

local function quote(value, limit)
    local text = tostring(value)
    local extra = ""
    limit = limit or 400
    if #text > limit then
        extra = string.format("...(+%d)", #text - limit)
        text = text:sub(1, limit)
    end
    text = text:gsub('[%c"\\]', function(char)
        return ESCAPES[char] or string.format("\\%03d", char:byte())
    end)
    return '"' .. text .. '"' .. extra
end

local function formatNumber(n)
    if n ~= n then
        return "0/0"
    elseif n == math.huge then
        return "math.huge"
    elseif n == -math.huge then
        return "-math.huge"
    end
    if n == math.floor(n) and math.abs(n) < 1e15 then
        return string.format("%d", n)
    end
    return string.format("%.14g", n)
end

local function fullName(inst)
    local ok, name = pcall(inst.GetFullName, inst)
    return ok and name or tostring(inst)
end

local function getClass(obj)
    return obj.ClassName
end

local function luaPath(inst)
    if inst == game then
        return "game"
    end
    local chain, current = {}, inst
    while current and current ~= game do
        table.insert(chain, 1, current)
        current = current.Parent
    end
    if current ~= game or #chain == 0 then
        return "nil --[[" .. tostring(inst.Name) .. "]]"
    end
    local first = chain[1]
    local expression, startIndex
    if first == workspace then
        expression, startIndex = "workspace", 2
    elseif first == Players and chain[2] == LocalPlayer then
        expression, startIndex = 'game:GetService("Players").LocalPlayer', 3
    else
        expression, startIndex = 'game:GetService("' .. first.ClassName .. '")', 2
    end
    for i = startIndex, #chain do
        local name = chain[i].Name
        if name:match("^[%a_][%w_]*$") and not KEYWORDS[name] then
            expression = expression .. "." .. name
        else
            expression = expression .. "[" .. quote(name, 200) .. "]"
        end
    end
    return expression
end

local function describeFunction(f)
    local okName, name = pcall(debug.info, f, "n")
    local okSource, source, line = pcall(debug.info, f, "sl")
    local label = (okName and type(name) == "string" and name ~= "") and name or "anonymous"
    if okSource and source then
        return string.format("function<%s> @%s:%s", label, tostring(source), tostring(line))
    end
    return "function<" .. label .. ">"
end

local SCALARS = {}
SCALARS["string"] = function(v, lua)
    return quote(v, lua and 4000 or 400)
end
SCALARS["number"] = function(v)
    return formatNumber(v)
end
SCALARS["boolean"] = function(v)
    return tostring(v)
end
SCALARS["nil"] = function()
    return "nil"
end
SCALARS["Vector3"] = function(v)
    return string.format("Vector3.new(%s, %s, %s)", formatNumber(v.X), formatNumber(v.Y), formatNumber(v.Z))
end
SCALARS["Vector2"] = function(v)
    return string.format("Vector2.new(%s, %s)", formatNumber(v.X), formatNumber(v.Y))
end
SCALARS["Vector3int16"] = function(v)
    return string.format("Vector3int16.new(%d, %d, %d)", v.X, v.Y, v.Z)
end
SCALARS["Vector2int16"] = function(v)
    return string.format("Vector2int16.new(%d, %d)", v.X, v.Y)
end
SCALARS["CFrame"] = function(v)
    local components = { v:GetComponents() }
    for i = 1, #components do
        components[i] = formatNumber(components[i])
    end
    return "CFrame.new(" .. table.concat(components, ", ") .. ")"
end
SCALARS["Color3"] = function(v)
    return string.format("Color3.new(%s, %s, %s)", formatNumber(v.R), formatNumber(v.G), formatNumber(v.B))
end
SCALARS["UDim2"] = function(v)
    return string.format(
        "UDim2.new(%s, %s, %s, %s)",
        formatNumber(v.X.Scale), formatNumber(v.X.Offset), formatNumber(v.Y.Scale), formatNumber(v.Y.Offset)
    )
end
SCALARS["UDim"] = function(v)
    return string.format("UDim.new(%s, %s)", formatNumber(v.Scale), formatNumber(v.Offset))
end
SCALARS["BrickColor"] = function(v)
    return "BrickColor.new(" .. quote(v.Name) .. ")"
end
SCALARS["Rect"] = function(v)
    return string.format(
        "Rect.new(%s, %s, %s, %s)",
        formatNumber(v.Min.X), formatNumber(v.Min.Y), formatNumber(v.Max.X), formatNumber(v.Max.Y)
    )
end
SCALARS["Ray"] = function(v)
    return string.format(
        "Ray.new(Vector3.new(%s, %s, %s), Vector3.new(%s, %s, %s))",
        formatNumber(v.Origin.X), formatNumber(v.Origin.Y), formatNumber(v.Origin.Z),
        formatNumber(v.Direction.X), formatNumber(v.Direction.Y), formatNumber(v.Direction.Z)
    )
end
SCALARS["NumberRange"] = function(v)
    return string.format("NumberRange.new(%s, %s)", formatNumber(v.Min), formatNumber(v.Max))
end
SCALARS["NumberSequence"] = function(v)
    local points = {}
    for i, k in ipairs(v.Keypoints) do
        points[i] = string.format(
            "NumberSequenceKeypoint.new(%s, %s, %s)", formatNumber(k.Time), formatNumber(k.Value), formatNumber(k.Envelope)
        )
    end
    return "NumberSequence.new({" .. table.concat(points, ", ") .. "})"
end
SCALARS["ColorSequence"] = function(v)
    local points = {}
    for i, k in ipairs(v.Keypoints) do
        points[i] = string.format(
            "ColorSequenceKeypoint.new(%s, Color3.new(%s, %s, %s))",
            formatNumber(k.Time), formatNumber(k.Value.R), formatNumber(k.Value.G), formatNumber(k.Value.B)
        )
    end
    return "ColorSequence.new({" .. table.concat(points, ", ") .. "})"
end
SCALARS["TweenInfo"] = function(v)
    return string.format(
        "TweenInfo.new(%s, %s, %s, %s, %s, %s)",
        formatNumber(v.Time), tostring(v.EasingStyle), tostring(v.EasingDirection),
        formatNumber(v.RepeatCount), tostring(v.Reverses), formatNumber(v.DelayTime)
    )
end
SCALARS["EnumItem"] = function(v)
    return tostring(v)
end
SCALARS["Enum"] = function(v)
    return tostring(v)
end
SCALARS["DateTime"] = function(v)
    return string.format("DateTime.fromUnixTimestampMillis(%d)", v.UnixTimestampMillis)
end
SCALARS["buffer"] = function(v)
    local ok, length = pcall(function()
        return buffer.len(v)
    end)
    return "<buffer " .. (ok and length or "?") .. " byte>"
end
SCALARS["thread"] = function()
    return "<thread>"
end
SCALARS["RBXScriptSignal"] = function()
    return "<signal>"
end
SCALARS["RBXScriptConnection"] = function()
    return "<connection>"
end

local serialize

local function serializeTable(t, depth, seen, lua)
    local length = #t
    local total = 0
    for _ in pairs(t) do
        total = total + 1
        if total > CONFIG.SerializeMaxEntries then
            break
        end
    end
    local parts = {}
    if length > 0 and total == length then
        for i = 1, math.min(length, CONFIG.SerializeMaxEntries) do
            parts[#parts + 1] = serialize(t[i], depth + 1, seen, lua)
        end
        if length > CONFIG.SerializeMaxEntries then
            parts[#parts + 1] = "..."
        end
    else
        local count = 0
        for key, value in pairs(t) do
            count = count + 1
            if count > CONFIG.SerializeMaxEntries then
                parts[#parts + 1] = "..."
                break
            end
            local keyText
            if type(key) == "string" and key:match("^[%a_][%w_]*$") and not KEYWORDS[key] then
                keyText = key
            else
                keyText = "[" .. serialize(key, depth + 1, seen, lua) .. "]"
            end
            parts[#parts + 1] = keyText .. " = " .. serialize(value, depth + 1, seen, lua)
        end
    end
    return "{" .. table.concat(parts, ", ") .. "}"
end

serialize = function(value, depth, seen, lua)
    depth = depth or 0
    seen = seen or {}
    local kind = typeof(value)
    local handler = SCALARS[kind]
    if handler then
        local ok, result = pcall(handler, value, lua)
        if ok then
            return result
        end
        return "<" .. kind .. ">"
    end
    if kind == "Instance" then
        if lua then
            return luaPath(value)
        end
        local ok, class = pcall(getClass, value)
        return "<" .. (ok and class or "Instance") .. ":" .. fullName(value) .. ">"
    elseif kind == "function" then
        return lua and "nil" or describeFunction(value)
    elseif kind == "table" then
        if seen[value] then
            return "<cycle>"
        end
        if depth >= CONFIG.SerializeDepth then
            return "{...}"
        end
        seen[value] = true
        local ok, result = pcall(serializeTable, value, depth, seen, lua)
        seen[value] = nil
        return ok and result or "<table>"
    end
    return "<" .. kind .. " " .. tostring(value) .. ">"
end

local function dumpValue(writer, label, value, depth, seen, indent)
    indent = indent or ""
    if typeof(value) ~= "table" then
        writer:line(indent .. label .. " = " .. serialize(value, 0, nil, false))
        return
    end
    if seen[value] then
        writer:line(indent .. label .. " = <cycle>")
        return
    end
    if depth >= CONFIG.ValueDepth then
        writer:line(indent .. label .. " = {... depth limit}")
        return
    end
    seen[value] = true
    local keys = {}
    for key in pairs(value) do
        keys[#keys + 1] = key
    end
    table.sort(keys, function(a, b)
        local ta, tb = type(a), type(b)
        if ta ~= tb then
            return ta < tb
        end
        if ta == "number" or ta == "string" then
            return a < b
        end
        return tostring(a) < tostring(b)
    end)
    writer:line(indent .. label .. " = { -- " .. #keys .. " entries")
    for i, key in ipairs(keys) do
        if i > CONFIG.ValueMaxEntries then
            writer:line(indent .. "  ... (" .. (#keys - CONFIG.ValueMaxEntries) .. " more entries)")
            break
        end
        local keyLabel = "[" .. serialize(key, 0, nil, false) .. "]"
        dumpValue(writer, keyLabel, value[key], depth + 1, seen, indent .. "  ")
    end
    writer:line(indent .. "}")
    seen[value] = nil
end

local function callWithTimeout(timeout, fn, ...)
    local args = table.pack(...)
    local finished, success, results = false, false, nil
    task.spawn(function()
        local packed = table.pack(pcall(fn, table.unpack(args, 1, args.n)))
        success = packed[1]
        results = table.pack(table.unpack(packed, 2, packed.n))
        finished = true
    end)
    local startedAt = os.clock()
    while not finished and os.clock() - startedAt < timeout do
        task.wait(0.05)
    end
    return finished, success, results
end

local function pace(index, every)
    if index % (every or CONFIG.YieldEvery) == 0 then
        task.wait()
    end
end

local function eachService(fn)
    for _, service in ipairs(game:GetChildren()) do
        if state.cancel then
            return
        end
        if not CONFIG.SkipServices[service.ClassName] then
            fn(service)
        end
    end
end

local function eachDescendant(root, fn)
    local ok, list = pcall(function()
        return root:GetDescendants()
    end)
    if not ok then
        return
    end
    for index, inst in ipairs(list) do
        if state.cancel then
            return
        end
        fn(inst, index)
        pace(index, 2000)
    end
end

local function collectRemotes(includeBindables)
    local result = {}
    eachService(function(service)
        eachDescendant(service, function(inst)
            local class = inst.ClassName
            if REMOTE_CLASS[class] and (includeBindables or NETWORK_CLASS[class]) then
                result[#result + 1] = inst
            end
        end)
    end)
    return result
end

local function addReport(name, writer, extra)
    report[#report + 1] = string.format("%-46s %8d lines  %s", name, writer and writer.lines or 0, extra or "")
end

local function runTask(item)
    local ok, err = pcall(item.run)
    if not ok then
        errors[#errors + 1] = item.label .. ": " .. tostring(err)
    end
    return ok
end

local EXTRA_PROPS = {
    { "ValueBase", { "Value" } },
    { "TextLabel", { "Text" } },
    { "TextButton", { "Text" } },
    { "TextBox", { "Text" } },
    { "ImageLabel", { "Image" } },
    { "ImageButton", { "Image" } },
    { "GuiObject", { "Visible" } },
    { "LayerCollector", { "Enabled" } },
    { "BasePart", { "Position", "Size", "Anchored", "CanCollide", "CanTouch", "Transparency" } },
    { "ProximityPrompt", { "ActionText", "ObjectText", "HoldDuration", "MaxActivationDistance", "Enabled", "RequiresLineOfSight" } },
    { "ClickDetector", { "MaxActivationDistance" } },
    { "Humanoid", { "Health", "MaxHealth", "WalkSpeed", "JumpPower", "JumpHeight" } },
    { "Model", { "PrimaryPart" } },
    { "Sound", { "SoundId" } },
    { "Script", { "Enabled" } },
    { "LocalScript", { "Enabled" } },
    { "Tool", { "Enabled" } },
    { "Animation", { "AnimationId" } },
    { "Decal", { "Texture" } },
    { "Texture", { "Texture" } },
    { "MeshPart", { "MeshId" } },
    { "SpecialMesh", { "MeshId" } },
}

local function describe(inst)
    local parts = { inst.ClassName .. " " .. quote(inst.Name, 120) }
    for _, entry in ipairs(EXTRA_PROPS) do
        if inst:IsA(entry[1]) then
            for _, name in ipairs(entry[2]) do
                local ok, value = pcall(function()
                    return inst[name]
                end)
                if ok then
                    parts[#parts + 1] = name .. "=" .. serialize(value, 0, nil, false)
                end
            end
        end
    end
    local okA, attributes = pcall(inst.GetAttributes, inst)
    if okA and next(attributes) then
        parts[#parts + 1] = "attrs=" .. serialize(attributes, 0, nil, false)
    end
    local okT, tags = pcall(CollectionService.GetTags, CollectionService, inst)
    if okT and #tags > 0 then
        parts[#parts + 1] = "tags=" .. serialize(tags, 0, nil, false)
    end
    return table.concat(parts, "  ")
end

local function dumpTree(root, writer)
    local written = 0
    local stack = { { root, 0 } }
    while #stack > 0 do
        if state.cancel then
            break
        end
        if written >= CONFIG.TreeMaxInstances then
            writer:line("... cut off at " .. CONFIG.TreeMaxInstances .. " instances")
            break
        end
        local item = table.remove(stack)
        local inst, depth = item[1], item[2]
        local indent = string.rep("  ", depth)
        local okLine, line = pcall(describe, inst)
        writer:line(indent .. (okLine and line or ("? " .. tostring(inst))))
        written = written + 1
        local okChildren, children = pcall(inst.GetChildren, inst)
        if okChildren then
            local kept, collapsed, order, counts = {}, {}, {}, {}
            for _, child in ipairs(children) do
                local signature = child.ClassName .. "\0" .. child.Name
                local n = (counts[signature] or 0) + 1
                counts[signature] = n
                if n <= CONFIG.TreeRepeatCollapse or #child:GetChildren() > 0 then
                    kept[#kept + 1] = child
                else
                    if not collapsed[signature] then
                        collapsed[signature] = { class = child.ClassName, name = child.Name, count = 0 }
                        order[#order + 1] = signature
                    end
                    collapsed[signature].count = collapsed[signature].count + 1
                end
            end
            for _, signature in ipairs(order) do
                local entry = collapsed[signature]
                writer:line(indent .. "  [collapsed] +" .. entry.count .. " " .. entry.class .. " " .. quote(entry.name, 80))
            end
            for i = #kept, 1, -1 do
                stack[#stack + 1] = { kept[i], depth + 1 }
            end
        end
        pace(written)
    end
    return written
end

local CAPABILITIES = {
    { "File", { "writefile", "appendfile", "readfile", "makefolder", "isfolder", "isfile", "listfiles", "delfile" } },
    { "Hook", { "hookfunction", "hookmetamethod", "newcclosure", "checkcaller", "getnamecallmethod", "setnamecallmethod", "getrawmetatable", "setreadonly", "restorefunction" } },
    { "Inspection", { "getgc", "getconnections", "getscripts", "getloadedmodules", "getnilinstances", "getinstances", "getsenv", "getrenv", "getgenv", "getupvalues", "getconstants", "getcallingscript", "getscriptclosure", "decompile", "saveinstance", "getfflag" } },
    { "Interaction", { "firesignal", "fireclickdetector", "fireproximityprompt", "firetouchinterest", "setclipboard", "request", "http_request", "queue_on_teleport", "gethui", "cloneref", "compareinstances", "isexecutorclosure", "identifyexecutor", "Drawing" } },
}

local function dumpGameInfo()
    local writer = newWriter("01_GameInfo.txt")
    local okInfo, info = pcall(function()
        return MarketplaceService:GetProductInfo(game.PlaceId)
    end)
    local okExec, execName, execVersion = pcall(identifyexecutor)
    writer:line("dump time        : " .. os.date("%Y-%m-%d %H:%M:%S"))
    writer:line("game name        : " .. gameName)
    writer:line("PlaceId          : " .. tostring(game.PlaceId))
    writer:line("GameId           : " .. tostring(game.GameId))
    writer:line("PlaceVersion     : " .. tostring(game.PlaceVersion))
    writer:line("JobId            : " .. tostring(game.JobId))
    writer:line("PrivateServerId  : " .. tostring(game.PrivateServerId))
    writer:line("executor         : " .. (okExec and (tostring(execName) .. " " .. tostring(execVersion or "")) or "unknown"))
    if okInfo and type(info) == "table" then
        writer:line("creator          : " .. tostring(info.Creator and info.Creator.Name))
        writer:line("last update      : " .. tostring(info.Updated))
        writer:line("description      : " .. quote(info.Description or "", 600))
    end
    writer:line("Gravity          : " .. tostring(workspace.Gravity))
    writer:line("StreamingEnabled : " .. tostring(workspace.StreamingEnabled))
    writer:line("")
    writer:line("[LocalPlayer]")
    writer:line("Name             : " .. LocalPlayer.Name)
    writer:line("DisplayName      : " .. LocalPlayer.DisplayName)
    writer:line("UserId           : " .. tostring(LocalPlayer.UserId))
    writer:line("AccountAge       : " .. tostring(LocalPlayer.AccountAge))
    writer:line("Team             : " .. tostring(LocalPlayer.Team))
    writer:line("Character        : " .. (LocalPlayer.Character and fullName(LocalPlayer.Character) or "nil"))
    dumpValue(writer, "Attributes", LocalPlayer:GetAttributes(), 0, {})
    local stats = LocalPlayer:FindFirstChild("leaderstats")
    if stats then
        writer:line("")
        writer:line("[leaderstats]")
        for _, child in ipairs(stats:GetChildren()) do
            writer:line(string.format("  %-24s %-14s %s", child.Name, child.ClassName, serialize(prop(child, "Value"), 0, nil, false)))
        end
    end
    writer:line("")
    writer:line("[players in server: " .. #Players:GetPlayers() .. "]")
    for _, player in ipairs(Players:GetPlayers()) do
        writer:line(string.format("  %-24s %-24s %d", player.Name, player.DisplayName, player.UserId))
    end
    writer:line("")
    writer:line("[Service]")
    for _, service in ipairs(game:GetChildren()) do
        local ok, count = pcall(function()
            return #service:GetDescendants()
        end)
        writer:line(string.format("  %-30s %s", service.ClassName, ok and (count .. " descendants") or "not accessible"))
    end
    writer:line("")
    writer:line("[CollectionService Tags]")
    for _, tag in ipairs(CollectionService:GetAllTags()) do
        writer:line("  " .. tag .. " = " .. #CollectionService:GetTagged(tag))
    end
    addReport("01_GameInfo.txt", writer)
    writer:close()
end

local function dumpCapabilities()
    local writer = newWriter("02_ExecutorCapabilities.txt")
    local available, missing = 0, 0
    for _, group in ipairs(CAPABILITIES) do
        writer:line("[" .. group[1] .. "]")
        for _, name in ipairs(group[2]) do
            local value = globalFn(name)
            local kind = type(value)
            local status = "missing"
            if kind == "function" or kind == "table" then
                status = "available (" .. kind .. ")"
                available = available + 1
            else
                missing = missing + 1
            end
            writer:line(string.format("  %-24s %s", name, status))
        end
        writer:line("")
    end
    writer:line("available: " .. available .. "  missing: " .. missing)
    addReport("02_ExecutorCapabilities.txt", writer)
    writer:close()
end

local function dumpRemotes()
    local writer = newWriter("03_Remotes.txt")
    local entries = {}
    for _, inst in ipairs(collectRemotes(CONFIG.IncludeBindables)) do
        entries[#entries + 1] = { path = fullName(inst), inst = inst }
    end
    table.sort(entries, function(a, b)
        return a.path < b.path
    end)
    local perClass, perName = {}, {}
    for _, entry in ipairs(entries) do
        local class = entry.inst.ClassName
        perClass[class] = (perClass[class] or 0) + 1
        perName[entry.inst.Name] = (perName[entry.inst.Name] or 0) + 1
        local usage = ":FireServer()"
        if class:find("Function") then
            usage = class:find("Bindable") and ":Invoke()" or ":InvokeServer()"
        elseif class:find("Bindable") then
            usage = ":Fire()"
        end
        writer:line(string.format("%-22s %s", class, luaPath(entry.inst) .. usage))
    end
    writer:line("")
    writer:line("[summary]")
    for class, count in pairs(perClass) do
        writer:line(string.format("  %-24s %d", class, count))
    end
    writer:line("  total                    " .. #entries)
    local duplicates = {}
    for name, count in pairs(perName) do
        if count > 1 then
            duplicates[#duplicates + 1] = name .. " x" .. count
        end
    end
    table.sort(duplicates)
    if #duplicates > 0 then
        writer:line("")
        writer:line("[duplicate remote names]")
        for _, text in ipairs(duplicates) do
            writer:line("  " .. text)
        end
    end
    if type(getnilinstances) == "function" then
        writer:line("")
        writer:line("[remotes with nil parent]")
        local ok, list = pcall(getnilinstances)
        if ok then
            local shown = 0
            for _, inst in ipairs(list) do
                local okClass, class = pcall(getClass, inst)
                if okClass and REMOTE_CLASS[class] then
                    shown = shown + 1
                    writer:line(string.format("  %-22s %s", class, quote(inst.Name, 120)))
                end
            end
            writer:line("  total: " .. shown)
        end
    end
    addReport("03_Remotes.txt", writer, "(" .. #entries .. " remotes)")
    writer:close()
end

local function dumpPlayerState()
    local writer = newWriter("04_PlayerState.txt")
    writer:line("[LocalPlayer]")
    for _, child in ipairs(LocalPlayer:GetChildren()) do
        if child.Name ~= "PlayerGui" and child.Name ~= "PlayerScripts" then
            dumpTree(child, writer)
        end
    end
    writer:line("")
    writer:line("[Character]")
    if LocalPlayer.Character then
        dumpTree(LocalPlayer.Character, writer)
    else
        writer:line("character not spawned yet")
    end
    writer:line("")
    writer:line("[last RemoteEvent payload server -> client]")
    local any = false
    for remote, args in pairs(lastPayload) do
        any = true
        writer:line("-- " .. luaPath(remote))
        for i = 1, args.n do
            dumpValue(writer, "arg" .. i, args[i], 0, {}, "  ")
        end
    end
    if not any then
        writer:line("no payload yet, enable remote spy, play for a bit, then re-run this section")
    end
    addReport("04_PlayerState.txt", writer)
    writer:close()
end

local function isGetter(name)
    local lower = name:lower()
    for _, denied in ipairs(CONFIG.GetterDeny) do
        if lower:find(denied, 1, true) then
            return false
        end
    end
    for _, allowed in ipairs(CONFIG.GetterAllow) do
        if lower:find(allowed) then
            return true
        end
    end
    return false
end

local function dumpStateGetters()
    local writer = newWriter("05_StateGetters.txt")
    local called = 0
    for _, remote in ipairs(collectRemotes(false)) do
        if state.cancel then
            break
        end
        if remote:IsA("RemoteFunction") and isGetter(remote.Name) then
            called = called + 1
            setStatus("InvokeServer: " .. remote.Name)
            writer:line("")
            writer:line("---- " .. luaPath(remote) .. ":InvokeServer()")
            local finished, success, results = callWithTimeout(CONFIG.InvokeTimeout, function()
                return remote:InvokeServer()
            end)
            if not finished then
                writer:line("timeout")
            elseif not success then
                writer:line("error: " .. tostring(results[1]))
            elseif results.n == 0 then
                writer:line("no return value")
            else
                for i = 1, results.n do
                    dumpValue(writer, "return" .. i, results[i], 0, {})
                end
            end
        end
    end
    if called == 0 then
        writer:line("no RemoteFunction getter matched the filter")
    end
    addReport("05_StateGetters.txt", writer, "(" .. called .. " called)")
    writer:close()
end

local function isShown(obj, root)
    local current = obj
    while current and current ~= root do
        if current:IsA("GuiObject") and not current.Visible then
            return false
        end
        if current:IsA("LayerCollector") and not current.Enabled then
            return false
        end
        current = current.Parent
    end
    return true
end

local function connectionCount(button)
    if type(getconnections) ~= "function" then
        return nil
    end
    local total = 0
    for _, signalName in ipairs({ "MouseButton1Click", "Activated", "MouseButton1Down" }) do
        local ok, list = pcall(function()
            return getconnections(button[signalName])
        end)
        if ok and type(list) == "table" then
            total = total + #list
        end
    end
    return total
end

local function dumpGui()
    local writer = newWriter("06_GuiTexts.txt")
    local playerGui = LocalPlayer:FindFirstChildOfClass("PlayerGui")
    if not playerGui then
        writer:line("PlayerGui not found")
        addReport("06_GuiTexts.txt", writer)
        writer:close()
        return
    end
    writer:line("[ScreenGui]")
    for _, gui in ipairs(playerGui:GetChildren()) do
        if gui:IsA("LayerCollector") then
            writer:line(string.format("  %-32s Enabled=%s DisplayOrder=%s", gui.Name, tostring(prop(gui, "Enabled")), tostring(prop(gui, "DisplayOrder"))))
        end
    end
    writer:line("")
    writer:line("[text and buttons]")
    local texts, buttons = 0, 0
    eachDescendant(playerGui, function(inst)
        local shown = isShown(inst, playerGui) and "visible" or "hidden "
        if inst:IsA("GuiButton") then
            buttons = buttons + 1
            local count = connectionCount(inst)
            local content = inst:IsA("TextButton") and ("Text=" .. quote(prop(inst, "Text"), 200)) or ("Image=" .. quote(prop(inst, "Image"), 120))
            writer:line(string.format("[%s] [button conn=%s] %s  %s", shown, count and tostring(count) or "?", fullName(inst), content))
        elseif inst:IsA("TextLabel") or inst:IsA("TextBox") then
            texts = texts + 1
            local extra = inst:IsA("TextBox") and ("  Placeholder=" .. quote(prop(inst, "PlaceholderText"), 120)) or ""
            writer:line(string.format("[%s] [text] %s  Text=%s%s", shown, fullName(inst), quote(prop(inst, "Text"), 300), extra))
        end
    end)
    addReport("06_GuiTexts.txt", writer, "(" .. texts .. " texts, " .. buttons .. " buttons)")
    writer:close()
end

local function positionOf(inst)
    local parent = inst.Parent
    if inst:IsA("BasePart") then
        return inst.Position
    end
    if parent then
        if parent:IsA("BasePart") then
            return parent.Position
        elseif parent:IsA("Attachment") then
            return parent.WorldPosition
        elseif parent:IsA("Model") then
            local ok, pivot = pcall(function()
                return parent:GetPivot().Position
            end)
            if ok then
                return pivot
            end
        end
    end
    return nil
end

local function dumpInteractables()
    local writer = newWriter("07_Interactables.txt")
    local prompts, clicks, touches, npcs = {}, {}, {}, {}
    eachService(function(service)
        eachDescendant(service, function(inst)
            local class = inst.ClassName
            if class == "ProximityPrompt" and #prompts < CONFIG.ListLimit then
                local ok, line = pcall(function()
                    return string.format(
                        "%s  Action=%s Object=%s Hold=%s Distance=%s Enabled=%s LOS=%s Pos=%s",
                        fullName(inst), quote(inst.ActionText, 80), quote(inst.ObjectText, 80), formatNumber(inst.HoldDuration),
                        formatNumber(inst.MaxActivationDistance), tostring(inst.Enabled), tostring(inst.RequiresLineOfSight),
                        serialize(positionOf(inst), 0, nil, true)
                    )
                end)
                prompts[#prompts + 1] = ok and line or fullName(inst)
            elseif class == "ClickDetector" and #clicks < CONFIG.ListLimit then
                clicks[#clicks + 1] = string.format("%s  Distance=%s Pos=%s", fullName(inst), formatNumber(inst.MaxActivationDistance), serialize(positionOf(inst), 0, nil, true))
            elseif class == "TouchTransmitter" and #touches < CONFIG.ListLimit then
                touches[#touches + 1] = string.format("%s  Pos=%s", fullName(inst.Parent or inst), serialize(positionOf(inst), 0, nil, true))
            elseif class == "Humanoid" and #npcs < CONFIG.ListLimit then
                local model = inst.Parent
                if model and not Players:GetPlayerFromCharacter(model) then
                    npcs[#npcs + 1] = string.format(
                        "%s  Health=%s/%s WalkSpeed=%s Pos=%s",
                        fullName(model), formatNumber(inst.Health), formatNumber(inst.MaxHealth), formatNumber(inst.WalkSpeed),
                        serialize(positionOf(inst), 0, nil, true)
                    )
                end
            end
        end)
    end)
    local function section(title, list)
        writer:line("[" .. title .. " : " .. #list .. "]")
        for _, line in ipairs(list) do
            writer:line("  " .. line)
        end
        writer:line("")
    end
    section("ProximityPrompt", prompts)
    section("ClickDetector", clicks)
    section("TouchTransmitter", touches)
    section("Humanoid NPC", npcs)
    writer:line("[tagged instances]")
    for _, tag in ipairs(CollectionService:GetAllTags()) do
        local tagged = CollectionService:GetTagged(tag)
        writer:line("  " .. tag .. " = " .. #tagged)
        for i = 1, math.min(#tagged, 15) do
            writer:line("    " .. fullName(tagged[i]))
        end
    end
    findings.interact = {
        prompts = #prompts,
        clicks = #clicks,
        touches = #touches,
        npcs = #npcs,
        promptLines = prompts,
        clickLines = clicks,
        npcLines = npcs,
    }
    addReport("07_Interactables.txt", writer, string.format("(%d prompts, %d clicks, %d touches)", #prompts, #clicks, #touches))
    writer:close()
end

local function dumpServiceTrees()
    eachService(function(service)
        local fileName = "ServiceTrees/" .. safeName(service.ClassName) .. ".txt"
        local writer = newWriter(fileName)
        setStatus("Tree " .. service.ClassName)
        local ok, result = pcall(dumpTree, service, writer)
        if not ok then
            writer:line("ERROR: " .. tostring(result))
        end
        addReport(fileName, writer, ok and ("(" .. tostring(result) .. " instances)") or "")
        writer:close()
        task.wait()
    end)
    local nilList = globalFn("getnilinstances")
    if type(nilList) == "function" and not state.cancel then
        local writer = newWriter("ServiceTrees/_NilInstances.txt")
        local ok, list = pcall(nilList)
        if ok and type(list) == "table" then
            for index, inst in ipairs(list) do
                if index > CONFIG.TreeMaxInstances then
                    break
                end
                local okLine, line = pcall(describe, inst)
                writer:line(okLine and line or tostring(inst))
                pace(index)
            end
        end
        addReport("ServiceTrees/_NilInstances.txt", writer)
        writer:close()
    end
end

local function dumpModules()
    local writer = newWriter("08_Modules.txt")
    local roots = { ReplicatedStorage, ReplicatedFirst }
    for _, name in ipairs({ "StarterPlayer", "StarterGui", "StarterPack" }) do
        local ok, service = pcall(game.GetService, game, name)
        if ok and service then
            roots[#roots + 1] = service
        end
    end
    roots[#roots + 1] = LocalPlayer
    local list, seen = {}, {}
    local function add(inst)
        if typeof(inst) == "Instance" and not seen[inst] and inst:IsA("ModuleScript") then
            local ok, inCore = pcall(function()
                return inst:IsDescendantOf(CoreGui) or inst:IsDescendantOf(CorePackages)
            end)
            if not (ok and inCore) then
                seen[inst] = true
                list[#list + 1] = inst
            end
        end
    end
    for _, root in ipairs(roots) do
        eachDescendant(root, add)
    end
    local loaded = globalFn("getloadedmodules")
    if type(loaded) == "function" then
        pcall(function()
            for _, inst in ipairs(loaded()) do
                add(inst)
            end
        end)
    end
    writer:line("total modules: " .. #list)
    for index, module in ipairs(list) do
        if state.cancel then
            break
        end
        setStatus(string.format("Require %d/%d", index, #list))
        writer:line("")
        writer:line("---- " .. luaPath(module))
        local finished, success, results = callWithTimeout(CONFIG.RequireTimeout, require, module)
        if not finished then
            writer:line("timeout")
        elseif not success then
            writer:line("require failed: " .. tostring(results[1]))
        else
            dumpValue(writer, "return", results[1], 0, {})
            local entryCount = 0
            if type(results[1]) == "table" then
                for _ in pairs(results[1]) do
                    entryCount = entryCount + 1
                end
            end
            findings.modules[#findings.modules + 1] = { path = fullName(module), entries = entryCount, kind = typeof(results[1]) }
        end
        pace(index, 5)
    end
    addReport("08_Modules.txt", writer, "(" .. #list .. " modules)")
    writer:close()
end

local function dumpMemoryScan()
    local writer = newWriter("09_MemoryScan.txt")
    if type(getgc) ~= "function" then
        writer:line("getgc not available in this executor")
        addReport("09_MemoryScan.txt", writer)
        writer:close()
        return
    end
    local ok, objects = pcall(getgc, true)
    if not ok then
        writer:line("getgc failed: " .. tostring(objects))
        addReport("09_MemoryScan.txt", writer)
        writer:close()
        return
    end
    local keywords = {}
    for _, key in ipairs(CONFIG.GCKeywords) do
        keywords[key] = true
    end
    local ignore = { [CONFIG] = true, [env] = true, [state] = true, [ui] = true, [lastPayload] = true }
    local found, scanned = 0, 0
    for index, object in ipairs(objects) do
        if state.cancel or found >= CONFIG.GCMaxTables then
            break
        end
        if type(object) == "table" and not ignore[object] then
            scanned = scanned + 1
            local score = 0
            local okScan = pcall(function()
                for key in pairs(object) do
                    if type(key) == "string" and keywords[key:lower()] then
                        score = score + 1
                        if score >= CONFIG.GCMinMatch then
                            break
                        end
                    end
                end
            end)
            if okScan and score >= CONFIG.GCMinMatch then
                found = found + 1
                writer:line("")
                writer:line("---- table #" .. found)
                dumpValue(writer, "table", object, 0, {})
            end
        end
        pace(index, 4000)
    end
    writer:line("")
    writer:line("gc objects: " .. #objects .. "  tables scanned: " .. scanned .. "  tables matched: " .. found)
    addReport("09_MemoryScan.txt", writer, "(" .. found .. " tables)")
    writer:close()
end

local function collectScripts()
    local list, seen = {}, {}
    local function add(inst)
        if typeof(inst) ~= "Instance" or seen[inst] then
            return
        end
        local okClass, isScript = pcall(function()
            return inst:IsA("LuaSourceContainer")
        end)
        if not (okClass and isScript) then
            return
        end
        local okCore, inCore = pcall(function()
            return inst:IsDescendantOf(CoreGui) or inst:IsDescendantOf(CorePackages)
        end)
        if okCore and inCore then
            return
        end
        seen[inst] = true
        list[#list + 1] = inst
    end
    for _, getter in ipairs({ "getscripts", "getloadedmodules" }) do
        local fn = globalFn(getter)
        if type(fn) == "function" then
            pcall(function()
                for _, inst in ipairs(fn()) do
                    add(inst)
                end
            end)
        end
    end
    eachService(function(service)
        eachDescendant(service, add)
    end)
    return list
end

local function dumpScriptEnvironments()
    local writer = newWriter("10_ScriptEnvironments.txt")
    local getEnv = globalFn("getsenv")
    if type(getEnv) ~= "function" then
        writer:line("getsenv not available in this executor")
        addReport("10_ScriptEnvironments.txt", writer)
        writer:close()
        return
    end
    local getUp = globalFn("getupvalues")
    local getConst = globalFn("getconstants")
    local list = collectScripts()
    local dumped = 0
    for index, inst in ipairs(list) do
        if state.cancel then
            break
        end
        setStatus(string.format("Environment %d/%d", index, #list))
        local ok, senv = pcall(getEnv, inst)
        if ok and type(senv) == "table" then
            dumped = dumped + 1
            writer:line("")
            writer:line("---- " .. fullName(inst))
            local keys = {}
            for key in pairs(senv) do
                keys[#keys + 1] = key
            end
            table.sort(keys, function(a, b)
                return tostring(a) < tostring(b)
            end)
            for i, key in ipairs(keys) do
                if i > CONFIG.ValueMaxEntries then
                    writer:line("  ...")
                    break
                end
                local value = senv[key]
                if type(value) == "function" then
                    writer:line(string.format("  %-28s %s", tostring(key), describeFunction(value)))
                    if type(getUp) == "function" then
                        local okUp, upvalues = pcall(getUp, value)
                        if okUp and type(upvalues) == "table" then
                            local shown = 0
                            for upIndex, upValue in pairs(upvalues) do
                                shown = shown + 1
                                if shown > 12 then
                                    writer:line("      ...")
                                    break
                                end
                                writer:line(string.format("      upvalue[%s] = %s", tostring(upIndex), serialize(upValue, 0, nil, false):sub(1, 240)))
                            end
                        end
                    end
                    if type(getConst) == "function" then
                        local okConst, constants = pcall(getConst, value)
                        if okConst and type(constants) == "table" then
                            local strings = {}
                            for _, constant in pairs(constants) do
                                if type(constant) == "string" and #constant >= 3 and #strings < 25 then
                                    strings[#strings + 1] = quote(constant, 60)
                                end
                            end
                            if #strings > 0 then
                                writer:line("      constants: " .. table.concat(strings, ", "))
                            end
                        end
                    end
                else
                    writer:line(string.format("  %-28s %s", tostring(key), serialize(value, 0, nil, false):sub(1, 300)))
                end
            end
        end
        pace(index, 5)
    end
    writer:line("")
    writer:line("scripts with environment: " .. dumped .. " of " .. #list)
    addReport("10_ScriptEnvironments.txt", writer, "(" .. dumped .. " scripts)")
    writer:close()
end

local MAP_CATEGORIES = {
    { "Collectibles and Drops", { "coin", "cash", "gem", "orb", "drop", "pickup", "collect", "loot", "chest", "crate", "fruit", "star" } },
    { "Egg and Pet", { "egg", "pet", "hatch", "incubat" } },
    { "Shop and NPC", { "shop", "store", "merchant", "vendor", "npc", "seller", "trader", "dealer" } },
    { "Teleport and Zone", { "teleport", "portal", "warp", "zone", "world", "area", "island", "gate", "door", "spawn" } },
    { "Enemy and Boss", { "enemy", "mob", "boss", "monster", "zombie", "dummy", "target" } },
    { "Resource", { "ore", "rock", "tree", "mine", "crystal", "plant", "crop", "fish" } },
    { "Progression", { "rebirth", "prestige", "upgrade", "quest", "mission", "reward", "daily", "spin", "obby", "finish", "checkpoint" } },
}

local function locationOf(inst)
    if inst:IsA("BasePart") then
        return inst.Position
    end
    if inst:IsA("Model") then
        local ok, pivot = pcall(function()
            return inst:GetPivot().Position
        end)
        if ok then
            return pivot
        end
    end
    return nil
end

local function formatLocation(inst)
    local position = locationOf(inst)
    return position and serialize(position, 0, nil, true) or "-"
end

local function countDescendants(inst)
    local ok, count = pcall(function()
        return #inst:GetDescendants()
    end)
    return ok and count or 0
end

local function dumpMap()
    local writer = newWriter("11_MapAndLocations.txt")
    local containerLines, categoryLines = {}, {}
    local function emitContainer(line)
        writer:line(line)
        containerLines[#containerLines + 1] = line
    end
    writer:line("[workspace containers]")
    for index, child in ipairs(workspace:GetChildren()) do
        if state.cancel then
            break
        end
        if child.ClassName ~= "Terrain" and child.ClassName ~= "Camera" and not Players:GetPlayerFromCharacter(child) then
            emitContainer(string.format("%-12s %-34s %7d descendant  Pos=%s", child.ClassName, quote(child.Name, 60), countDescendants(child), formatLocation(child)))
            if child:IsA("Folder") or child:IsA("Model") then
                local children = child:GetChildren()
                for subIndex, sub in ipairs(children) do
                    if subIndex > CONFIG.MapContainerChildren then
                        emitContainer("    ... +" .. (#children - CONFIG.MapContainerChildren) .. " more children")
                        break
                    end
                    emitContainer(string.format("    %-12s %-32s %7d descendant  Pos=%s", sub.ClassName, quote(sub.Name, 60), countDescendants(sub), formatLocation(sub)))
                end
            end
        end
        pace(index, 20)
    end
    local buckets = {}
    for index = 1, #MAP_CATEGORIES do
        buckets[index] = { total = 0, names = {}, order = {} }
    end
    local spawns = {}
    eachDescendant(workspace, function(inst)
        local class = inst.ClassName
        if class == "SpawnLocation" and #spawns < 100 then
            spawns[#spawns + 1] = string.format("%s  Pos=%s", fullName(inst), formatLocation(inst))
        end
        if class == "Model" or class == "Folder" or inst:IsA("BasePart") then
            local name = inst.Name
            local lowered = name:lower()
            for index, group in ipairs(MAP_CATEGORIES) do
                for _, word in ipairs(group[2]) do
                    if lowered:find(word, 1, true) then
                        local bucket = buckets[index]
                        bucket.total = bucket.total + 1
                        local base = (name:gsub("[%d_%-%s]+$", ""))
                        if base == "" then
                            base = name
                        end
                        local entry = bucket.names[base]
                        if entry then
                            entry.count = entry.count + 1
                        elseif #bucket.order < 40 then
                            entry = { count = 1, class = class, path = fullName(inst), position = formatLocation(inst), base = base }
                            bucket.names[base] = entry
                            bucket.order[#bucket.order + 1] = entry
                        end
                        break
                    end
                end
            end
        end
    end)
    for index, group in ipairs(MAP_CATEGORIES) do
        local bucket = buckets[index]
        if bucket.total > 0 then
            table.sort(bucket.order, function(a, b)
                return a.count > b.count
            end)
            local header = string.format("[%s : %d objects]", group[1], bucket.total)
            writer:line("")
            writer:line(header)
            categoryLines[#categoryLines + 1] = header
            for rank, entry in ipairs(bucket.order) do
                local line = string.format("  %-28s x%-5d %-10s %s  Pos=%s", entry.base, entry.count, entry.class, entry.path, entry.position)
                writer:line(line)
                if rank <= 8 then
                    categoryLines[#categoryLines + 1] = line
                end
            end
        end
    end
    writer:line("")
    writer:line("[SpawnLocation : " .. #spawns .. "]")
    for _, line in ipairs(spawns) do
        writer:line("  " .. line)
    end
    findings.map = { containers = containerLines, categories = categoryLines, spawns = spawns }
    addReport("11_MapAndLocations.txt", writer)
    writer:close()
end

local FLAG_MARKERS = { "kick(", "banasync", "cheat", "exploit", "identifyexecutor", "executor", "checkcaller", "hookfunction", "getgenv" }
local CALLSITE_MARKERS = { "FireServer", "InvokeServer", "OnClientEvent", "OnClientInvoke" }

local AC_RULES = {
    { "Kick and Ban", 5, { "kick(", "banasync", "unbanasync", "permban", "tempban", "bannedusers", "game:shutdown", "kickplayer", "banplayer" } },
    { "Executor and Tool Detection", 5, { "identifyexecutor", "getexecutorname", "isexecutorclosure", "checkclosure", "is_synapse_function", "syn.", "synapse", "krnl", "fluxus", "scriptware", "sirhurt", "protosmasher", "remotespy", "simplespy", "hydroxide", "infiniteyield", "infinite yield", "darkdex", "dark dex", "executor" } },
    { "Explicit Anti-Cheat Markers", 4, { "anticheat", "anti_cheat", "anti-cheat", "antiexploit", "anti_exploit", "anti-exploit", "antihack", "anti_hack", "antitamper", "anti_tamper", "cheater", "exploiter", "cheating", "exploiting", "hacker", "suspicious", "violation", "tampered", "tampering", "honeypot" } },
    { "Function Hook and Tamper Detection", 4, { "checkcaller", "islclosure", "iscclosure", "newcclosure", "hookfunction", "hookmetamethod", "getrawmetatable", "setreadonly", "getnamecallmethod", "debug.getinfo", "debug.info", "debug.traceback", "debug.getupvalue", "getfenv", "setfenv", "string.dump" } },
    { "Memory and Environment Scan", 4, { "getgc", "getreg", "getinstances", "getnilinstances", "getconnections", "getsenv", "getrenv", "getgenv", "getloadedmodules", "getscripts", "getupvalues", "getconstants", "getprotos", "debug.getregistry" } },
    { "Script Protection (Anti-Tamper)", 4, { "script.disabled", "script.ancestrychanged", "script.destroying", "script:destroy", "script.changed", "script.parent == nil" } },
    { "Remote Integrity and Handshake", 4, { "handshake", "nonce", "hmac", "checksum", "sha256", "sha1", "md5", "crc32", "sessionkey", "session_key", "authtoken", "auth_token", "securitykey", "encrypt", "decrypt", "signature", "keepalive", "keep_alive" } },
    { "Foreign GUI and Instance Detection", 3, { "coregui", "gethui", "game.descendantadded", "game.childadded", "playergui.childadded", "playergui.descendantadded", "workspace.descendantadded" } },
    { "Log, Error, and Telemetry Monitor", 3, { "logservice", "messageout", "scriptcontext", "getloghistory", "errorreport", "postasync", "requestasync", "webhook" } },
    { "Obfuscation and Encryption", 3, { "loadstring", "bit32.bxor", "bxor(", "string.reverse(", "base64", "deobfusc" } },
    { "Punishment (Kill/Respawn)", 3, { "health = 0", "breakjoints", "loadcharacter", "character:destroy", "humanoid:destroy" } },
    { "Character Monitor (Speed/Fly/Teleport)", 2, { "walkspeed", "jumppower", "jumpheight", "hipheight", "platformstand", "assemblylinearvelocity", "humanoidstatetype", "noclip", "speedhack", "flyhack", "lastposition", "getpropertychangedsignal" } },
    { "Rate Limit and Cooldown", 2, { "ratelimit", "rate_limit", "rate limit", "throttle", "cooldown", "debounce", "lastfire", "lastcall", "lastinvoke", "requestcount", "firecount", "maxrequests" } },
    { "Input and AFK Detection", 2, { "virtualuser", "idled", "autoclick", "clickspeed", "getlastinputtype", "afk" } },
    { "GC Table Search (filtergc/getgc with keys)", 3, { "filtergc(", "filtergc (", "getgc(true)", "getgc(true,", "getreg(", "getregistry(", "debug.getregistry(" } },
    { "Raw Field Manipulation (rawset/rawget on state)", 2, { "rawset(", "rawget(", "rawequal(" } },
    { "Anti-Cheat/Integrity State Field Names", 3, { "samplehistory", "lastsafesample", "lastsample", "currentsample", "premovementsafesample", "presafesample", "safegroundcheckpoints", "correctioncontext", "impulsecontext", "threatlevel", "firstsuspiciousat", "integritystatecache", "maxhorizontalspeed", "maxhorizontaldistance", "evidence.speed", "evidence.teleport", "evidence.flight", "forensicstate", "cheatscore", "suspicionscore" } },
    { "Interaction (Prompt, Click, Touch, Tool)", 1, { "proximityprompt", "clickdetector", "touchinterest", "touchended", "mouseclick", "tool.activated", "activated:connect", "equipped:connect", "unequipped", "backpack.childadded", "backpack.childremoved" } },
    { "Interaction Distance, Hold, and Line-of-Sight Validation", 3, { "maxactivationdistance", "holdduration", "requireslineofsight", "promptbuttonholdbegan", "promptbuttonholdended", "inputholdbegin", "fireproximityprompt", "fireclickdetector", "firetouchinterest", "gettouchingparts", "maxdistance", "maxdist", "distancefromcharacter" } },
    { "Distance and Position Check", 2, { ".magnitude", "distancefrom", "getpivot", "lastpos", "teleportcheck", "teleportdetect", "speedcheck", "maxspeed", "positioncheck", "lastcframe" } },
    { "Advanced Movement Check (Fly, Noclip, Jump)", 2, { "floormaterial", "freefall", "bodyvelocity", "bodygyro", "bodyposition", "linearvelocity", "vectorforce", "alignposition", "cancollide", "jumprequest", "infinitejump", "changestate", "getstate()", "raycast", "findpartonray" } },
    { "Auto-Click and Automated Input Detection", 3, { "virtualinputmanager", "sendmouse", "sendkeyevent", "mouse1click", "mouse1press", "ismousebuttonpressed", "getmouselocation", "iskeydown", "clickrate", "autoclicker", "autofarm", "macro", "lastinput" } },
    { "Physics Ownership and Hidden Properties", 4, { "setnetworkowner", "getnetworkowner", "networkownership", "sethiddenproperty", "gethiddenproperty", "simulationradius", "setsimulationradius" } },
    { "Remote Data and Argument Validation", 1, { "sanity", "sanitize", "validat", "verify", "whitelist", "blacklist", "allowlist", "invalid" } },
    { "Ping and Time Sync", 1, { "getnetworkping", "networkping", "getservertimenow", "servertime", "latency", "lagswitch", "lagcomp" } },
    { "Common Keywords", 1, { "cheat", "exploit", "detected", "flagged", "banned", "kicked" } },
}

local AC_RULE_SEVERITY = {}
for _, rule in ipairs(AC_RULES) do
    AC_RULE_SEVERITY[rule[1]] = math.max(AC_RULE_SEVERITY[rule[1]] or 0, rule[2])
end

-- words that usually mean normal gameplay, not anti-cheat; suppress a match on the same line
local AC_BENIGN_CONTEXT = {
    ["Character Monitor (Speed/Fly/Teleport)"] = { "sprint", "dash", "boost", "ability", "skill", "buff", "doublejump", "double jump", "stamina", "dodge", "roll", "tween", "animation", "mount", "vehicle" },
    ["Rate Limit and Cooldown"] = { "ability", "skill", "spell", "attackcooldown", "attack cooldown", "tooltip", "button", "ui ", "gui " },
    ["Input and AFK Detection"] = { "emote", "afkzone", "afk zone", "animation" },
    ["Common Keywords"] = { "shop", "trade", "leaderboard", "chatfilter", "chat filter", "item" },
}

local function benignContextHit(lowered, category)
    local list = AC_BENIGN_CONTEXT[category]
    if not list then
        return false
    end
    for _, word in ipairs(list) do
        if lowered:find(word, 1, true) then
            return true
        end
    end
    return false
end

local function acActivePatterns(source)
    local active = {}
    local lowered = source:lower()
    for ruleIndex, rule in ipairs(AC_RULES) do
        for _, pattern in ipairs(rule[3]) do
            if lowered:find(pattern, 1, true) then
                active[#active + 1] = { ruleIndex, pattern }
            end
        end
    end
    return active
end

local function scanACLine(active, inst, path, line, lineNo)
    local trimmed = trim(line)
    if trimmed:sub(1, 2) == "--" then
        return
    end
    local lowered = trimmed:lower()
    local record = findings.acScripts[path]
    local matched = {}
    for _, item in ipairs(active) do
        local rule = AC_RULES[item[1]]
        local category = rule[1]
        if not matched[category] and lowered:find(item[2], 1, true) and not benignContextHit(lowered, category) then
            matched[category] = true
            if not record then
                record = { path = path, class = inst.ClassName, score = 0, cats = {}, lines = {} }
                findings.acScripts[path] = record
            end
            local count = (record.cats[category] or 0) + 1
            record.cats[category] = count
            -- score grows only for the first few matches per category; stops it from inflating
            if count <= CONFIG.ACScoreCapPerCategory then
                record.score = record.score + rule[2]
            end
            if count <= CONFIG.ACLinesPerCategory then
                record.lines[#record.lines + 1] = {
                    category = category,
                    severity = rule[2],
                    pattern = item[2],
                    line = lineNo,
                    text = trimmed:sub(1, 200),
                }
            end
            local bucket = findings.acHits[category]
            if not bucket then
                bucket = { severity = rule[2], total = 0, list = {}, patterns = {} }
                findings.acHits[category] = bucket
            end
            bucket.total = bucket.total + 1
            bucket.patterns[item[2]] = (bucket.patterns[item[2]] or 0) + 1
            if #bucket.list < CONFIG.ACMaxHitsPerCategory then
                bucket.list[#bucket.list + 1] = string.format("[%s] %s L%d: %s", inst.ClassName, path, lineNo, trimmed:sub(1, 160))
            end
        end
    end
end

local AC_TAMPER_COMBO = {
    { category = "GC Table Search (filtergc/getgc with keys)", weight = 1 },
    { category = "Raw Field Manipulation (rawset/rawget on state)", weight = 1 },
    { category = "Anti-Cheat/Integrity State Field Names", weight = 1 },
}

local function checkTamperCombo(record)
    if not record or record.tamperChecked then
        return
    end
    record.tamperChecked = true
    local hits = 0
    local present = {}
    for _, part in ipairs(AC_TAMPER_COMBO) do
        if record.cats[part.category] then
            hits = hits + 1
            present[#present + 1] = part.category
        end
    end
    if hits >= 2 then
        local bonus = hits == 3 and 8 or 5
        record.score = record.score + bonus
        record.tamperCombo = {
            hits = hits,
            bonus = bonus,
            categories = present,
        }
        record.lines[#record.lines + 1] = {
            category = "TAMPER COMBO (find state then rawset)",
            severity = bonus,
            pattern = table.concat(present, " + "),
            line = 0,
            text = string.format(
                "this script uses %d of 3 patterns together: %s. this pattern is typical of a script that finds an anti-cheat state table in memory and overwrites it directly (a bypass), not a normal anti-cheat that only stores its own data.",
                hits, table.concat(present, "; ")
            ),
        }
    end

    -- confidence: high (severity 4-5 or tamper combo), medium (severity 3, backed by another
    -- category), low (severity 1-2 only -- likely not anti-cheat)
    if record.tamperCombo then
        record.confidence = "HIGH"
        record.confidenceNote = "find-state + rawset/rawget pattern combo"
    else
        local maxSeverity, numCats, strongCats, mediumCats = 0, 0, 0, 0
        for category in pairs(record.cats) do
            local severity = AC_RULE_SEVERITY[category] or 0
            numCats = numCats + 1
            if severity > maxSeverity then
                maxSeverity = severity
            end
            if severity >= 4 then
                strongCats = strongCats + 1
            elseif severity == 3 then
                mediumCats = mediumCats + 1
            end
        end
        if strongCats >= 1 then
            record.confidence = "HIGH"
        elseif mediumCats >= 2 or (mediumCats >= 1 and numCats >= 2) then
            record.confidence = "MEDIUM"
        elseif mediumCats >= 1 then
            record.confidence = "MEDIUM"
            record.confidenceNote = "only one medium category, with no support from another -- check manually"
        else
            record.confidence = "LOW"
            record.confidenceNote = "only generic keywords, cooldowns, or character property names -- likely NOT anti-cheat"
        end
    end
end

local function scanRemoteUsage(hitSet, line, lineNo, fnName)
    local kind
    if line:find("FireServer", 1, true) or line:find("InvokeServer", 1, true) then
        kind = "C>S"
    elseif line:find("OnClientEvent", 1, true) or line:find("OnClientInvoke", 1, true) then
        kind = "S>C"
    end
    local seen = {}
    local function consider(word)
        local use = hitSet[word]
        if use and not seen[word] then
            seen[word] = true
            use.lineCount = use.lineCount + 1
            local effective = kind or "ref"
            use.kinds[effective] = (use.kinds[effective] or 0) + 1
            local samples = use.samples
            local limit = CONFIG.RemoteUseSamples
            local wanted = (kind ~= nil and #samples < limit) or #samples < math.max(1, limit - 2)
            if wanted then
                samples[#samples + 1] = { line = lineNo, kind = effective, fn = fnName, text = trim(line):sub(1, 200) }
            end
        end
    end
    for word in line:gmatch("[%w_]+") do
        consider(word)
    end
    for literal in line:gmatch('"([^"]+)"') do
        consider(literal)
    end
    for literal in line:gmatch("'([^']+)'") do
        consider(literal)
    end
end

local function scanRequire(store, path, line, lineNo)
    for arg in line:gmatch("require%s*%((.-)%)") do
        local target = arg:match('.*["\']([^"\']+)["\']')
        if not target then
            target = arg:match("([%w_]+)%s*$")
        end
        if target and #target > 0 then
            target = target:match("([^%./]+)$") or target
            local entry = store[path]
            if not entry then
                entry = { list = {}, set = {} }
                store[path] = entry
            end
            if not entry.set[target] then
                entry.set[target] = lineNo
                entry.list[#entry.list + 1] = target
            end
        end
    end
end

local function dumpScripts()
    if type(decompile) ~= "function" then
        local writer = newWriter("Scripts/_Index.txt")
        writer:line("decompile not available in this executor")
        addReport("Scripts/_Index.txt", writer)
        writer:close()
        return
    end
    local list = collectScripts()
    local remoteIndex = {}
    for _, remote in ipairs(collectRemotes(false)) do
        if #remote.Name >= 3 then
            local entry = remoteIndex[remote.Name]
            if not entry then
                entry = { class = remote.ClassName, paths = {}, refs = {}, sites = {}, use = {} }
                remoteIndex[remote.Name] = entry
            end
            entry.paths[#entry.paths + 1] = fullName(remote)
        end
    end
    findings.remoteRefs = remoteIndex
    findings.scripts, findings.flags = {}, {}
    findings.acScripts, findings.acHits, findings.requires = {}, {}, {}
    findings.moduleByName = {}
    for _, inst in ipairs(list) do
        if inst.ClassName == "ModuleScript" then
            local bucket = findings.moduleByName[inst.Name]
            if not bucket then
                bucket = {}
                findings.moduleByName[inst.Name] = bucket
            end
            bucket[#bucket + 1] = fullName(inst)
        end
    end
    local index = newWriter("Scripts/_Index.txt")
    local callsites = newWriter("Scripts/_RemoteCallSites.txt")
    local references = newWriter("Scripts/_RemoteReferences.txt")
    local flagWriter = newWriter("Scripts/_AntiCheatFlags.txt")
    local okCount, failCount = 0, 0
    for i, inst in ipairs(list) do
        if state.cancel then
            break
        end
        setStatus(string.format("Decompile %d/%d", i, #list))
        local path = fullName(inst)
        local finished, success, results = callWithTimeout(CONFIG.DecompileTimeout, decompile, inst)
        local source = results and results[1]
        if not (finished and success and type(source) == "string") then
            finished, success, results = callWithTimeout(CONFIG.DecompileRetryTimeout, decompile, inst)
            source = results and results[1]
        end
        if finished and success and type(source) == "string" then
            okCount = okCount + 1
            local file = string.format("Scripts/%04d_%s_%s.lua", i, inst.ClassName, safeName(path, 100))
            if HAS_WRITE and not pcall(writefile, ROOT .. "/" .. file, source) then
                state.writeFailures = state.writeFailures + 1
            end
            index:line(string.format("%04d  %-14s %7d byte  %s", i, inst.ClassName, #source, path))
            local tokens = {}
            for word in source:gmatch("[%w_]+") do
                tokens[word] = true
            end
            for literal in source:gmatch('"([^"\n]+)"') do
                tokens[literal] = true
            end
            for literal in source:gmatch("'([^'\n]+)'") do
                tokens[literal] = true
            end
            local refCount = 0
            local hitSet, hitCount = {}, 0
            for name, entry in pairs(remoteIndex) do
                if tokens[name] then
                    entry.refs[#entry.refs + 1] = path
                    refCount = refCount + 1
                    local use = { path = path, class = inst.ClassName, kinds = {}, samples = {}, lineCount = 0 }
                    entry.use[#entry.use + 1] = use
                    hitSet[name] = use
                    hitCount = hitCount + 1
                end
            end
            local acActive = acActivePatterns(source)
            local currentFn
            local lineNo, written = 0, 0
            for line in (source .. "\n"):gmatch("([^\n]*)\n") do
                lineNo = lineNo + 1
                if #line <= 600 then
                    if line:find("function", 1, true) then
                        local fnName = line:match("function%s+([%w_%.:]+)%s*%(") or line:match("([%w_%.:]+)%s*=%s*function%s*%(")
                        if fnName then
                            currentFn = fnName
                        end
                    end
                    if hitCount > 0 then
                        scanRemoteUsage(hitSet, line, lineNo, currentFn)
                    end
                    if line:find("require", 1, true) then
                        scanRequire(findings.requires, path, line, lineNo)
                    end
                    if acActive[1] then
                        scanACLine(acActive, inst, path, line, lineNo)
                    end
                end
                local isSite = false
                for _, marker in ipairs(CALLSITE_MARKERS) do
                    if line:find(marker, 1, true) then
                        isSite = true
                        break
                    end
                end
                if isSite then
                    if written == 0 then
                        callsites:line("")
                        callsites:line("[" .. inst.ClassName .. "] " .. path)
                    end
                    written = written + 1
                    local text = trim(line):sub(1, 220)
                    if written <= CONFIG.CallSiteLimitPerScript then
                        callsites:line(string.format("  L%-6d %s", lineNo, text))
                    end
                    local site = string.format("%s L%d: %s", path, lineNo, text)
                    for word in line:gmatch("[%w_]+") do
                        local entry = remoteIndex[word]
                        if entry and #entry.sites < CONFIG.BriefRemoteSamples and entry.sites[#entry.sites] ~= site then
                            entry.sites[#entry.sites + 1] = site
                        end
                    end
                    for literal in line:gmatch('"([^"]+)"') do
                        local entry = remoteIndex[literal]
                        if entry and #entry.sites < CONFIG.BriefRemoteSamples and entry.sites[#entry.sites] ~= site then
                            entry.sites[#entry.sites + 1] = site
                        end
                    end
                end
                if #findings.flags < 400 then
                    local lowered = line:lower()
                    for _, marker in ipairs(FLAG_MARKERS) do
                        if lowered:find(marker, 1, true) then
                            local flag = string.format("%s L%d: %s", path, lineNo, trim(line):sub(1, 200))
                            findings.flags[#findings.flags + 1] = flag
                            flagWriter:line(flag)
                            break
                        end
                    end
                end
            end
            if written > CONFIG.CallSiteLimitPerScript then
                callsites:line("  ... +" .. (written - CONFIG.CallSiteLimitPerScript) .. " more lines")
            end
            checkTamperCombo(findings.acScripts[path])
            findings.scripts[#findings.scripts + 1] = {
                path = path,
                class = inst.ClassName,
                bytes = #source,
                file = file,
                refs = refCount,
                sites = written,
            }
        else
            failCount = failCount + 1
            index:line(string.format("%04d  %-14s FAILED (%s)  %s", i, inst.ClassName, finished and tostring(source) or "timeout", path))
        end
        pace(i, 5)
    end
    local names = {}
    for name in pairs(remoteIndex) do
        names[#names + 1] = name
    end
    table.sort(names)
    for _, name in ipairs(names) do
        local entry = remoteIndex[name]
        references:line("[" .. entry.class .. "] " .. name)
        for _, path in ipairs(entry.paths) do
            references:line("  path   : " .. path)
        end
        if #entry.refs == 0 then
            references:line("  used by: no references found in successfully decompiled scripts")
        else
            for _, path in ipairs(entry.refs) do
                references:line("  used by: " .. path)
            end
        end
        for _, site in ipairs(entry.sites) do
            references:line("  sample : " .. site)
        end
        references:line("")
    end
    addReport("Scripts/_Index.txt", index, string.format("(%d ok, %d failed) + .lua files", okCount, failCount))
    addReport("Scripts/_RemoteCallSites.txt", callsites)
    addReport("Scripts/_RemoteReferences.txt", references)
    addReport("Scripts/_AntiCheatFlags.txt", flagWriter, "(" .. #findings.flags .. " flags)")
    index:close()
    callsites:close()
    references:close()
    flagWriter:close()
end

local spy = {
    counters = { ["C>S"] = {}, ["S>C"] = {} },
    order = {},
    hooked = {},
    total = 0,
    logged = 0,
    sequence = 0,
    recent = {},
    startedAt = 0,
    log = nil,
    paste = nil,
    forwarding = setmetatable({}, { __mode = "k" }),
    invokeHooked = setmetatable({}, { __mode = "k" }),
    invokeOriginal = setmetatable({}, { __mode = "k" }),
}

local function counterFor(direction, remote)
    local bucket = spy.counters[direction]
    local counter = bucket[remote]
    if not counter then
        counter = {
            n = 0,
            logged = 0,
            duplicates = 0,
            signatures = {},
            schemas = {},
            schemaList = {},
            class = remote.ClassName,
            name = fullName(remote),
            direction = direction,
            callers = {},
            chains = {},
            chainList = {},
            times = {},
        }
        bucket[remote] = counter
        spy.order[#spy.order + 1] = counter
    end
    return counter
end

local function variantKey(args)
    local parts = {}
    for i = 1, math.min(args.n, 6) do
        local value = args[i]
        local kind = typeof(value)
        if kind == "string" then
            parts[i] = "s:" .. value:sub(1, 40)
        elseif kind == "boolean" then
            parts[i] = "b:" .. tostring(value)
        else
            parts[i] = kind
        end
    end
    return args.n .. "|" .. table.concat(parts, ",")
end

local function shouldInspect(counter, remote, args)
    if CONFIG.SpyIgnore[remote.Name] or counter.logged >= CONFIG.SpyMaxLogsPerRemote then
        return false
    end
    if counter.n <= CONFIG.SpyInspectLimit then
        return true
    end
    if args then
        counter.variants = counter.variants or { count = 0 }
        local key = variantKey(args)
        if not counter.variants[key] and counter.variants.count < CONFIG.SpyMaxVariantKeys then
            counter.variants[key] = true
            counter.variants.count = counter.variants.count + 1
            return true
        end
    end
    return false
end

local function formatElapsed(seconds)
    return string.format("+%02d:%05.2f", math.floor(seconds / 60), seconds % 60)
end

local function captureStack()
    local okTrace, trace = pcall(debug.traceback)
    if not okTrace or type(trace) ~= "string" then
        return nil
    end
    local frames = {}
    for name, line, rest in trace:gmatch("Script '([^']*)', Line (%d+)([^\n]*)") do
        if #frames < 6 and name:find(".", 1, true) and not name:find("MeowX", 1, true) then
            frames[#frames + 1] = name .. ":" .. line .. rest
        end
    end
    if #frames == 0 then
        return nil
    end
    return frames
end

local function noteCall(counter, withStack, force)
    local recent = spy.recent
    recent[#recent + 1] = { t = os.clock(), d = counter.direction, name = counter.name }
    if #recent > 40 then
        table.remove(recent, 1)
    end
    if #counter.times < CONFIG.SpyTimingSamples then
        counter.times[#counter.times + 1] = os.clock()
    end
    if not withStack or not (force or counter.n <= CONFIG.SpyStackSamples) then
        return nil
    end
    local frames = captureStack()
    if frames then
        local top = frames[1]:match("^(.-):%d+") or frames[1]
        counter.callers[top] = (counter.callers[top] or 0) + 1
        local chain = table.concat(frames, "  <  ", 1, math.min(#frames, 4))
        if not counter.chains[chain] and #counter.chainList < 4 then
            counter.chains[chain] = true
            counter.chainList[#counter.chainList + 1] = chain
        end
    end
    return frames
end

local function intervalInfo(counter)
    local times = counter and counter.times
    if not times or #times < 4 then
        return nil
    end
    local gaps, sum = {}, 0
    for index = 2, #times do
        local gap = times[index] - times[index - 1]
        gaps[#gaps + 1] = gap
        sum = sum + gap
    end
    local mean = sum / #gaps
    if mean <= 0 then
        return nil
    end
    local variance = 0
    for _, gap in ipairs(gaps) do
        variance = variance + (gap - mean) ^ 2
    end
    local ratio = math.sqrt(variance / #gaps) / mean
    return { mean = mean, ratio = ratio, samples = #gaps, fast = mean < 0.2, periodic = ratio <= 0.25 and mean >= 0.2 }
end

local function formatInterval(info)
    local label = "irregular"
    if info.periodic then
        label = "periodic"
    elseif info.fast then
        label = "high frequency"
    end
    return string.format("avg %.2f sec (%s, %d samples)", info.mean, label, info.samples)
end

local function callerSummary(counter)
    if not counter or not next(counter.callers) then
        return nil
    end
    local list = {}
    for path, count in pairs(counter.callers) do
        list[#list + 1] = { path = path, count = count }
    end
    table.sort(list, function(a, b)
        if a.count ~= b.count then
            return a.count > b.count
        end
        return a.path < b.path
    end)
    local parts = {}
    for index = 1, math.min(#list, 4) do
        parts[index] = string.format("%s (x%d)", list[index].path, list[index].count)
    end
    return table.concat(parts, "; ")
end

local function record(counter, remote, method, args, results, caller, frames)
    local ok, err = pcall(function()
        if counter.logged >= CONFIG.SpyMaxLogsPerRemote or not spy.log then
            return
        end
        local parts = {}
        for i = 1, args.n do
            parts[i] = serialize(args[i], 0, nil, true)
        end
        local resultParts
        if results then
            resultParts = {}
            for i = 1, results.n do
                resultParts[i] = serialize(results[i], 0, nil, true)
            end
        end
        local signature = table.concat(parts, ",") .. (resultParts and ("=>" .. table.concat(resultParts, ",")) or "")
        if CONFIG.SpyIgnoreDuplicateArgs then
            if counter.signatures[signature] then
                counter.duplicates = counter.duplicates + 1
                return
            end
            counter.signatures[signature] = true
        end
        counter.logged = counter.logged + 1
        spy.logged = spy.logged + 1
        spy.sequence = spy.sequence + 1
        local types = {}
        for i = 1, args.n do
            types[i] = typeof(args[i])
        end
        local schema = "(" .. table.concat(types, ", ") .. ")"
        if not counter.schemas[schema] and #counter.schemaList < 5 then
            counter.schemas[schema] = true
            counter.schemaList[#counter.schemaList + 1] = schema
        end
        spy.log:line(string.format(
            "[%04d] %s  %s  %s  %s  (log %d/%d, total %d)",
            spy.sequence, formatElapsed(os.clock() - spy.startedAt), counter.direction, counter.class, counter.name,
            counter.logged, CONFIG.SpyMaxLogsPerRemote, counter.n
        ))
        if caller then
            spy.log:line("       caller : " .. caller)
        end
        if frames and #frames > 0 then
            spy.log:line("       stack  : " .. table.concat(frames, "  <  ", 1, math.min(#frames, 5)))
        end
        if counter.direction == "C>S" then
            local code = luaPath(remote) .. ":" .. method .. "(" .. table.concat(parts, ", ") .. ")"
            spy.log:line("       code   : " .. code)
            counter.sample = counter.sample or code:sub(1, 400)
            if spy.paste then
                spy.paste:line(code)
            end
            if results then
                local returned = {}
                for i = 1, results.n do
                    returned[i] = serialize(results[i], 0, nil, true)
                end
                spy.log:line("       return : " .. table.concat(returned, ", "))
            end
        else
            spy.log:line("       args   : " .. table.concat(parts, ", "))
            counter.sample = counter.sample or ("(" .. table.concat(parts, ", ") .. ")"):sub(1, 400)
            if results then
                local returned = {}
                for i = 1, results.n do
                    returned[i] = serialize(results[i], 0, nil, true)
                end
                spy.log:line("       return : " .. table.concat(returned, ", "))
            end
        end
        spy.log:line("")
        spy.log:flush()
        if spy.paste then
            spy.paste:flush()
        end
    end)
    if not ok then
        errors[#errors + 1] = "spy: " .. tostring(err)
    end
end

local function forward(old, method, self, viaNamecall, ...)
    if viaNamecall and type(setnamecallmethod) == "function" then
        setnamecallmethod(method)
    end
    return old(self, ...)
end

local function forwardMarked(old, method, self, viaNamecall, ...)
    local thread = coroutine.running()
    local previous = spy.forwarding[thread]
    spy.forwarding[thread] = true
    local packed = table.pack(pcall(forward, old, method, self, viaNamecall, ...))
    spy.forwarding[thread] = previous
    if not packed[1] then
        error(packed[2], 0)
    end
    return table.unpack(packed, 2, packed.n)
end

local function spyDispatch(old, method, self, viaNamecall, ...)
    if not state.spyOn or spy.forwarding[coroutine.running()] or typeof(self) ~= "Instance" then
        return forward(old, method, self, viaNamecall, ...)
    end
    local okClass, class = pcall(getClass, self)
    if not (okClass and NETWORK_CLASS[class]) then
        return forward(old, method, self, viaNamecall, ...)
    end
    if not CONFIG.SpyLogOwnCalls and type(checkcaller) == "function" and checkcaller() then
        return forward(old, method, self, viaNamecall, ...)
    end
    local counter = counterFor("C>S", self)
    counter.n = counter.n + 1
    spy.total = spy.total + 1
    local args = table.pack(...)
    local inspect = shouldInspect(counter, self, args)
    local frames = noteCall(counter, true, inspect)
    if not inspect then
        return forwardMarked(old, method, self, viaNamecall, ...)
    end
    local caller
    if type(getcallingscript) == "function" then
        local okCaller, script = pcall(getcallingscript)
        if okCaller and script then
            caller = fullName(script)
        end
    end
    if method == "InvokeServer" or method == "invokeServer" then
        local results = table.pack(forwardMarked(old, method, self, viaNamecall, ...))
        task.spawn(record, counter, self, "InvokeServer", args, results, caller, frames)
        return table.unpack(results, 1, results.n)
    end
    task.spawn(record, counter, self, "FireServer", args, nil, caller, frames)
    return forwardMarked(old, method, self, viaNamecall, ...)
end

local function installNamecallHook()
    env.MeowXSpyDispatch = spyDispatch
    if env.MeowXHookInstalled then
        return true
    end
    if type(getnamecallmethod) ~= "function" then
        return false
    end
    local function makeHook(getOld)
        return newClosure(function(self, ...)
            local method = getnamecallmethod()
            if method == "Kick" or method == "kick" then
                local notify = env.MeowXKickNotify
                if notify and not (type(checkcaller) == "function" and checkcaller()) then
                    pcall(notify, self)
                    if type(setnamecallmethod) == "function" then
                        setnamecallmethod(method)
                    end
                end
            end
            local probeSet = env.MeowXProbeMethods
            if probeSet and probeSet[method] then
                local probe = env.MeowXProbe
                if probe and not (type(checkcaller) == "function" and checkcaller()) then
                    pcall(probe, self, method)
                    if type(setnamecallmethod) == "function" then
                        setnamecallmethod(method)
                    end
                end
            end
            local dispatch = env.MeowXSpyDispatch
            if dispatch and SPY_METHODS[method] then
                return dispatch(getOld(), method, self, true, ...)
            end
            return getOld()(self, ...)
        end)
    end
    local old
    if type(hookmetamethod) == "function" then
        local ok = pcall(function()
            old = hookmetamethod(game, "__namecall", makeHook(function()
                return old
            end))
        end)
        if ok and old then
            env.MeowXHookInstalled = true
            return true
        end
    end
    if type(getrawmetatable) == "function" and type(setreadonly) == "function" then
        local ok = pcall(function()
            local meta = getrawmetatable(game)
            old = meta.__namecall
            setreadonly(meta, false)
            meta.__namecall = makeHook(function()
                return old
            end)
            setreadonly(meta, true)
        end)
        if ok and old then
            env.MeowXHookInstalled = true
            return true
        end
    end
    return false
end

local function installFunctionHooks()
    env.MeowXSpyDispatch = spyDispatch
    if env.MeowXFunctionHooksInstalled then
        return true
    end
    if type(hookfunction) ~= "function" then
        return false
    end
    local installed = 0
    for _, spec in ipairs({
        { "RemoteEvent", "FireServer" },
        { "UnreliableRemoteEvent", "FireServer" },
        { "RemoteFunction", "InvokeServer" },
    }) do
        local ok = pcall(function()
            local sample = Instance.new(spec[1])
            local original = sample[spec[2]]
            sample:Destroy()
            local old
            old = hookfunction(original, newClosure(function(self, ...)
                local dispatch = env.MeowXSpyDispatch
                if dispatch then
                    return dispatch(old, spec[2], self, false, ...)
                end
                return old(self, ...)
            end))
        end)
        if ok then
            installed = installed + 1
        end
    end
    env.MeowXFunctionHooksInstalled = installed > 0
    return installed > 0
end

local function wrapInvoke(remote)
    if spy.invokeHooked[remote] or type(getcallbackvalue) ~= "function" then
        return
    end
    local ok, callback = pcall(getcallbackvalue, remote, "OnClientInvoke")
    if not ok or type(callback) ~= "function" then
        return
    end
    spy.invokeHooked[remote] = true
    spy.invokeOriginal[remote] = callback
    pcall(function()
        remote.OnClientInvoke = function(...)
            local args = table.pack(...)
            local results = table.pack(callback(...))
            if state.spyOn then
                local counter = counterFor("S>C", remote)
                counter.n = counter.n + 1
                spy.total = spy.total + 1
                noteCall(counter, false)
                if shouldInspect(counter, remote, args) then
                    task.spawn(record, counter, remote, "OnClientInvoke", args, results, nil)
                end
            end
            return table.unpack(results, 1, results.n)
        end
    end)
end

local function hookClientEvents()
    local function connect(inst)
        local class = inst.ClassName
        if not NETWORK_CLASS[class] or spy.hooked[inst] then
            return
        end
        spy.hooked[inst] = true
        counterFor("C>S", inst)
        if class == "RemoteFunction" then
            wrapInvoke(inst)
            task.delay(1, wrapInvoke, inst)
            return
        end
        counterFor("S>C", inst)
        connections[#connections + 1] = inst.OnClientEvent:Connect(function(...)
            local args = table.pack(...)
            lastPayload[inst] = args
            if not state.spyOn then
                return
            end
            local counter = counterFor("S>C", inst)
            counter.n = counter.n + 1
            spy.total = spy.total + 1
            noteCall(counter, false)
            if shouldInspect(counter, inst, args) then
                task.spawn(record, counter, inst, "OnClientEvent", args, nil, nil)
            end
        end)
    end
    eachService(function(service)
        local ok, list = pcall(function()
            return service:GetDescendants()
        end)
        if ok then
            for index, inst in ipairs(list) do
                connect(inst)
                pace(index, 2000)
            end
        end
        local okConnect, connection = pcall(function()
            return service.DescendantAdded:Connect(connect)
        end)
        if okConnect then
            connections[#connections + 1] = connection
        end
    end)
    local nilList = globalFn("getnilinstances")
    if type(nilList) == "function" then
        local ok, list = pcall(nilList)
        if ok and type(list) == "table" then
            for _, inst in ipairs(list) do
                local okClass, class = pcall(getClass, inst)
                if okClass and NETWORK_CLASS[class] then
                    connect(inst)
                end
            end
        end
    end
end

local refreshSpyButton

local function spyFlush()
    if spy.log then
        spy.log:flush()
    end
    if spy.paste then
        spy.paste:flush()
    end
end

local function writeSpySummary()
    spyFlush()
    local writer = newWriter("RemoteSpy/Summary.txt")
    local rows = {}
    for _, counter in ipairs(spy.order) do
        rows[#rows + 1] = counter
    end
    table.sort(rows, function(a, b)
        return a.n > b.n
    end)
    writer:line(string.format("%-6s %-22s %8s %8s %10s  %s", "DIR", "CLASS", "TOTAL", "LOGGED", "DUPES", "REMOTE"))
    for _, counter in ipairs(rows) do
        writer:line(string.format("%-6s %-22s %8d %8d %10d  %s", counter.direction, counter.class, counter.n, counter.logged, counter.duplicates, counter.name))
        if #counter.schemaList > 0 then
            writer:line("       args   : " .. table.concat(counter.schemaList, " | "))
        end
        if counter.sample then
            writer:line("       sample : " .. counter.sample)
        end
        local callerText = callerSummary(counter)
        if callerText then
            writer:line("       from   : " .. callerText)
        end
        local interval = intervalInfo(counter)
        if interval then
            writer:line("       interval: " .. formatInterval(interval))
        end
    end
    writer:line("")
    writer:line(string.format("total calls: %d  total logged: %d  unique remotes: %d", spy.total, spy.logged, #rows))
    writer:close()
end

local function spySave()
    writeSpySummary()
    setStatus("spy log saved to " .. ROOT .. "/RemoteSpy")
end

local function spyStart()
    if state.spyOn then
        return
    end
    if not HAS_WRITE then
        setStatus("writefile not available in this executor")
        return
    end
    if not spy.log then
        spy.log = newWriter("RemoteSpy/Log.txt")
        spy.paste = newWriter("RemoteSpy/PasteReady.lua")
        spy.startedAt = os.clock()
        spy.log:line(string.format("Remote Spy | PlaceId %s | cap per remote: %d | C>S client to server, S>C server to client", tostring(game.PlaceId), CONFIG.SpyMaxLogsPerRemote))
        spy.log:line("")
    end
    hookClientEvents()
    for _, remote in ipairs(collectRemotes(false)) do
        counterFor("C>S", remote)
        if remote:IsA("RemoteEvent") or remote:IsA("UnreliableRemoteEvent") then
            counterFor("S>C", remote)
        end
    end
    local namecallOk = installNamecallHook()
    local functionOk = installFunctionHooks()
    local hooked = namecallOk or functionOk
    state.spyOn = true
    setStatus(hooked and "spy active (C>S and S>C)" or "spy active, S>C only (namecall hook unavailable)")
    if refreshSpyButton then
        refreshSpyButton()
    end
end

local function spyStop()
    state.spyOn = false
    spySave()
    setStatus("spy stopped, log saved")
    if refreshSpyButton then
        refreshSpyButton()
    end
end

local function spyReset()
    spyFlush()
    spy.counters = { ["C>S"] = {}, ["S>C"] = {} }
    spy.order = {}
    spy.total, spy.logged, spy.sequence = 0, 0, 0
    spy.startedAt = os.clock()
    spy.log = newWriter("RemoteSpy/Log.txt")
    spy.paste = newWriter("RemoteSpy/PasteReady.lua")
    spy.log:line(string.format("Remote Spy | PlaceId %s | cap per remote: %d | C>S client to server, S>C server to client", tostring(game.PlaceId), CONFIG.SpyMaxLogsPerRemote))
    spy.log:line("")
    setStatus("spy counters and log reset")
end

task.spawn(function()
    local ticks = 0
    while state.alive do
        task.wait(5)
        spyFlush()
        ticks = ticks + 1
        if state.spyOn and ticks % 6 == 0 then
            pcall(writeSpySummary)
        end
    end
end)

local acm = {
    events = 0,
    stats = {},
    withBehavior = {},
    flags = {},
    hist = {},
    charConns = {},
    limits = {},
    prev = {},
    ignoreUntil = 0,
    probes = {},
    lastInteract = setmetatable({}, { __mode = "k" }),
    holdStart = setmetatable({}, { __mode = "k" }),
    hooked = setmetatable({}, { __mode = "k" }),
    instCount = setmetatable({}, { __mode = "k" }),
    moverBorn = setmetatable({}, { __mode = "k" }),
    hookCount = 0,
    lastInput = os.clock(),
    held = 0,
    moverClasses = {
        BodyVelocity = true, BodyGyro = true, BodyPosition = true, BodyForce = true, BodyAngularVelocity = true,
        BodyThrust = true, RocketPropulsion = true, LinearVelocity = true, VectorForce = true, AlignPosition = true,
        AlignOrientation = true, LineForce = true, Torque = true, AngularVelocity = true,
    },
    reactionKinds = {
        MATI = true, RESPAWN = true, KARAKTER_DIHAPUS = true, TELEPORT_BALIK = true, KICK_PESAN = true,
        KICK_DIPANGGIL = true, PLAYER_DILEPAS = true, ROOT_DIHAPUS = true, BODYMOVER_DIHAPUS = true,
    },
    probeMethods = {
        GetTouchingParts = true, GetConnectedParts = true, GetNetworkOwner = true, GetNetworkOwnershipAuto = true,
        Raycast = true, FindPartOnRay = true, FindPartOnRayWithIgnoreList = true, FindPartOnRayWithWhitelist = true,
        GetState = true, IsMouseButtonPressed = true, GetMouseLocation = true, GetLastInputType = true,
        IsKeyDown = true, GetNetworkPing = true, GetServerTimeNow = true,
    },
    lastFlagAt = nil,
    startedAt = 0,
    writer = nil,
}

function acm.recentRemotes(window)
    local now, out, seen = os.clock(), {}, {}
    for index = #spy.recent, 1, -1 do
        local item = spy.recent[index]
        if now - item.t > window then
            break
        end
        local key = item.d .. item.name
        if not seen[key] then
            seen[key] = true
            out[#out + 1] = string.format("%s %s (-%.2f dtk)", item.d, item.name, now - item.t)
            if #out >= 6 then
                break
            end
        end
    end
    return #out > 0 and table.concat(out, "; ") or "-"
end

function acm.behavior()
    local parts = {}
    if acm.flags.speed then
        parts[#parts + 1] = string.format("SPEED %.1f stud/sec (WalkSpeed cap %.1f)", acm.flags.speed.peak, acm.flags.speed.walk)
    end
    if acm.flags.fly then
        parts[#parts + 1] = string.format("FLOATING %.1f sec", os.clock() - acm.flags.fly.since)
    end
    local anomaly = acm.lastAnomaly
    if anomaly and os.clock() - anomaly.t <= 5 then
        parts[#parts + 1] = string.format("INTERACTION ANOMALY %s (%.1f sec ago)", anomaly.label, os.clock() - anomaly.t)
    end
    return #parts > 0 and table.concat(parts, " + ") or "normal"
end

function acm.allow(key)
    local now = os.clock()
    local list = acm.limits[key] or {}
    acm.limits[key] = list
    for index = #list, 1, -1 do
        if now - list[index] > 3 then
            table.remove(list, index)
        end
    end
    if #list >= 4 then
        return false
    end
    list[#list + 1] = now
    return true
end

function acm.log(kind, text, quiet)
    acm.stats[kind] = (acm.stats[kind] or 0) + 1
    local anomaly = acm.lastAnomaly
    if anomaly and os.clock() - anomaly.t <= 5 and (acm.reactionKinds[kind] or text:find("ROLLBACK", 1, true)) then
        text = text .. string.format(" | preceded by interaction anomaly %s (%.1f sec ago)", anomaly.label, os.clock() - anomaly.t)
        acm.stats["REACTION_AFTER_ANOMALY"] = (acm.stats["REACTION_AFTER_ANOMALY"] or 0) + 1
    end
    local behavior = acm.behavior()
    if behavior ~= "normal" and not quiet then
        acm.withBehavior[kind] = (acm.withBehavior[kind] or 0) + 1
    end
    if quiet or acm.events >= CONFIG.ACMonitorMaxEvents or not acm.writer then
        return
    end
    acm.events = acm.events + 1
    acm.writer:line(string.format("[%03d] %s  %-16s %s", acm.events, formatElapsed(os.clock() - acm.startedAt), kind, text))
    acm.writer:line("       local behavior: " .. behavior)
    acm.writer:line("       recent remotes: " .. acm.recentRemotes(2))
    acm.writer:line("")
    acm.writer:flush()
end

function acm.markFlag()
    acm.lastFlagAt = os.clock()
end

function acm.step()
    local char = LocalPlayer.Character
    local root = char and char:FindFirstChild("HumanoidRootPart")
    local hum = char and char:FindFirstChildOfClass("Humanoid")
    if not root or not hum then
        acm.last = nil
        return
    end
    local now, pos = os.clock(), root.Position
    local last = acm.last
    acm.last = { pos = pos, t = now }
    local hist = acm.hist
    if #hist == 0 or now - hist[#hist].t >= 0.25 then
        hist[#hist + 1] = { pos = pos, t = now }
        if #hist > 14 then
            table.remove(hist, 1)
        end
    end
    if not last or now < acm.ignoreUntil then
        return
    end
    local step = pos - last.pos
    local span = math.max(now - last.t, 1 / 240)
    local flat = Vector3.new(step.X, 0, step.Z).Magnitude

    if step.Magnitude >= CONFIG.ACJumpStuds then
        local kind, detail = "TELEPORT", "jumped to a new position"
        for index = 1, #hist - 2 do
            local old = hist[index]
            if (old.pos - pos).Magnitude < 8 and (old.pos - last.pos).Magnitude >= CONFIG.ACJumpStuds and now - old.t >= 0.3 then
                kind, detail = "TELEPORT_BACK", string.format("returned to a position from %.1f sec ago (rubber-band)", now - old.t)
                break
            end
        end
        acm.log(kind, string.format("%s | %.1f studs in %.3f sec | (%.0f,%.0f,%.0f) -> (%.0f,%.0f,%.0f)", detail, step.Magnitude, span, last.pos.X, last.pos.Y, last.pos.Z, pos.X, pos.Y, pos.Z))
        acm.hist = { { pos = pos, t = now } }
        acm.accum = nil
        return
    end

    local accum = acm.accum
    if not accum then
        accum = { dist = 0, time = 0, peak = 0 }
        acm.accum = accum
    end
    accum.dist = accum.dist + flat
    accum.time = accum.time + span
    if accum.time >= 0.5 then
        local speed = accum.dist / accum.time
        local walk = math.max(hum.WalkSpeed, 1)
        local over = speed > walk * CONFIG.ACSpeedFactor + 2
        if over then
            accum.over = (accum.over or 0) + 1
            local flag = acm.flags.speed
            if flag then
                flag.peak = math.max(flag.peak, speed)
            elseif accum.over >= 2 then
                acm.flags.speed = { since = now, peak = speed, walk = walk }
                acm.markFlag()
                acm.log("SPEED_START", string.format("measured speed %.1f stud/sec, WalkSpeed %.1f", speed, walk))
            end
        else
            accum.over = 0
            local flag = acm.flags.speed
            if flag then
                acm.flags.speed = nil
                acm.log("SPEED_END", string.format("lasted %.1f sec, peak %.1f stud/sec", now - flag.since, flag.peak), false)
            end
        end
        accum.dist, accum.time = 0, 0
    end

    local stateType = hum:GetState()
    local excluded = stateType == Enum.HumanoidStateType.Climbing or stateType == Enum.HumanoidStateType.Seated
        or stateType == Enum.HumanoidStateType.Swimming or stateType == Enum.HumanoidStateType.Dead
        or stateType == Enum.HumanoidStateType.PlatformStanding or hum.Sit
    local hovering = not excluded and hum.FloorMaterial == Enum.Material.Air and math.abs(step.Y) / span < 2
    if hovering then
        acm.hoverSince = acm.hoverSince or now
        if not acm.flags.fly and now - acm.hoverSince >= CONFIG.ACFlySeconds then
            acm.flags.fly = { since = acm.hoverSince }
            acm.markFlag()
            acm.log("FLY_START", string.format("hovering in air >= %.1f sec without falling, y=%.1f", CONFIG.ACFlySeconds, pos.Y))
        end
    else
        acm.hoverSince = nil
        if acm.flags.fly then
            local flag = acm.flags.fly
            acm.flags.fly = nil
            acm.log("FLY_END", string.format("hovered %.1f sec", now - flag.since))
        end
    end
end

function acm.watchProperty(inst, property, kind)
    local okRead, value = pcall(function()
        return inst[property]
    end)
    if not okRead then
        return
    end
    local current = value
    acm.charConns[#acm.charConns + 1] = inst:GetPropertyChangedSignal(property):Connect(function()
        local okNew, new = pcall(function()
            return inst[property]
        end)
        if not okNew then
            return
        end
        local old = current
        current = new
        local tag = ""
        local record = acm.prev[kind .. property]
        if record and record.value == new and os.clock() - record.t < 3 then
            tag = "  [ROLLBACK: reverted to previous value within 3 sec, likely restored by server or script]"
        end
        acm.prev[kind .. property] = { value = old, t = os.clock() }
        acm.log(kind, string.format("%s: %s -> %s%s", property, tostring(old), tostring(new), tag), not acm.allow(kind .. property))
        if tag ~= "" then
            acm.stats["ROLLBACK"] = (acm.stats["ROLLBACK"] or 0) + 1
        end
    end)
end

function acm.bindCharacter(char)
    for _, connection in ipairs(acm.charConns) do
        pcall(function()
            connection:Disconnect()
        end)
    end
    acm.charConns = {}
    acm.hist, acm.last, acm.accum, acm.flags, acm.hoverSince = {}, nil, nil, {}, nil
    acm.ignoreUntil = os.clock() + 1.5
    local hum = char:WaitForChild("Humanoid", 10)
    local root = char:WaitForChild("HumanoidRootPart", 10)
    if hum then
        for _, property in ipairs({ "WalkSpeed", "JumpPower", "JumpHeight", "HipHeight", "PlatformStand", "Sit", "MaxHealth", "AutoRotate" }) do
            pcall(acm.watchProperty, hum, property, "HUMANOID")
        end
        local lastHealth = hum.Health
        acm.charConns[#acm.charConns + 1] = hum.HealthChanged:Connect(function(health)
            local old = lastHealth
            lastHealth = health
            if health <= 0 then
                acm.log("DEATH", string.format("health %.0f -> 0 (last flag %s sec ago)", old, acm.lastFlagAt and string.format("%.1f", os.clock() - acm.lastFlagAt) or "-"))
            elseif old - health >= math.max(hum.MaxHealth * 0.5, 30) then
                acm.log("BIG_DAMAGE", string.format("health %.0f -> %.0f", old, health))
            end
        end)
        local watched = {
            [Enum.HumanoidStateType.Physics] = true,
            [Enum.HumanoidStateType.FallingDown] = true,
            [Enum.HumanoidStateType.Ragdoll] = true,
            [Enum.HumanoidStateType.PlatformStanding] = true,
            [Enum.HumanoidStateType.Dead] = true,
        }
        acm.charConns[#acm.charConns + 1] = hum.StateChanged:Connect(function(oldState, newState)
            if newState == Enum.HumanoidStateType.Jumping and (oldState == Enum.HumanoidStateType.Freefall or oldState == Enum.HumanoidStateType.Jumping) then
                acm.log("AIR_JUMP", "jumped while airborne (previous state " .. tostring(oldState) .. ")", not acm.allow("airjump"))
            end
            if watched[newState] then
                acm.log("STATE", "humanoid entered state " .. tostring(newState), not acm.allow("state"))
            end
        end)
    end
    acm.charConns[#acm.charConns + 1] = char.DescendantAdded:Connect(function(inst)
        if acm.moverClasses[inst.ClassName] then
            acm.moverBorn[inst] = os.clock()
            acm.log("BODYMOVER_ADDED", inst.ClassName .. " added on " .. fullName(inst), not acm.allow("mover"))
        end
    end)
    acm.charConns[#acm.charConns + 1] = char.DescendantRemoving:Connect(function(inst)
        local born = acm.moverBorn[inst]
        if born then
            acm.moverBorn[inst] = nil
            acm.log("BODYMOVER_REMOVED", string.format("%s removed after %.1f sec (game or anti-cheat cleanup)", inst.ClassName, os.clock() - born), not acm.allow("mover"))
        end
    end)
    for _, partName in ipairs({ "HumanoidRootPart", "Head", "UpperTorso", "Torso", "LowerTorso" }) do
        local part = char:FindFirstChild(partName)
        if part and part:IsA("BasePart") then
            pcall(acm.watchProperty, part, "CanCollide", "PART_" .. partName)
        end
    end
    if root then
        pcall(acm.watchProperty, root, "Anchored", "ROOT")
        acm.charConns[#acm.charConns + 1] = root.AncestryChanged:Connect(function(_, parent)
            if not parent then
                acm.log("ROOT_REMOVED", "HumanoidRootPart detached from character")
            end
        end)
    end
end

function acm.distanceTo(inst)
    local char = LocalPlayer.Character
    local root = char and char:FindFirstChild("HumanoidRootPart")
    if not root then
        return nil
    end
    local node = inst
    for _ = 1, 5 do
        if not node then
            break
        end
        local okDist, dist = pcall(function()
            if node:IsA("BasePart") then
                return (node.Position - root.Position).Magnitude
            elseif node:IsA("Attachment") then
                return (node.WorldPosition - root.Position).Magnitude
            elseif node:IsA("Model") then
                return (node:GetPivot().Position - root.Position).Magnitude
            end
        end)
        if okDist and dist then
            return dist
        end
        node = node.Parent
    end
    return nil
end

function acm.interact(kind, inst)
    local now = os.clock()
    local last = acm.lastInteract[inst]
    if last and now - last < 0.05 then
        return
    end
    acm.lastInteract[inst] = now
    local flags = {}
    local dist = acm.distanceTo(inst)
    local maxDist, hold, label
    pcall(function()
        maxDist = inst.MaxActivationDistance
    end)
    pcall(function()
        hold = inst.HoldDuration
    end)
    pcall(function()
        label = inst.ActionText ~= "" and inst.ActionText or inst.ObjectText
    end)
    if dist and maxDist and dist > maxDist + 1 then
        flags[#flags + 1] = string.format("OUT OF RANGE (%.1f > %.1f)", dist, maxDist)
    end
    local sinceInput = acm.held > 0 and 0 or now - acm.lastInput
    if sinceInput > 3 then
        flags[#flags + 1] = string.format("NO INPUT %.0f sec", sinceInput)
    end
    if kind == "PROMPT" and hold and hold > 0 then
        local began = acm.holdStart[inst]
        if not began or now - began < hold - 0.15 then
            flags[#flags + 1] = string.format("HOLD NOT FULL (needs %.2f sec, held %s)", hold, began and string.format("%.2f sec", now - began) or "no hold start")
        end
    end
    acm.holdStart[inst] = nil
    local count = (acm.instCount[inst] or 0) + 1
    acm.instCount[inst] = count
    local name = fullName(inst)
    local anomalous = #flags > 0
    if anomalous then
        acm.lastAnomaly = { label = kind .. " " .. inst.Name, t = now }
        acm.markFlag()
    end
    local text = string.format("%s%s | dist %s%s%s", name, label and label ~= "" and (" \"" .. label .. "\"") or "", dist and string.format("%.1f", dist) or "?", maxDist and string.format(" / max %.1f", maxDist) or "", hold and string.format(" | hold %.2f", hold) or "")
    if anomalous then
        text = text .. " | " .. table.concat(flags, "; ")
    end
    local quiet = not anomalous and count > 2
    task.delay(0.8, function()
        local list, seen = {}, {}
        for _, item in ipairs(spy.recent) do
            if item.t >= now and item.d == "C>S" and not seen[item.name] then
                seen[item.name] = true
                list[#list + 1] = item.name
            end
        end
        acm.log(kind .. (anomalous and "_ANOMALY" or ""), text .. " | remote C>S after: " .. (#list > 0 and table.concat(list, ", ") or "none"), quiet)
    end)
end

function acm.hookInteractive(inst)
    if acm.hooked[inst] or acm.hookCount >= 400 then
        return
    end
    local class = inst.ClassName
    local signal, kind
    if class == "ProximityPrompt" then
        signal, kind = inst.Triggered, "PROMPT"
    elseif class == "ClickDetector" then
        signal, kind = inst.MouseClick, "CLICK"
    elseif class == "Tool" then
        signal, kind = inst.Activated, "TOOL"
    else
        return
    end
    acm.hooked[inst] = true
    acm.hookCount = acm.hookCount + 1
    connections[#connections + 1] = signal:Connect(function(player)
        if kind == "TOOL" or player == LocalPlayer then
            acm.interact(kind, inst)
        end
    end)
end

function acm.probe(target, method)
    local data = acm.probes[method]
    if not data then
        data = { n = 0, callers = {} }
        acm.probes[method] = data
    end
    data.n = data.n + 1
    if data.n > 40 and data.n % 200 ~= 0 then
        return
    end
    local name
    if type(getcallingscript) == "function" then
        local okCaller, script = pcall(getcallingscript)
        if okCaller and script then
            name = fullName(script)
        end
    end
    if not name then
        local frames = captureStack()
        name = frames and (frames[1]:match("^(.-):%d+") or frames[1]) or "(unknown caller)"
    end
    data.callers[name] = (data.callers[name] or 0) + 1
end

function acm.probeSummary(writer)
    writer:line("game scripts calling probed methods (namecall hook). Caller counts are sampled: first 40 calls, then every 200th.")
    if not env.MeowXHookInstalled then
        writer:line("(namecall hook not active in this executor, probe unavailable)")
        return
    end
    local meaning = {
        GetTouchingParts = "checks physical contact (noclip) or distance trigger",
        GetConnectedParts = "checks character physics structure",
        GetNetworkOwner = "checks physics ownership (detects physics manipulation)",
        GetNetworkOwnershipAuto = "checks physics ownership",
        Raycast = "checks floor, wall, or line-of-sight (fly, noclip, interaction distance)",
        FindPartOnRay = "checks floor, wall, or line-of-sight",
        FindPartOnRayWithIgnoreList = "checks floor, wall, or line-of-sight",
        FindPartOnRayWithWhitelist = "checks floor, wall, or line-of-sight",
        GetState = "checks humanoid state (fly, air jump)",
        IsMouseButtonPressed = "checks real input (anti auto-click)",
        GetMouseLocation = "checks real mouse position (anti auto-click)",
        GetLastInputType = "checks last input type (anti macro)",
        IsKeyDown = "checks a real key press",
        GetNetworkPing = "checks ping or lag-switch",
        GetServerTimeNow = "syncs server time",
    }
    local methods = {}
    for method in pairs(acm.probes) do
        methods[#methods + 1] = method
    end
    table.sort(methods)
    if #methods == 0 then
        writer:line("(no calls recorded yet, play the game then re-run the dump)")
        return
    end
    for _, method in ipairs(methods) do
        local data = acm.probes[method]
        writer:line(string.format("  %s  total %d  (%s)", method, data.n, meaning[method] or ""))
        local list = {}
        for path, count in pairs(data.callers) do
            list[#list + 1] = { path = path, count = count }
        end
        table.sort(list, function(a, b)
            return a.count > b.count
        end)
        for index = 1, math.min(#list, 4) do
            writer:line(string.format("      from %s (sample %d)", list[index].path, list[index].count))
        end
    end
end

function acm.start()
    if acm.started or not CONFIG.ACMonitor or not HAS_WRITE then
        return
    end
    acm.started = true
    acm.startedAt = os.clock()
    acm.writer = newWriter("RemoteSpy/ACReactions.txt")
    acm.writer:line("anti-cheat reactions visible on the client | PlaceId " .. tostring(game.PlaceId))
    acm.writer:line("logged: teleport and rubber-banding, speed, floating, Humanoid changes, death, reset, kick. Each event includes local behavior and recent remotes.")
    acm.writer:line("note: changes from your own scripts are logged too, compare against local behavior. server-side checks aren't visible directly, only their effects.")
    acm.writer:line("")
    acm.writer:flush()
    env.MeowXKickNotify = function(target)
        if target ~= LocalPlayer then
            return
        end
        local frames = captureStack()
        local caller
        if type(getcallingscript) == "function" then
            local okCaller, script = pcall(getcallingscript)
            if okCaller and script then
                caller = fullName(script)
            end
        end
        acm.log("KICK_CALLED", string.format("LocalPlayer:Kick called by %s | stack %s", tostring(caller), frames and table.concat(frames, " < ", 1, math.min(#frames, 4)) or "-"))
    end
    env.MeowXProbe = acm.probe
    env.MeowXProbeMethods = acm.probeMethods
    connections[#connections + 1] = UserInputService.InputBegan:Connect(function()
        acm.lastInput = os.clock()
        acm.held = acm.held + 1
    end)
    connections[#connections + 1] = UserInputService.InputEnded:Connect(function()
        acm.lastInput = os.clock()
        acm.held = math.max(acm.held - 1, 0)
    end)
    connections[#connections + 1] = UserInputService.WindowFocusReleased:Connect(function()
        acm.held = 0
    end)
    pcall(function()
        local prompts = game:GetService("ProximityPromptService")
        connections[#connections + 1] = prompts.PromptButtonHoldBegan:Connect(function(prompt)
            acm.holdStart[prompt] = os.clock()
        end)
        connections[#connections + 1] = prompts.PromptButtonHoldEnded:Connect(function(prompt)
            local began = acm.holdStart[prompt]
            local hold = prompt.HoldDuration
            if began and hold > 0 and os.clock() - began < hold - 0.15 then
                acm.log("PROMPT_HOLD_CANCELLED", string.format("%s released after %.2f sec of %.2f sec", fullName(prompt), os.clock() - began, hold), true)
            end
        end)
        connections[#connections + 1] = prompts.PromptTriggered:Connect(function(prompt, player)
            if player == LocalPlayer then
                acm.interact("PROMPT", prompt)
            end
        end)
    end)
    task.spawn(function()
        local roots = { workspace, LocalPlayer:FindFirstChildOfClass("Backpack") }
        for _, root in ipairs(roots) do
            local okList, list = pcall(function()
                return root:GetDescendants()
            end)
            if okList then
                for index, inst in ipairs(list) do
                    if index > 150000 then
                        break
                    end
                    acm.hookInteractive(inst)
                    if index % 3000 == 0 then
                        task.wait()
                    end
                end
            end
            connections[#connections + 1] = root.DescendantAdded:Connect(acm.hookInteractive)
        end
    end)
    connections[#connections + 1] = game:GetService("RunService").Heartbeat:Connect(function()
        if state.alive then
            pcall(acm.step)
        end
    end)
    connections[#connections + 1] = LocalPlayer.CharacterAdded:Connect(function(char)
        local since = acm.lastFlagAt and string.format("%.1f sec after the last suspicious behavior", os.clock() - acm.lastFlagAt) or "no suspicious behavior before this"
        acm.log("RESPAWN", "new character, " .. since)
        task.spawn(acm.bindCharacter, char)
    end)
    connections[#connections + 1] = LocalPlayer.CharacterRemoving:Connect(function()
        acm.log("CHARACTER_REMOVED", "character removed (reset or respawn)")
    end)
    connections[#connections + 1] = LocalPlayer.AncestryChanged:Connect(function(_, parent)
        if not parent then
            acm.log("PLAYER_DETACHED", "LocalPlayer detached from Players (kick or disconnect)")
        end
    end)
    pcall(function()
        local gui = game:GetService("GuiService")
        connections[#connections + 1] = gui.ErrorMessageChanged:Connect(function()
            local okMessage, message = pcall(gui.GetErrorMessage, gui)
            if okMessage and type(message) == "string" and message ~= "" then
                acm.log("KICK_MESSAGE", "error message: " .. message:sub(1, 300))
            end
        end)
    end)
    if LocalPlayer.Character then
        task.spawn(acm.bindCharacter, LocalPlayer.Character)
    end
end

function acm.summary(writer)
    writer:line("logged live to RemoteSpy/ACReactions.txt as events happen. Summary:")
    if not acm.started then
        writer:line("(monitor not active)")
        return
    end
    local kinds = {}
    for kind in pairs(acm.stats) do
        kinds[#kinds + 1] = kind
    end
    table.sort(kinds)
    if #kinds == 0 then
        writer:line("(no events yet. try running fast or flying for a moment then re-run the dump to capture anti-cheat reactions)")
        return
    end
    for _, kind in ipairs(kinds) do
        writer:line(string.format("  %-18s %4d times  (while speed/fly active: %d)", kind, acm.stats[kind], acm.withBehavior[kind] or 0))
    end
    writer:line("")
    writer:line("quick read:")
    local function has(kind)
        return (acm.stats[kind] or 0) > 0
    end
    if has("TELEPORT_BACK") then
        writer:line("  - position reverted: a position or speed check (server or script) is moving the character back.")
    end
    if (acm.stats["ROLLBACK"] or 0) > 0 then
        writer:line("  - Humanoid or Anchored value reverted to its original value: a script restores the property, see section F (Watchers).")
    end
    if (acm.withBehavior["DEATH"] or 0) > 0 or (acm.withBehavior["RESPAWN"] or 0) > 0 then
        writer:line("  - death or reset happened while speed or fly was active: a punishment reset for that behavior.")
    end
    if has("KICK_MESSAGE") or has("KICK_CALLED") or has("PLAYER_DETACHED") then
        writer:line("  - a kick or disconnect occurred, see the KICK_* lines in ACReactions.txt for the message and stack.")
    end
    if not (has("TELEPORT_BACK") or has("DEATH") or has("KICK_MESSAGE")) and (has("SPEED_START") or has("FLY_START")) then
        writer:line("  - speed or fly was detected locally but no reaction followed: the threshold tested didn't trigger a check.")
    end
    if (acm.stats["REACTION_AFTER_ANOMALY"] or 0) > 0 then
        writer:line("  - a reaction (death, reset, kick, teleport back, property restored) happened within 5 sec of an interaction anomaly: the server likely validates interaction distance, hold, or input.")
    end
    if (acm.stats["PROMPT_ANOMALY"] or 0) + (acm.stats["CLICK_ANOMALY"] or 0) + (acm.stats["TOOL_ANOMALY"] or 0) > 0 and (acm.stats["REACTION_AFTER_ANOMALY"] or 0) == 0 then
        writer:line("  - an interaction anomaly (out of range, hold not full, no input) happened with no visible reaction: any server-side validation isn't punishing directly, or isn't signaling the client.")
    end
    if has("BODYMOVER_REMOVED") then
        writer:line("  - a BodyMover/LinearVelocity on the character was removed by another script: cleanup for fly or speed, see section F.")
    end
    if has("AIR_JUMP") then
        writer:line("  - an air jump was detected on your character, check whether a reaction followed.")
    end
    writer:line("  - server-side checks aren't visible from the client. Only their effects (teleport back, death, kick, property restored) show up here.")
end

local REMOTE_CATEGORIES = {
    { "Collect and Farm", { "collect", "pickup", "coin", "claim", "harvest", "gather", "loot", "orb", "drop", "farm", "mine", "swing", "click", "tap" } },
    { "Egg and Pet", { "egg", "hatch", "pet", "equip", "evolve", "fuse", "mutat" } },
    { "Buy and Upgrade", { "buy", "purchase", "upgrade", "shop", "sell", "unlock", "craft" } },
    { "Rebirth and Progression", { "rebirth", "prestige", "ascend", "level", "stage", "obby", "finish" } },
    { "Teleport and World", { "teleport", "warp", "zone", "world", "area", "island", "enter", "travel" } },
    { "Combat", { "attack", "damage", "hit", "skill", "ability", "kill", "boss", "mob", "shoot", "fire", "weapon" } },
    { "Reward and Code", { "reward", "daily", "spin", "code", "redeem", "quest", "mission", "gift", "bonus" } },
    { "Settings and Social", { "setting", "chat", "trade", "friend", "party", "invite", "notify", "message" } },
    { "Data and State", { "data", "state", "info", "get", "load", "save", "sync", "update", "fetch" } },
}

local KEY_FUNCTIONS = {
    "hookfunction", "hookmetamethod", "getnamecallmethod", "checkcaller", "getgc", "getconnections", "getsenv",
    "decompile", "firesignal", "fireproximityprompt", "fireclickdetector", "firetouchinterest", "request",
    "queue_on_teleport", "writefile", "readfile", "setclipboard",
}

local function categorizeRemote(name)
    local lowered = name:lower()
    for _, group in ipairs(REMOTE_CATEGORIES) do
        for _, word in ipairs(group[2]) do
            if lowered:find(word, 1, true) then
                return group[1]
            end
        end
    end
    return "Other"
end

local AC_CATEGORY = "Anti-Cheat and Security (candidate)"

local function wordSet(list)
    local set = {}
    for _, word in ipairs(list) do
        set[word] = true
    end
    return set
end

local AC_REMOTE_WORDS = wordSet({
    "ban", "bans", "banned", "kick", "kicked", "report", "flag", "flagged", "detect", "detected", "detection",
    "cheat", "cheater", "cheats", "exploit", "exploits", "exploiter", "hack", "hacker", "verify", "validate",
    "validation", "integrity", "heartbeat", "keepalive", "ping", "pong", "handshake", "token", "anticheat",
    "antiexploit", "antihack", "security", "secure", "telemetry", "analytics", "sanity", "punish", "violation",
    "suspicious", "hwid", "fingerprint", "checksum", "nonce", "sentinel", "watchdog", "guard",
})
local AC_NAME_STRONG = wordSet({
    "anticheat", "antiexploit", "antihack", "exploit", "exploits", "exploiter", "cheat", "cheats", "cheater",
    "security", "sentinel", "watchdog", "integrity", "tamper", "honeypot", "adonis", "hdadmin", "violation", "banlist",
})
local AC_NAME_WEAK = wordSet({
    "ban", "banned", "kick", "flag", "flagged", "guard", "detect", "detector", "detection", "verify", "validator",
    "validate", "protect", "protection", "shield", "sanity", "report", "secure", "hack", "hacker",
})

local MODULE_CATEGORIES = {
    { "Anti-Cheat and Security", wordSet({ "anticheat", "antiexploit", "security", "sentinel", "watchdog", "integrity", "tamper", "verify", "validator", "cheat", "exploit", "ban", "kick", "guard" }) },
    { "Network and Remote", wordSet({ "net", "network", "networking", "remote", "remotes", "packet", "bridge", "bridgenet", "bridgenet2", "comm", "comms", "replica", "event", "events", "blink", "zap" }) },
    { "Data and Config", wordSet({ "data", "config", "configs", "setting", "settings", "constants", "const", "stats", "shop", "items", "item", "pets", "eggs", "egg", "rarity", "rarities", "zones", "worlds", "upgrades", "quests", "codes", "products", "gamepass", "gamepasses", "multipliers", "definitions", "defs", "registry", "catalog" }) },
    { "UI and Display", wordSet({ "ui", "gui", "menu", "hud", "window", "button", "frame", "popup", "notification", "notifications", "tooltip", "interface", "view", "screen", "theme" }) },
    { "Gameplay and Systems", wordSet({ "combat", "weapon", "pet", "farm", "mining", "hatch", "spawn", "drops", "drop", "loot", "boss", "enemy", "mob", "npc", "rebirth", "teleport", "zone", "trade", "tool", "ability", "skill", "inventory", "currency", "reward", "quest" }) },
    { "Framework and Services", wordSet({ "service", "services", "controller", "controllers", "knit", "manager", "handler", "system", "core", "init", "main", "loader" }) },
    { "Library and Util", wordSet({ "util", "utils", "utility", "helper", "helpers", "lib", "library", "maid", "janitor", "trove", "promise", "signal", "fusion", "roact", "react", "fastcast", "tween", "math", "table", "string", "format", "formatter", "shared", "common", "class", "oop", "state", "store", "rodux", "matter", "cleaner", "timer", "scheduler", "thread", "fsm" }) },
}

local function splitWords(name)
    local spaced = tostring(name):gsub("(%l)(%u)", "%1 %2"):gsub("(%u)(%u%l)", "%1 %2"):gsub("[^%w]+", " ")
    local words = {}
    for word in spaced:lower():gmatch("%S+") do
        words[#words + 1] = word
    end
    return words
end

local function firstWordIn(name, set)
    local words = splitWords(name)
    for _, word in ipairs(words) do
        if set[word] then
            return word
        end
    end
    local joined = table.concat(words)
    if set[joined] then
        return joined
    end
    return nil
end

local function categorizeModule(path)
    local name = tostring(path):match("([^%.]+)$") or tostring(path)
    local words = splitWords(name)
    for _, group in ipairs(MODULE_CATEGORIES) do
        for _, word in ipairs(words) do
            if group[2][word] then
                return group[1]
            end
        end
    end
    return "Other"
end

local executorCheck
local function functionOwner(fn)
    if type(fn) ~= "function" then
        return nil
    end
    if executorCheck == nil then
        executorCheck = false
        for _, name in ipairs({ "isexecutorclosure", "checkclosure", "is_executor_closure", "is_synapse_function" }) do
            local candidate = globalFn(name)
            if type(candidate) == "function" then
                executorCheck = candidate
                break
            end
        end
    end
    if executorCheck then
        local okExec, isExec = pcall(executorCheck, fn)
        if okExec and isExec then
            return nil
        end
    end
    local okSource, source = pcall(debug.info, fn, "s")
    local okLine, line = pcall(debug.info, fn, "l")
    local okName, name = pcall(debug.info, fn, "n")
    return {
        source = okSource and tostring(source) or "?",
        line = okLine and tonumber(line) or 0,
        name = (okName and type(name) == "string" and name ~= "") and name or "anonymous",
    }
end

local function connectionOwners(signal, limit)
    local getConn = globalFn("getconnections")
    if type(getConn) ~= "function" then
        return nil, "getconnections not available in this executor"
    end
    local ok, list = pcall(getConn, signal)
    if not ok or type(list) ~= "table" then
        return nil, "getconnections failed: " .. tostring(list)
    end
    local result = { owners = {}, total = 0, raw = #list, unreadable = 0 }
    for _, connection in ipairs(list) do
        local okFn, fn = pcall(function()
            return connection.Function
        end)
        if okFn and type(fn) == "function" then
            local info = functionOwner(fn)
            if info then
                result.total = result.total + 1
                if #result.owners < limit then
                    result.owners[#result.owners + 1] = info
                end
            end
        else
            result.unreadable = result.unreadable + 1
        end
    end
    return result
end

local function acRemoteReasons(remote, ref)
    local reasons, score = {}, 0
    local word = firstWordIn(remote.Name, AC_REMOTE_WORDS)
    if word then
        score = score + 3
        reasons[#reasons + 1] = "name contains '" .. word .. "'"
    end
    local parent, depth = remote.Parent, 0
    while parent and parent ~= game and parent.Parent ~= game and depth < 6 do
        local folderWord = firstWordIn(parent.Name, AC_REMOTE_WORDS)
        if folderWord then
            score = score + 2
            reasons[#reasons + 1] = "folder '" .. parent.Name .. "' contains '" .. folderWord .. "'"
            break
        end
        parent = parent.Parent
        depth = depth + 1
    end
    for _, direction in ipairs({ "C>S", "S>C" }) do
        local info = intervalInfo(spy.counters[direction][remote])
        if info and info.periodic then
            score = score + 2
            reasons[#reasons + 1] = direction .. " periodic, " .. formatInterval(info)
            break
        end
    end
    if ref and ref.use and findings.acScripts then
        for _, use in ipairs(ref.use) do
            local rec = findings.acScripts[use.path]
            if rec and rec.score >= 8 and rec.confidence ~= "LOW" then
                score = score + 3
                reasons[#reasons + 1] = string.format("used by candidate anti-cheat script %s (score %d)", use.path, rec.score)
                break
            end
        end
    end
    return reasons, score
end

local function remoteInfo(remote)
    local ref = findings.remoteRefs and findings.remoteRefs[remote.Name]
    local reasons, score = acRemoteReasons(remote, ref)
    local info = {
        ref = ref,
        acScore = score,
        acReasons = reasons,
        category = score >= 4 and AC_CATEGORY or categorizeRemote(remote.Name),
        sent = spy.counters["C>S"][remote],
        received = spy.counters["S>C"][remote],
        modules = {},
        scripts = {},
    }
    if ref and ref.use then
        for _, use in ipairs(ref.use) do
            if use.class == "ModuleScript" then
                info.modules[#info.modules + 1] = use
            else
                info.scripts[#info.scripts + 1] = use
            end
        end
    end
    return info
end

local function ensureRequiredBy()
    local result = {}
    local byName = findings.moduleByName or {}
    for requirer, entry in pairs(findings.requires or {}) do
        for _, target in ipairs(entry.list) do
            local candidates = byName[target]
            if candidates then
                for _, modulePath in ipairs(candidates) do
                    if modulePath ~= requirer then
                        local bucket = result[modulePath]
                        if not bucket then
                            bucket = {}
                            result[modulePath] = bucket
                        end
                        bucket[#bucket + 1] = { path = requirer, ambiguous = #candidates > 1, line = entry.set[target] }
                    end
                end
            end
        end
    end
    for _, bucket in pairs(result) do
        table.sort(bucket, function(a, b)
            return a.path < b.path
        end)
    end
    return result
end

local function requirerText(requiredBy, modulePath, classOf, limit)
    local bucket = requiredBy[modulePath]
    if not bucket or #bucket == 0 then
        return nil
    end
    local parts = {}
    for index = 1, math.min(#bucket, limit) do
        local item = bucket[index]
        local text = (classOf[item.path] or "?") .. " " .. item.path .. (item.ambiguous and " (name clash)" or "")
        if classOf[item.path] == "ModuleScript" then
            local upper = requiredBy[item.path]
            if upper and #upper > 0 then
                local names = {}
                for i = 1, math.min(#upper, 3) do
                    names[i] = upper[i].path
                end
                text = text .. " <- " .. table.concat(names, ", ")
            end
        end
        parts[#parts + 1] = text
    end
    if #bucket > limit then
        parts[#parts + 1] = "... +" .. (#bucket - limit)
    end
    return table.concat(parts, "; ")
end

local function addSection(writer, title)
    writer:line("")
    writer:line("==== " .. title .. " ====")
end

local function addLimited(writer, lines, limit, indent)
    for index = 1, math.min(#lines, limit) do
        writer:line(indent .. lines[index])
    end
    if #lines > limit then
        writer:line(indent .. "... +" .. (#lines - limit) .. " more lines, see the full file")
    end
end

local function buildBrief()
    local writer = newWriter("AI_BRIEF.txt")
    writer:line("GAME SUMMARY FOR SCRIPTING")
    writer:line("All data below comes straight from the running game. Use the paths, remote names, and argument samples exactly as written.")
    writer:line("An empty section means it hasn't been dumped yet, or genuinely doesn't exist in this game.")

    addSection(writer, "GAME IDENTITY")
    local okExec, execName, execVersion = pcall(identifyexecutor)
    writer:line("name       : " .. gameName)
    writer:line("PlaceId    : " .. tostring(game.PlaceId))
    writer:line("GameId     : " .. tostring(game.GameId))
    writer:line("player     : " .. LocalPlayer.Name .. " (" .. tostring(LocalPlayer.UserId) .. ")")
    writer:line("dump time  : " .. os.date("%Y-%m-%d %H:%M:%S"))
    writer:line("dump build : V9 (remote map 03b_RemoteMap.txt, deep anti-cheat scan 12_AntiCheat.txt)")
    writer:line("executor   : " .. (okExec and (tostring(execName) .. " " .. tostring(execVersion or "")) or "unknown"))
    local present = {}
    for _, name in ipairs(KEY_FUNCTIONS) do
        local value = globalFn(name)
        present[#present + 1] = name .. "=" .. ((type(value) == "function" or type(value) == "table") and "yes" or "no")
    end
    writer:line("executor functions: " .. table.concat(present, ", "))

    addSection(writer, "REMOTE SPY STATUS")
    writer:line(string.format("active: %s | calls seen: %d | calls logged: %d | remotes tracked: %d", tostring(state.spyOn), spy.total, spy.logged, #spy.order))
    if spy.total == 0 then
        writer:line("no calls recorded yet. play the game (collect, buy, hatch, teleport) then re-run the dump for full argument samples.")
    end

    addSection(writer, "PLAYER DATA")
    local shown = 0
    for _, inst in ipairs(LocalPlayer:GetDescendants()) do
        if shown >= 200 then
            writer:line("... cut off at 200 values")
            break
        end
        if inst:IsA("ValueBase") and not inst:FindFirstAncestorOfClass("PlayerGui") and not inst:FindFirstAncestorOfClass("PlayerScripts") then
            shown = shown + 1
            writer:line(string.format("%-14s %s = %s", inst.ClassName, luaPath(inst), serialize(prop(inst, "Value"), 0, nil, false)))
        end
    end
    dumpValue(writer, "LocalPlayer attributes", LocalPlayer:GetAttributes(), 0, {})
    if LocalPlayer.Character then
        dumpValue(writer, "character attributes", LocalPlayer.Character:GetAttributes(), 0, {})
    end

    addSection(writer, "REMOTE CATALOG")
    local rows = {}
    for _, remote in ipairs(collectRemotes(false)) do
        rows[#rows + 1] = { remote = remote, path = fullName(remote), category = remoteInfo(remote).category }
    end
    table.sort(rows, function(a, b)
        if a.category ~= b.category then
            return a.category < b.category
        end
        return a.path < b.path
    end)
    writer:line("total remotes: " .. #rows)
    local currentCategory
    for _, row in ipairs(rows) do
        local remote = row.remote
        if row.category ~= currentCategory then
            currentCategory = row.category
            writer:line("")
            writer:line("[" .. currentCategory .. "]")
        end
        local usage = remote:IsA("RemoteFunction") and ":InvokeServer(...)" or ":FireServer(...)"
        writer:line(string.format("%s  %s%s", remote.ClassName, luaPath(remote), usage))
        local sent = spy.counters["C>S"][remote]
        if sent and sent.n > 0 then
            writer:line(string.format("    sent by client   : %d times, %d logged", sent.n, sent.logged))
            if #sent.schemaList > 0 then
                writer:line("    argument types   : " .. table.concat(sent.schemaList, " | "))
            end
            if sent.sample then
                writer:line("    sample call      : " .. sent.sample)
            end
        end
        local received = spy.counters["S>C"][remote]
        if received and received.n > 0 then
            writer:line(string.format("    received client  : %d times", received.n))
            if received.sample then
                writer:line("    sample payload   : " .. received.sample)
            end
        end
        local ref = findings.remoteRefs[remote.Name]
        if ref then
            for _, site in ipairs(ref.sites) do
                writer:line("    game code        : " .. site)
            end
            if #ref.refs > 0 then
                local names = {}
                for i = 1, math.min(#ref.refs, 3) do
                    names[i] = ref.refs[i]
                end
                writer:line("    used in          : " .. table.concat(names, "; "))
            end
        end
        local info = remoteInfo(remote)
        if info.acScore >= 3 then
            writer:line("    anti-cheat?      : " .. table.concat(info.acReasons, "; "))
        end
        local callerText = callerSummary(sent)
        if callerText then
            writer:line("    called from      : " .. callerText)
        end
        if #info.modules > 0 then
            local moduleNames = {}
            for i = 1, math.min(#info.modules, 3) do
                moduleNames[i] = info.modules[i].path
            end
            writer:line("    related modules  : " .. table.concat(moduleNames, "; "))
        end
    end

    addSection(writer, "WORLD INTERACTIONS")
    local interact = findings.interact
    if interact then
        writer:line(string.format("ProximityPrompt: %d | ClickDetector: %d | TouchTransmitter: %d | NPC Humanoid: %d", interact.prompts, interact.clicks, interact.touches, interact.npcs))
        writer:line("ProximityPrompt:")
        addLimited(writer, interact.promptLines, 30, "  ")
        writer:line("ClickDetector:")
        addLimited(writer, interact.clickLines, 15, "  ")
        writer:line("NPC:")
        addLimited(writer, interact.npcLines, 20, "  ")
    else
        writer:line("(not dumped yet)")
    end

    addSection(writer, "MAP AND LOCATIONS")
    if findings.map then
        writer:line("workspace containers:")
        addLimited(writer, findings.map.containers, 120, "  ")
        writer:line("objects by category:")
        addLimited(writer, findings.map.categories, 120, "  ")
        writer:line("spawn locations:")
        addLimited(writer, findings.map.spawns, 20, "  ")
    else
        writer:line("(not dumped yet)")
    end

    addSection(writer, "ACTIVE GUI")
    local playerGui = LocalPlayer:FindFirstChildOfClass("PlayerGui")
    if playerGui then
        local buttons, texts = {}, {}
        eachDescendant(playerGui, function(inst)
            if inst:IsA("GuiButton") and #buttons < 150 and isShown(inst, playerGui) then
                local content = inst:IsA("TextButton") and ("Text=" .. quote(prop(inst, "Text"), 120)) or ("Image=" .. quote(prop(inst, "Image"), 100))
                local count = connectionCount(inst)
                buttons[#buttons + 1] = string.format("%s  %s  conn=%s", fullName(inst), content, count and tostring(count) or "?")
            elseif (inst:IsA("TextLabel") or inst:IsA("TextBox")) and #texts < 80 and isShown(inst, playerGui) then
                local text = prop(inst, "Text")
                if type(text) == "string" and text ~= "" then
                    texts[#texts + 1] = fullName(inst) .. "  Text=" .. quote(text, 120)
                end
            end
        end)
        writer:line("visible buttons:")
        addLimited(writer, buttons, 150, "  ")
        writer:line("visible texts:")
        addLimited(writer, texts, 80, "  ")
    end

    addSection(writer, "DATA AND CONFIG MODULES")
    if #findings.modules > 0 then
        local modules = {}
        for _, entry in ipairs(findings.modules) do
            modules[#modules + 1] = entry
        end
        table.sort(modules, function(a, b)
            return a.entries > b.entries
        end)
        for index = 1, math.min(#modules, 60) do
            writer:line(string.format("  %-9s %5d entries  %s", modules[index].kind, modules[index].entries, modules[index].path))
        end
    else
        writer:line("(not dumped yet)")
    end

    addSection(writer, "ANTI-CHEAT MARKERS")
    if #findings.flags > 0 then
        addLimited(writer, findings.flags, 40, "  ")
    else
        writer:line("no markers found in successfully decompiled scripts (or decompile hasn't run yet).")
    end
    if findings.acSummary then
        writer:line("deep anti-cheat summary:")
        for _, text in ipairs(findings.acSummary.lines) do
            writer:line("  " .. text)
        end
        writer:line("  full detail: 12_AntiCheat.txt")
    end

    addSection(writer, "KEY SCRIPTS")
    if #findings.scripts > 0 then
        local ranked = {}
        for _, record in ipairs(findings.scripts) do
            ranked[#ranked + 1] = record
        end
        table.sort(ranked, function(a, b)
            local wa, wb = a.sites * 100 + a.refs, b.sites * 100 + b.refs
            if wa ~= wb then
                return wa > wb
            end
            return a.bytes < b.bytes
        end)
        for index = 1, math.min(#ranked, 40) do
            local record = ranked[index]
            writer:line(string.format("  [%s] %s  %d bytes, %d remote refs, %d remote calls, file %s", record.class, record.path, record.bytes, record.refs, record.sites, record.file))
        end
    else
        writer:line("(not decompiled yet)")
    end

    addSection(writer, "OUTPUT FILES")
    writer:line("AI_SUMMARY.txt      all key sections combined")
    writer:line("AI_SOURCE_part*.txt decompiled script source, sorted by relevance")
    addReport("AI_BRIEF.txt", writer)
    writer:close()
end

local CORE_SECTIONS = {
    { "AI_BRIEF.txt", 150000 },
    { "03_Remotes.txt", 60000 },
    { "03b_RemoteMap.txt", 200000 },
    { "RemoteSpy/Summary.txt", 60000 },
    { "RemoteSpy/Log.txt", 120000 },
    { "RemoteSpy/ACReactions.txt", 60000 },
    { "04_PlayerState.txt", 60000 },
    { "05_StateGetters.txt", 80000 },
    { "06_GuiTexts.txt", 60000 },
    { "07_Interactables.txt", 80000 },
    { "11_MapAndLocations.txt", 80000 },
    { "08_Modules.txt", 120000 },
    { "Scripts/_RemoteCallSites.txt", 100000 },
    { "Scripts/_RemoteReferences.txt", 40000 },
    { "12_AntiCheat.txt", 120000 },
    { "Scripts/_AntiCheatFlags.txt", 20000 },
}

local EXTRA_SECTIONS = {
    { "Scripts/_AntiCheatSource.txt", 150000 },
    { "10_ScriptEnvironments.txt", 150000 },
    { "09_MemoryScan.txt", 100000 },
    { "ServiceTrees/ReplicatedStorage.txt", 200000 },
}

local function readSection(relativePath, limit)
    local ok, content = pcall(readfile, ROOT .. "/" .. relativePath)
    if not ok or type(content) ~= "string" then
        return nil
    end
    if #content > limit then
        content = content:sub(1, limit) .. string.format("\n... [cut off, %d of %d bytes]", limit, #content)
    end
    return content
end

local function newPartWriter(prefix, partLimit)
    local parts = { index = 0, bytes = 0, writer = nil, files = {} }

    function parts:add(text)
        local size = #text + 1
        if not self.writer or self.bytes + size > partLimit then
            if self.writer then
                self.writer:close()
            end
            self.index = self.index + 1
            local name = string.format("%s_part%d.txt", prefix, self.index)
            self.writer = newWriter(name)
            self.files[#self.files + 1] = name
            self.bytes = 0
        end
        self.writer:line(text)
        self.bytes = self.bytes + size
    end

    function parts:close()
        if self.writer then
            self.writer:close()
        end
    end

    return parts
end

local function buildBundle()
    if type(readfile) ~= "function" then
        errors[#errors + 1] = "bundle: readfile not available, send the output files one by one"
        return
    end
    spyFlush()
    writeSpySummary()
    local core = newWriter("AI_SUMMARY.txt")
    local coreBytes = 0
    core:line(string.format("DUMP SUMMARY | %s | PlaceId %s | %s", gameName, tostring(game.PlaceId), os.date("%Y-%m-%d %H:%M:%S")))
    core:line("each section starts with a '===== FILE: name =====' line.")
    for _, section in ipairs(CORE_SECTIONS) do
        local content = readSection(section[1], section[2])
        if content and #content > 0 then
            core:line("")
            core:line("===== FILE: " .. section[1] .. " =====")
            core:line(content)
            coreBytes = coreBytes + #content
        end
    end
    core:close()

    local parts = newPartWriter("AI_SOURCE", CONFIG.BundlePartBytes)
    local used, included = 0, 0
    for _, section in ipairs(EXTRA_SECTIONS) do
        local content = readSection(section[1], section[2])
        if content and #content > 0 then
            parts:add("\n===== FILE: " .. section[1] .. " =====\n" .. content)
            used = used + #content
        end
    end
    local ranked = {}
    for _, record in ipairs(findings.scripts) do
        ranked[#ranked + 1] = record
    end
    table.sort(ranked, function(a, b)
        local wa, wb = a.sites * 100 + a.refs, b.sites * 100 + b.refs
        if wa ~= wb then
            return wa > wb
        end
        return a.bytes < b.bytes
    end)
    for _, record in ipairs(ranked) do
        if used >= CONFIG.BundleSourceBudget then
            break
        end
        local content = readSection(record.file, CONFIG.BundleSourceCap)
        if content then
            parts:add(string.format("\n===== SCRIPT: %s [%s, %d bytes, %d remote refs, %d remote calls] =====\n%s", record.path, record.class, record.bytes, record.refs, record.sites, content))
            used = used + #content
            included = included + 1
        end
    end
    parts:close()
    findings.bundle = { core = "AI_SUMMARY.txt", coreBytes = coreBytes, parts = parts.files, sources = included, sourceBytes = used }
    report[#report + 1] = string.format("%-46s %8d bytes", "AI_SUMMARY.txt", coreBytes)
    report[#report + 1] = string.format("%-46s %8d bytes  (%d scripts, %d files)", "AI_SOURCE_part*.txt", used, included, #parts.files)
end

local function handlerLines(remote)
    local lines = {}
    if remote:IsA("RemoteFunction") then
        local callback = spy.invokeOriginal[remote]
        if not callback and type(getcallbackvalue) == "function" then
            local ok, value = pcall(getcallbackvalue, remote, "OnClientInvoke")
            if ok then
                callback = value
            end
        end
        local info = callback and functionOwner(callback)
        if info then
            lines[1] = string.format("%s:%d function<%s>", info.source, info.line, info.name)
        end
        return lines
    end
    local okSignal, signal = pcall(function()
        return remote.OnClientEvent
    end)
    if not okSignal then
        return lines
    end
    local result = connectionOwners(signal, CONFIG.WatcherPerSignal)
    if not result then
        return lines
    end
    for _, info in ipairs(result.owners) do
        lines[#lines + 1] = string.format("%s:%d function<%s>", info.source, info.line, info.name)
    end
    if result.total > #result.owners then
        lines[#lines + 1] = "... +" .. (result.total - #result.owners) .. " more handlers"
    end
    return lines
end

local function dumpRemoteMap()
    local writer = newWriter("03b_RemoteMap.txt")
    local classOf = {}
    for _, scriptRecord in ipairs(findings.scripts) do
        classOf[scriptRecord.path] = scriptRecord.class
    end
    local requiredBy = ensureRequiredBy()
    local rows = {}
    local remotes = collectRemotes(false)
    for index, remote in ipairs(remotes) do
        rows[#rows + 1] = { remote = remote, path = fullName(remote), info = remoteInfo(remote) }
        pace(index, 200)
    end
    local rank = { [AC_CATEGORY] = 0, Other = 100 }
    for index, group in ipairs(REMOTE_CATEGORIES) do
        rank[group[1]] = index
    end
    table.sort(rows, function(a, b)
        local ra, rb = rank[a.info.category] or 99, rank[b.info.category] or 99
        if ra ~= rb then
            return ra < rb
        end
        return a.path < b.path
    end)

    writer:line(string.format("REMOTE MAP | %s | PlaceId %s | %s", gameName, tostring(game.PlaceId), os.date("%Y-%m-%d %H:%M:%S")))
    writer:line("each remote is grouped by category: location, call style, arguments and interval (Remote Spy), runtime caller, S>C handler, scripts/modules using it, and who requires that module.")
    if #findings.scripts == 0 then
        writer:line("[!] scripts not decompiled yet: the script/module section is empty. run a full dump for complete data.")
    end
    if spy.total == 0 then
        writer:line("[!] no calls recorded yet: play the game with Remote Spy active then re-run the dump.")
    end

    local perCategory, order = {}, {}
    local withUse, withoutUse, observed, suspects = 0, 0, 0, 0
    for _, row in ipairs(rows) do
        local category = row.info.category
        if not perCategory[category] then
            perCategory[category] = 0
            order[#order + 1] = category
        end
        perCategory[category] = perCategory[category] + 1
        if #row.info.modules + #row.info.scripts > 0 then
            withUse = withUse + 1
        else
            withoutUse = withoutUse + 1
        end
        if (row.info.sent and row.info.sent.n > 0) or (row.info.received and row.info.received.n > 0) then
            observed = observed + 1
        end
        if row.info.acScore >= 3 then
            suspects = suspects + 1
        end
    end
    writer:line("")
    writer:line("==== summary ====")
    writer:line(string.format("total remotes: %d | with script/module refs: %d | no refs: %d | observed at runtime: %d | anti-cheat candidates: %d", #rows, withUse, withoutUse, observed, suspects))
    for _, category in ipairs(order) do
        writer:line(string.format("  %-40s %d remotes", category, perCategory[category]))
    end

    writer:line("")
    writer:line("==== quick index ====")
    local current
    for _, row in ipairs(rows) do
        local info = row.info
        if info.category ~= current then
            current = info.category
            writer:line("")
            writer:line("[" .. current .. "]")
        end
        local via = callerSummary(info.sent)
        if via then
            via = "runtime: " .. via
        else
            local first = info.modules[1] or info.scripts[1]
            via = first and (first.class .. ": " .. first.path) or "(no references yet)"
        end
        writer:line(string.format("  %-21s %-28s %s", row.remote.ClassName, row.remote.Name, via:sub(1, 180)))
    end

    writer:line("")
    writer:line("==== remote details ====")
    current = nil
    for index, row in ipairs(rows) do
        if state.cancel then
            break
        end
        local remote, info = row.remote, row.info
        if info.category ~= current then
            current = info.category
            writer:line("")
            writer:line(string.format("######## %s (%d remotes) ########", current, perCategory[current]))
        end
        writer:line("")
        writer:line(string.format("-- %s  [%s]", remote.Name, remote.ClassName))
        writer:line("   path       : " .. luaPath(remote))
        writer:line("   folder     : " .. (remote.Parent and fullName(remote.Parent) or "nil"))
        writer:line("   call       : " .. (remote:IsA("RemoteFunction") and ":InvokeServer(...)" or ":FireServer(...)"))
        if info.acScore >= 3 then
            writer:line(string.format("   anti-cheat?: score %d - %s", info.acScore, table.concat(info.acReasons, "; ")))
        end
        local sent, received = info.sent, info.received
        if sent and sent.n > 0 then
            writer:line(string.format("   runtime C>S: %d times, %d logged", sent.n, sent.logged))
            local interval = intervalInfo(sent)
            if interval then
                writer:line("   interval   : " .. formatInterval(interval))
            end
            if #sent.schemaList > 0 then
                writer:line("   args       : " .. table.concat(sent.schemaList, " | "))
            end
            if sent.sample then
                writer:line("   sample     : " .. sent.sample)
            end
            local callers = callerSummary(sent)
            if callers then
                writer:line("   called from: " .. callers)
            end
            for chainIndex, chain in ipairs(sent.chainList) do
                if chainIndex > 2 then
                    break
                end
                writer:line("   chain      : " .. chain)
            end
        end
        if received and received.n > 0 then
            writer:line(string.format("   runtime S>C: %d times", received.n))
            local interval = intervalInfo(received)
            if interval then
                writer:line("   interval   : " .. formatInterval(interval))
            end
            if received.sample then
                writer:line("   payload    : " .. received.sample)
            end
        end
        for _, text in ipairs(handlerLines(remote)) do
            writer:line("   handler S>C: " .. text)
        end
        local function writeUses(label, list)
            for useIndex = 1, math.min(#list, 8) do
                local use = list[useIndex]
                local kinds = {}
                for _, key in ipairs({ "C>S", "S>C", "ref" }) do
                    if use.kinds[key] then
                        kinds[#kinds + 1] = string.format("%s x%d", key, use.kinds[key])
                    end
                end
                writer:line(string.format("   %s [%s] %s  (%s)", label, use.class, use.path, table.concat(kinds, ", ")))
                for _, sample in ipairs(use.samples) do
                    writer:line(string.format("        L%-5d [%s]%s %s", sample.line, sample.kind, sample.fn and (" " .. sample.fn .. ":") or "", sample.text))
                end
                if use.class == "ModuleScript" then
                    local text = requirerText(requiredBy, use.path, classOf, 5)
                    if text then
                        writer:line("        imported by: " .. text)
                    end
                end
            end
            if #list > 8 then
                writer:line("   ... +" .. (#list - 8) .. " " .. label)
            end
        end
        writeUses("module :", info.modules)
        writeUses("script :", info.scripts)
        if #info.modules + #info.scripts == 0 and #findings.scripts > 0 then
            writer:line("   references : not found in successfully decompiled scripts")
        end
        pace(index, 20)
    end

    writer:line("")
    writer:line("==== module map (decompiled scripts, by category) ====")
    local moduleRemotes = {}
    for name, entry in pairs(findings.remoteRefs or {}) do
        for _, use in ipairs(entry.use or {}) do
            if use.class == "ModuleScript" then
                moduleRemotes[use.path] = moduleRemotes[use.path] or {}
                table.insert(moduleRemotes[use.path], name)
            end
        end
    end
    local moduleRows = {}
    for _, scriptRecord in ipairs(findings.scripts) do
        if scriptRecord.class == "ModuleScript" then
            local names = moduleRemotes[scriptRecord.path] or {}
            table.sort(names)
            moduleRows[#moduleRows + 1] = {
                path = scriptRecord.path,
                bytes = scriptRecord.bytes,
                category = categorizeModule(scriptRecord.path),
                remotes = names,
                users = requiredBy[scriptRecord.path] or {},
            }
        end
    end
    local moduleRank = { Other = 100 }
    for index, group in ipairs(MODULE_CATEGORIES) do
        moduleRank[group[1]] = index
    end
    table.sort(moduleRows, function(a, b)
        local ra, rb = moduleRank[a.category] or 99, moduleRank[b.category] or 99
        if ra ~= rb then
            return ra < rb
        end
        if #a.remotes ~= #b.remotes then
            return #a.remotes > #b.remotes
        end
        return a.path < b.path
    end)
    if #moduleRows == 0 then
        writer:line("(no modules decompiled yet)")
    end
    local currentModuleCategory, shown = nil, 0
    for _, row in ipairs(moduleRows) do
        if shown >= 400 then
            writer:line("... cut off at 400 modules")
            break
        end
        shown = shown + 1
        if row.category ~= currentModuleCategory then
            currentModuleCategory = row.category
            writer:line("")
            writer:line("[" .. currentModuleCategory .. "]")
        end
        local line = string.format("  %s  (%d bytes)", row.path, row.bytes)
        if #row.remotes > 0 then
            local names = {}
            for i = 1, math.min(#row.remotes, 6) do
                names[i] = row.remotes[i]
            end
            line = line .. "  remotes: " .. table.concat(names, ", ") .. (#row.remotes > 6 and (" (+" .. (#row.remotes - 6) .. ")") or "")
        end
        if #row.users > 0 then
            line = line .. "  imported by " .. #row.users .. " scripts"
        end
        writer:line(line)
    end

    addReport("03b_RemoteMap.txt", writer, "(" .. #rows .. " remotes, " .. suspects .. " anti-cheat candidates)")
    writer:close()
end

local function watchTargets()
    local targets = {}
    local function add(label, hint, getter)
        targets[#targets + 1] = { label = label, hint = hint, get = getter }
    end
    local function service(name)
        return game:GetService(name)
    end
    local function humanoid()
        return LocalPlayer.Character:FindFirstChildOfClass("Humanoid")
    end
    local function rootPart()
        return LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
    end
    add("ScriptContext.Error", "monitors errors and foreign scripts", function()
        return service("ScriptContext").Error
    end)
    add("LogService.MessageOut", "monitors console output", function()
        return service("LogService").MessageOut
    end)
    add("CoreGui.ChildAdded", "detects executor GUI", function()
        return service("CoreGui").ChildAdded
    end)
    add("CoreGui.DescendantAdded", "detects executor GUI", function()
        return service("CoreGui").DescendantAdded
    end)
    add("PlayerGui.ChildAdded", "detects foreign GUI", function()
        return LocalPlayer:FindFirstChildOfClass("PlayerGui").ChildAdded
    end)
    add("PlayerGui.DescendantAdded", "detects foreign GUI", function()
        return LocalPlayer:FindFirstChildOfClass("PlayerGui").DescendantAdded
    end)
    add("game.DescendantAdded", "monitors new instances", function()
        return game.DescendantAdded
    end)
    add("Workspace.ChildAdded", "monitors new instances", function()
        return workspace.ChildAdded
    end)
    add("Workspace.DescendantAdded", "monitors new instances", function()
        return workspace.DescendantAdded
    end)
    add("ReplicatedStorage.DescendantAdded", "monitors new instances", function()
        return ReplicatedStorage.DescendantAdded
    end)
    add("LocalPlayer.Idled", "anti-AFK", function()
        return LocalPlayer.Idled
    end)
    add("LocalPlayer.CharacterAdded", "character setup", function()
        return LocalPlayer.CharacterAdded
    end)
    add("Players.PlayerRemoving", "player leaving event", function()
        return Players.PlayerRemoving
    end)
    add("UserInputService.InputBegan", "input and macro", function()
        return UserInputService.InputBegan
    end)
    add("RunService.Heartbeat", "per-frame loop", function()
        return service("RunService").Heartbeat
    end)
    add("RunService.Stepped", "per-frame loop", function()
        return service("RunService").Stepped
    end)
    add("RunService.RenderStepped", "per-frame loop", function()
        return service("RunService").RenderStepped
    end)
    add("Humanoid.StateChanged", "character sanity check", function()
        return humanoid().StateChanged
    end)
    for _, property in ipairs({ "WalkSpeed", "JumpPower", "JumpHeight", "HipHeight", "Health" }) do
        add("Humanoid." .. property .. " changed", "character sanity check", function()
            return humanoid():GetPropertyChangedSignal(property)
        end)
    end
    for _, property in ipairs({ "CFrame", "Position", "AssemblyLinearVelocity", "Anchored" }) do
        add("HumanoidRootPart." .. property .. " changed", "detects teleport and speed", function()
            return rootPart():GetPropertyChangedSignal(property)
        end)
    end
    add("ProximityPromptService.PromptTriggered", "validates prompt interaction", function()
        return service("ProximityPromptService").PromptTriggered
    end)
    add("ProximityPromptService.PromptButtonHoldBegan", "validates prompt hold", function()
        return service("ProximityPromptService").PromptButtonHoldBegan
    end)
    add("ProximityPromptService.PromptButtonHoldEnded", "validates prompt hold", function()
        return service("ProximityPromptService").PromptButtonHoldEnded
    end)
    add("ProximityPromptService.PromptShown", "monitors prompts", function()
        return service("ProximityPromptService").PromptShown
    end)
    add("ProximityPrompt.Triggered (first example in Workspace)", "validates prompt interaction", function()
        for _, inst in ipairs(workspace:GetDescendants()) do
            if inst.ClassName == "ProximityPrompt" then
                return inst.Triggered
            end
        end
    end)
    add("ClickDetector.MouseClick (first example in Workspace)", "validates clicks", function()
        for _, inst in ipairs(workspace:GetDescendants()) do
            if inst.ClassName == "ClickDetector" then
                return inst.MouseClick
            end
        end
    end)
    add("Tool.Activated (first tool in Backpack/Character)", "validates tool use", function()
        for _, root in ipairs({ LocalPlayer:FindFirstChildOfClass("Backpack"), LocalPlayer.Character }) do
            if root then
                for _, inst in ipairs(root:GetDescendants()) do
                    if inst.ClassName == "Tool" then
                        return inst.Activated
                    end
                end
            end
        end
    end)
    add("Backpack.ChildAdded", "monitors tools", function()
        return LocalPlayer:FindFirstChildOfClass("Backpack").ChildAdded
    end)
    add("Backpack.ChildRemoved", "monitors tools", function()
        return LocalPlayer:FindFirstChildOfClass("Backpack").ChildRemoved
    end)
    add("Character.ChildAdded", "monitors tools and accessories", function()
        return LocalPlayer.Character.ChildAdded
    end)
    add("Character.DescendantAdded", "detects BodyMover (fly)", function()
        return LocalPlayer.Character.DescendantAdded
    end)
    add("Character.DescendantRemoving", "BodyMover cleanup", function()
        return LocalPlayer.Character.DescendantRemoving
    end)
    add("HumanoidRootPart.ChildAdded", "detects BodyMover (fly)", function()
        return rootPart().ChildAdded
    end)
    add("HumanoidRootPart.Touched", "detects noclip or trigger", function()
        return rootPart().Touched
    end)
    add("HumanoidRootPart.CanCollide changed", "detects noclip", function()
        return rootPart():GetPropertyChangedSignal("CanCollide")
    end)
    add("Humanoid.Jumping", "detects infinite jump", function()
        return humanoid().Jumping
    end)
    add("Humanoid.Running", "speed check", function()
        return humanoid().Running
    end)
    add("Humanoid.FreeFalling", "fly check", function()
        return humanoid().FreeFalling
    end)
    add("Humanoid.Died", "punishment and respawn", function()
        return humanoid().Died
    end)
    add("UserInputService.JumpRequest", "detects infinite jump", function()
        return UserInputService.JumpRequest
    end)
    add("UserInputService.InputEnded", "input and macro", function()
        return UserInputService.InputEnded
    end)
    add("UserInputService.LastInputTypeChanged", "detects automated input", function()
        return UserInputService.LastInputTypeChanged
    end)
    add("UserInputService.WindowFocusReleased", "detects AFK or window focus", function()
        return UserInputService.WindowFocusReleased
    end)
    add("Mouse.Button1Down", "detects auto-click", function()
        return LocalPlayer:GetMouse().Button1Down
    end)
    add("LocalPlayer.CharacterRemoving", "character reset", function()
        return LocalPlayer.CharacterRemoving
    end)
    add("LocalPlayer.AncestryChanged", "detects kick or detach", function()
        return LocalPlayer.AncestryChanged
    end)
    add("GuiService.ErrorMessageChanged", "detects kick message", function()
        return service("GuiService").ErrorMessageChanged
    end)
    add("Camera.FieldOfView changed", "camera monitor", function()
        return workspace.CurrentCamera:GetPropertyChangedSignal("FieldOfView")
    end)
    return targets
end

local function collectWatchers()
    local results = {}
    for index, target in ipairs(watchTargets()) do
        if state.cancel then
            break
        end
        local entry = { label = target.label, hint = target.hint }
        local okSignal, signal = pcall(target.get)
        if not okSignal or signal == nil then
            entry.err = "not available (signal or character missing)"
        else
            local result, err = connectionOwners(signal, CONFIG.WatcherPerSignal)
            if result then
                entry.result = result
            else
                entry.err = err
            end
        end
        results[#results + 1] = entry
        pace(index, 5)
    end
    return results
end

local function scanACNames()
    local found, seen = {}, {}
    local prefilter = {
        "anti", "cheat", "exploit", "secur", "sentinel", "detect", "watchdog", "integrity", "tamper", "honeypot",
        "adonis", "hdadmin", "ban", "kick", "flag", "guard", "verif", "valid", "protect", "shield", "sanity",
        "violat", "hack", "report",
    }
    local function check(inst, tag)
        if typeof(inst) ~= "Instance" or seen[inst] or #found >= CONFIG.ACNameLimit then
            return
        end
        seen[inst] = true
        local okName, name = pcall(function()
            return inst.Name
        end)
        if not okName or type(name) ~= "string" then
            return
        end
        local lowered = name:lower()
        local hit = false
        for _, part in ipairs(prefilter) do
            if lowered:find(part, 1, true) then
                hit = true
                break
            end
        end
        if not hit then
            return
        end
        local strength = "strong"
        local word = firstWordIn(name, AC_NAME_STRONG)
        if not word then
            word = firstWordIn(name, AC_NAME_WEAK)
            strength = "weak"
        end
        if word then
            found[#found + 1] = { strength = strength, word = word, class = inst.ClassName, path = (tag or "") .. fullName(inst) }
        end
    end
    local roots = { ReplicatedStorage, ReplicatedFirst, LocalPlayer }
    for _, name in ipairs({ "StarterPlayer", "StarterGui", "StarterPack", "Lighting", "Teams", "SoundService" }) do
        local ok, service = pcall(game.GetService, game, name)
        if ok and service then
            roots[#roots + 1] = service
        end
    end
    for _, root in ipairs(roots) do
        eachDescendant(root, function(inst)
            check(inst)
        end)
    end
    for _, child in ipairs(workspace:GetChildren()) do
        check(child)
    end
    local nilList = globalFn("getnilinstances")
    if type(nilList) == "function" then
        local ok, list = pcall(nilList)
        if ok and type(list) == "table" then
            for _, inst in ipairs(list) do
                check(inst, "(parent nil) ")
            end
        end
    end
    table.sort(found, function(a, b)
        if a.strength ~= b.strength then
            return a.strength == "strong"
        end
        return a.path < b.path
    end)
    return found
end

local AC_CONSTANTS = wordSet({
    "Kick", "kick", "BanAsync", "UnbanAsync", "identifyexecutor", "checkcaller", "getgenv", "hookfunction",
    "hookmetamethod", "getrawmetatable", "getconnections", "getgc", "gethui", "CoreGui", "LogService",
    "MessageOut", "ScriptContext", "Shutdown", "isexecutorclosure", "newcclosure",
})

local function scanGcConstants()
    local getGc, getConst = globalFn("getgc"), globalFn("getconstants")
    if type(getGc) ~= "function" or type(getConst) ~= "function" then
        return nil, "getgc or getconstants not available in this executor"
    end
    local okGc, objects = pcall(getGc)
    if not okGc or type(objects) ~= "table" then
        return nil, "getgc failed: " .. tostring(objects)
    end
    local okOwn, ownSource = pcall(debug.info, 1, "s")
    if not okOwn then
        ownSource = nil
    end
    local startedAt = os.clock()
    local bySource, scanned, truncated = {}, 0, false
    for index, object in ipairs(objects) do
        if state.cancel then
            break
        end
        if type(object) == "function" then
            scanned = scanned + 1
            local okConst, constants = pcall(getConst, object)
            if okConst and type(constants) == "table" then
                local matched
                for _, constant in pairs(constants) do
                    if type(constant) == "string" and AC_CONSTANTS[constant] then
                        matched = matched or {}
                        matched[constant] = true
                    end
                end
                if matched then
                    local info = functionOwner(object)
                    if info and info.source ~= ownSource then
                        local bucket = bySource[info.source]
                        if not bucket then
                            bucket = { source = info.source, count = 0, constants = {}, samples = {} }
                            bySource[info.source] = bucket
                        end
                        bucket.count = bucket.count + 1
                        for constant in pairs(matched) do
                            bucket.constants[constant] = true
                        end
                        if #bucket.samples < 3 then
                            bucket.samples[#bucket.samples + 1] = string.format("L%d function<%s>", info.line, info.name)
                        end
                    end
                end
            end
        end
        pace(index, 400)
        if os.clock() - startedAt > CONFIG.ACGcSeconds then
            truncated = true
            break
        end
    end
    local list = {}
    for _, bucket in pairs(bySource) do
        list[#list + 1] = bucket
    end
    table.sort(list, function(a, b)
        if a.count ~= b.count then
            return a.count > b.count
        end
        return a.source < b.source
    end)
    return list, nil, scanned, truncated
end

local function dumpAntiCheat()
    local writer = newWriter("12_AntiCheat.txt")
    local acHits = findings.acHits or {}
    local acScripts = findings.acScripts or {}
    local hasScripts = #findings.scripts > 0
    local fileOf, classOf = {}, {}
    for _, scriptRecord in ipairs(findings.scripts) do
        fileOf[scriptRecord.path] = scriptRecord.file
        classOf[scriptRecord.path] = scriptRecord.class
    end

    local function total(category)
        local bucket = acHits[category]
        return bucket and bucket.total or 0
    end

    local risk, reason
    if not hasScripts then
        risk, reason = "UNKNOWN", "decompile hasn't run yet; only name, watcher, and memory data is available"
    elseif total("Kick and Ban") > 0 and (total("Executor and Tool Detection") > 0 or total("Function Hook and Tamper Detection") > 0 or total("Remote Integrity and Handshake") > 0) then
        risk, reason = "HIGH", "kick/ban found alongside executor detection, hooking, or handshake"
    elseif total("Kick and Ban") > 0 or total("Executor and Tool Detection") > 0 then
        risk, reason = "MEDIUM", "kick/ban or client-side executor detection found"
    elseif next(acHits) then
        risk, reason = "LOW", "only generic markers like sanity checks, cooldowns, or keywords"
    else
        risk, reason = "NONE DETECTED", "no markers found in successfully decompiled scripts"
    end

    local scriptsPerCategory, suspects = {}, {}
    for _, scriptRecord in pairs(acScripts) do
        suspects[#suspects + 1] = scriptRecord
        for category in pairs(scriptRecord.cats) do
            scriptsPerCategory[category] = (scriptsPerCategory[category] or 0) + 1
        end
    end
    local CONFIDENCE_RANK = { ["HIGH"] = 3, ["MEDIUM"] = 2, ["LOW"] = 1 }
    table.sort(suspects, function(a, b)
        local rankA, rankB = CONFIDENCE_RANK[a.confidence] or 0, CONFIDENCE_RANK[b.confidence] or 0
        if rankA ~= rankB then
            return rankA > rankB
        end
        if a.score ~= b.score then
            return a.score > b.score
        end
        return a.path < b.path
    end)
    local categories = {}
    for name, bucket in pairs(acHits) do
        categories[#categories + 1] = { name = name, bucket = bucket }
    end
    table.sort(categories, function(a, b)
        if a.bucket.severity ~= b.bucket.severity then
            return a.bucket.severity > b.bucket.severity
        end
        if a.bucket.total ~= b.bucket.total then
            return a.bucket.total > b.bucket.total
        end
        return a.name < b.name
    end)

    writer:line(string.format("DEEP ANTI-CHEAT SCAN | %s | PlaceId %s | %s", gameName, tostring(game.PlaceId), os.date("%Y-%m-%d %H:%M:%S")))
    writer:line("all findings are heuristics from decompiled script text, instance names, client signal connections, and memory contents. these are candidates, not certainties.")
    writer:line("real kicks and bans almost always run on the server; client-side markers only show a check or a report.")
    writer:line("")
    writer:line("==== summary ====")
    writer:line(string.format("risk level (heuristic): %s - %s", risk, reason))
    writer:line(string.format("scripts analyzed: %d | scripts with markers: %d | categories detected: %d", #findings.scripts, #suspects, #categories))
    local summaryLines = { string.format("risk level (heuristic): %s - %s", risk, reason) }
    for index, item in ipairs(categories) do
        local text = string.format("%-42s sev %d | %d hits in %d scripts", item.name, item.bucket.severity, item.bucket.total, scriptsPerCategory[item.name] or 0)
        writer:line("  " .. text)
        if index <= 6 then
            summaryLines[#summaryLines + 1] = text
        end
    end
    for index = 1, math.min(#suspects, 5) do
        local item = suspects[index]
        summaryLines[#summaryLines + 1] = string.format("candidate script: [%s] %s score %d%s", item.class, item.path, item.score, fileOf[item.path] and (" file " .. fileOf[item.path]) or "")
    end

    writer:line("")
    writer:line("==== a. mechanisms by category (highest severity first) ====")
    if #categories == 0 then
        writer:line("(none)")
    end
    for _, item in ipairs(categories) do
        local bucket = item.bucket
        writer:line("")
        writer:line(string.format("[%s] severity %d, %d hits in %d scripts", item.name, bucket.severity, bucket.total, scriptsPerCategory[item.name] or 0))
        local patterns = {}
        for pattern, count in pairs(bucket.patterns) do
            patterns[#patterns + 1] = { pattern = pattern, count = count }
        end
        table.sort(patterns, function(a, b)
            if a.count ~= b.count then
                return a.count > b.count
            end
            return a.pattern < b.pattern
        end)
        local parts = {}
        for index = 1, math.min(#patterns, 8) do
            parts[index] = string.format("%s x%d", patterns[index].pattern, patterns[index].count)
        end
        writer:line("  pattern: " .. table.concat(parts, ", "))
        for index = 1, math.min(#bucket.list, 25) do
            writer:line("  " .. bucket.list[index])
        end
        if #bucket.list > 25 then
            writer:line("  ... +" .. (#bucket.list - 25) .. " more hits (see Scripts/_AntiCheatFlags.txt and the script file)")
        end
    end

    writer:line("")
    writer:line("==== b. anti-cheat candidate scripts (sorted by confidence, then score) ====")
    writer:line("confidence labels: HIGH = likely anti-cheat (a high-severity category or tamper combo). MEDIUM = fairly strong indication, worth a manual check. LOW = only generic words/cooldowns/character property names on their own, likely NOT anti-cheat.")
    if #suspects == 0 then
        writer:line("(none)")
    end
    local high, medium, low = 0, 0, 0
    for _, item in ipairs(suspects) do
        if item.confidence == "HIGH" then
            high = high + 1
        elseif item.confidence == "MEDIUM" then
            medium = medium + 1
        else
            low = low + 1
        end
    end
    writer:line(string.format("confidence summary: %d HIGH, %d MEDIUM, %d LOW out of %d flagged scripts.", high, medium, low, #suspects))
    local shown, shownLow, hiddenLow = 0, 0, 0
    for index = 1, #suspects do
        local item = suspects[index]
        local skip = false
        if item.confidence == "LOW" then
            if shownLow >= 5 or shown >= 30 then
                hiddenLow = hiddenLow + 1
                skip = true
            else
                shownLow = shownLow + 1
            end
        elseif shown >= 30 then
            skip = true
        end
        if not skip then
            shown = shown + 1
            local cats = {}
            for name, count in pairs(item.cats) do
                cats[#cats + 1] = { name = name, count = count }
            end
            table.sort(cats, function(a, b)
                return a.name < b.name
            end)
            local catText = {}
            for catIndex, cat in ipairs(cats) do
                catText[catIndex] = string.format("%s x%d", cat.name, cat.count)
            end
            writer:line("")
            local tamperTag = item.tamperCombo and string.format("  [TAMPER DETECTED: %d/3 GC+rawset patterns, bonus +%d]", item.tamperCombo.hits, item.tamperCombo.bonus) or ""
            writer:line(string.format("%02d. [%s] %s  score %d  confidence %s%s", index, item.class, item.path, item.score, item.confidence or "?", tamperTag))
            if item.confidenceNote then
                writer:line("    note     : " .. item.confidenceNote)
            end
            if fileOf[item.path] then
                writer:line("    file     : Scripts/" .. fileOf[item.path]:gsub("^Scripts/", ""))
            end
            writer:line("    category : " .. table.concat(catText, "; "))
            local ordered = {}
            for _, lineItem in ipairs(item.lines) do
                ordered[#ordered + 1] = lineItem
            end
            table.sort(ordered, function(a, b)
                if a.severity ~= b.severity then
                    return a.severity > b.severity
                end
                return a.line < b.line
            end)
            for lineIndex = 1, math.min(#ordered, 6) do
                writer:line(string.format("    L%-5d [%s] %s", ordered[lineIndex].line, ordered[lineIndex].category, ordered[lineIndex].text))
            end
        end
    end
    if hiddenLow > 0 then
        writer:line("")
        writer:line(string.format("... +%d more LOW-confidence scripts hidden from this list (likely not anti-cheat, see Scripts/_AntiCheatFlags.txt for the raw keyword list if needed).", hiddenLow))
    end

    setStatus("anti-cheat: scanning instance names")
    writer:line("")
    writer:line("==== c. suspiciously named instances ====")
    local okNames, names = pcall(scanACNames)
    if okNames then
        if #names == 0 then
            writer:line("(none)")
        end
        for _, item in ipairs(names) do
            writer:line(string.format("  [%s:%s] %-14s %s", item.strength, item.word, item.class, item.path))
        end
    else
        writer:line("failed: " .. tostring(names))
    end

    writer:line("")
    writer:line("==== d. anti-cheat candidate remotes ====")
    local remoteRows = {}
    for _, remote in ipairs(collectRemotes(false)) do
        local info = remoteInfo(remote)
        if info.acScore >= 3 then
            remoteRows[#remoteRows + 1] = { remote = remote, info = info, path = fullName(remote) }
        end
    end
    table.sort(remoteRows, function(a, b)
        if a.info.acScore ~= b.info.acScore then
            return a.info.acScore > b.info.acScore
        end
        return a.path < b.path
    end)
    summaryLines[#summaryLines + 1] = "anti-cheat candidate remotes: " .. #remoteRows
    if #remoteRows == 0 then
        writer:line("(none)")
    end
    for _, row in ipairs(remoteRows) do
        writer:line("")
        writer:line(string.format("[%s] %s  score %d", row.remote.ClassName, luaPath(row.remote), row.info.acScore))
        writer:line("    reason : " .. table.concat(row.info.acReasons, "; "))
        if row.info.sent and row.info.sent.n > 0 then
            writer:line(string.format("    C>S    : %d times", row.info.sent.n))
            local interval = intervalInfo(row.info.sent)
            if interval then
                writer:line("    interval: " .. formatInterval(interval))
            end
            local callers = callerSummary(row.info.sent)
            if callers then
                writer:line("    from   : " .. callers)
            end
            if row.info.sent.sample then
                writer:line("    sample : " .. row.info.sent.sample)
            end
        end
        if row.info.received and row.info.received.n > 0 then
            writer:line(string.format("    S>C    : %d times", row.info.received.n))
        end
        for _, use in ipairs(row.info.modules) do
            writer:line("    module : " .. use.path)
        end
        for useIndex, use in ipairs(row.info.scripts) do
            if useIndex > 5 then
                break
            end
            writer:line("    script : [" .. use.class .. "] " .. use.path)
        end
    end

    writer:line("")
    writer:line("==== e. periodic remotes (heartbeat/ping candidates) ====")
    local periodic = {}
    for _, counter in ipairs(spy.order) do
        local info = intervalInfo(counter)
        if info and info.periodic then
            periodic[#periodic + 1] = { counter = counter, info = info }
        end
    end
    table.sort(periodic, function(a, b)
        return a.info.mean < b.info.mean
    end)
    if #periodic == 0 then
        writer:line(spy.total == 0 and "(no calls recorded yet, enable Remote Spy then play the game)" or "(none)")
    end
    for _, item in ipairs(periodic) do
        writer:line(string.format("  %-4s %-22s %s  %s", item.counter.direction, item.counter.class, item.counter.name, formatInterval(item.info)))
    end

    setStatus("anti-cheat: reading client signal connections")
    writer:line("")
    writer:line("==== f. watchers (game-owned client signal connections) ====")
    writer:line("closures owned by the executor are ignored when the executor provides isexecutorclosure or checkclosure.")
    local okWatch, watchers = pcall(collectWatchers)
    if okWatch then
        local idle = {}
        for _, entry in ipairs(watchers) do
            if entry.result and entry.result.total > 0 then
                writer:line("")
                writer:line(string.format("[%s] %d game connections (%s)", entry.label, entry.result.total, entry.hint))
                for _, info in ipairs(entry.result.owners) do
                    local tag = ""
                    local record = acScripts[info.source]
                    if (record and record.score >= 8 and record.confidence ~= "LOW") or firstWordIn(info.source, AC_NAME_STRONG) then
                        tag = "  [ANTI-CHEAT CANDIDATE]"
                    end
                    writer:line(string.format("    - %s:%d function<%s>%s", info.source, info.line, info.name, tag))
                end
                if entry.result.total > #entry.result.owners then
                    writer:line("    ... +" .. (entry.result.total - #entry.result.owners) .. " more connections")
                end
                if entry.result.unreadable > 0 then
                    writer:line("    (" .. entry.result.unreadable .. " connections with no readable Function)")
                end
            elseif entry.err then
                idle[#idle + 1] = entry.label .. " [" .. entry.err .. "]"
            else
                idle[#idle + 1] = entry.label
            end
        end
        if #idle > 0 then
            writer:line("")
            writer:line("no game connections, or unreadable:")
            for _, text in ipairs(idle) do
                writer:line("    " .. text)
            end
        end
    else
        writer:line("failed: " .. tostring(watchers))
    end

    setStatus("anti-cheat: scanning function constants (getgc)")
    writer:line("")
    writer:line("==== g. memory functions with suspicious constants (getgc + getconstants) ====")
    writer:line("useful when scripts can't be decompiled or are obfuscated. constants searched for: Kick, BanAsync, identifyexecutor, checkcaller, getgenv, hookfunction, CoreGui, LogService, and similar.")
    local okGc, gcList, gcErr, gcScanned, gcTruncated = pcall(scanGcConstants)
    if not okGc then
        writer:line("failed: " .. tostring(gcList))
    elseif not gcList then
        writer:line(gcErr or "not available")
    else
        writer:line(string.format("functions scanned: %d%s", gcScanned or 0, gcTruncated and (" (stopped after " .. CONFIG.ACGcSeconds .. " sec)") or ""))
        if #gcList == 0 then
            writer:line("(none)")
        end
        for index = 1, math.min(#gcList, 40) do
            local item = gcList[index]
            local constants = {}
            for constant in pairs(item.constants) do
                constants[#constants + 1] = constant
            end
            table.sort(constants)
            writer:line(string.format("  %-60s %d functions  constants: %s", item.source, item.count, table.concat(constants, ", ")))
            writer:line("      sample: " .. table.concat(item.samples, "; "))
        end
    end

    writer:line("")
    writer:line("==== h. startup scripts (auto-run on client, by location) ====")
    local startupGroups = {
        { "PlayerScripts", "PlayerScripts" },
        { "ReplicatedFirst", "ReplicatedFirst" },
        { "PlayerGui", "PlayerGui" },
        { "Character / Backpack", "Backpack" },
    }
    if not hasScripts then
        writer:line("(not decompiled yet)")
    end
    for _, group in ipairs(startupGroups) do
        local listed = {}
        for _, scriptRecord in ipairs(findings.scripts) do
            if scriptRecord.class ~= "ModuleScript" and scriptRecord.path:find(group[2], 1, true) then
                listed[#listed + 1] = scriptRecord
            end
        end
        table.sort(listed, function(a, b)
            return a.path < b.path
        end)
        if #listed > 0 then
            writer:line("")
            writer:line(string.format("[%s] %d scripts", group[1], #listed))
            for index = 1, math.min(#listed, 60) do
                local item = listed[index]
                local ac = acScripts[item.path]
                writer:line(string.format("  [%s] %s  %d bytes  AC score %s", item.class, item.path, item.bytes, ac and tostring(ac.score) or "-"))
            end
        end
    end

    writer:line("")
    writer:line("==== i. anti-cheat reactions visible on the client (teleport back, speed, fly, reset, kick) ====")
    acm.summary(writer)

    writer:line("")
    writer:line("==== j. runtime probes (game scripts checking physics, input, and time) ====")
    acm.probeSummary(writer)

    findings.acSummary = { risk = risk, lines = summaryLines }
    addReport("12_AntiCheat.txt", writer, "(risk " .. risk .. ", " .. #suspects .. " candidate scripts, " .. #remoteRows .. " candidate remotes)")
    writer:close()

    local sourceWriter = newWriter("Scripts/_AntiCheatSource.txt")
    sourceWriter:line("full source of the top anti-cheat candidate scripts (decompiled).")
    local included = 0
    for index = 1, math.min(#suspects, 6) do
        local item = suspects[index]
        if fileOf[item.path] then
            local content = readSection(fileOf[item.path], 60000)
            if content then
                included = included + 1
                sourceWriter:line("")
                sourceWriter:line(string.format("===== SCRIPT: %s [%s] score %d =====", item.path, item.class, item.score))
                sourceWriter:line(content)
            end
        end
    end
    addReport("Scripts/_AntiCheatSource.txt", sourceWriter, "(" .. included .. " scripts)")
    sourceWriter:close()
end

local TASKS = {
    { id = "info", label = "Game Info", run = dumpGameInfo },
    { id = "capabilities", label = "Executor Capabilities", run = dumpCapabilities },
    { id = "remotes", label = "Remote List", run = dumpRemotes },
    { id = "state", label = "Player State", run = dumpPlayerState },
    { id = "gui", label = "GUI Text and Buttons", run = dumpGui },
    { id = "interactables", label = "Interactables", run = dumpInteractables },
    { id = "map", label = "Map and Locations", run = dumpMap },
    { id = "getters", label = "State Getters (InvokeServer)", run = dumpStateGetters, option = "Getters" },
    { id = "modules", label = "ModuleScripts (require)", run = dumpModules, option = "Modules" },
    { id = "scripts", label = "Decompile Scripts", run = dumpScripts, option = "Decompile" },
    { id = "environments", label = "Script Environments (getsenv)", run = dumpScriptEnvironments, option = "Environments" },
    { id = "remotemap", label = "Remote Map (category, scripts, modules)", run = dumpRemoteMap, option = "RemoteMap" },
    { id = "anticheat", label = "Deep Anti-Cheat Scan", run = dumpAntiCheat, option = "AntiCheat" },
    { id = "memory", label = "Memory Scan (getgc)", run = dumpMemoryScan, option = "Memory" },
    { id = "trees", label = "Service Trees", run = dumpServiceTrees },
}

local function writeIndex(startedAt)
    local writer = newWriter("00_READ_FIRST.txt")
    writer:line(string.format("MeowX Dump | %s | PlaceId %s | %.1f sec | %s", gameName, tostring(game.PlaceId), os.clock() - startedAt, os.date("%Y-%m-%d %H:%M:%S")))
    writer:line("folder: " .. ROOT)
    writer:line("failed writes: " .. state.writeFailures)
    writer:line("")
    writer:line("HOW TO USE")
    writer:line("1. send AI_SUMMARY.txt to the AI. it already has every key section needed to write a script.")
    writer:line("2. if it asks for game code detail, also send AI_SOURCE_part*.txt.")
    writer:line("3. the other files in this folder are the raw per-section data.")
    writer:line("4. for full remote samples, play the game for 1-2 minutes with Remote Spy active before dumping.")
    writer:line("5. 03b_RemoteMap.txt = remote map by category (scripts, modules, runtime caller, handler). 12_AntiCheat.txt = deep anti-cheat analysis.")
    if findings.bundle then
        writer:line("")
        writer:line("BUNDLE")
        writer:line(string.format("  %s (%d bytes)", findings.bundle.core, findings.bundle.coreBytes))
        for _, name in ipairs(findings.bundle.parts) do
            writer:line("  " .. name)
        end
    end
    writer:line("")
    writer:line("OUTPUT LIST")
    for _, line in ipairs(report) do
        writer:line(line)
    end
    if #errors > 0 then
        writer:line("")
        writer:line("[ERROR]")
        for _, message in ipairs(errors) do
            writer:line("  " .. message)
        end
    end
    writer:close()
end

local function withOptions(overrides, fn, ...)
    local saved = {}
    for key, value in pairs(CONFIG.Options) do
        saved[key] = value
    end
    for key, value in pairs(overrides) do
        CONFIG.Options[key] = value
    end
    local ok, err = pcall(fn, ...)
    CONFIG.Options = saved
    if not ok then
        error(err, 0)
    end
end

local function runExclusive(label, fn)
    if state.busy then
        setStatus("already running: " .. tostring(state.current))
        return
    end
    if not HAS_WRITE then
        setStatus("writefile not available in this executor")
        return
    end
    state.busy, state.cancel, state.current = true, false, label
    report, errors = {}, {}
    local startedAt = os.clock()
    local ok, err = pcall(fn, startedAt)
    if not ok then
        errors[#errors + 1] = label .. ": " .. tostring(err)
    end
    local cancelled = state.cancel
    state.busy, state.cancel, state.current = false, false, nil
    local suffix = findings.bundle and ("\nsend " .. findings.bundle.core .. " from folder " .. ROOT) or ""
    setStatus(string.format("%s: %s (%.1f sec)%s", cancelled and "cancelled" or "done", label, os.clock() - startedAt, suffix), 1)
end

local function dumpAll(startedAt)
    local steps = {}
    for _, item in ipairs(TASKS) do
        if not item.option or CONFIG.Options[item.option] then
            steps[#steps + 1] = item
        end
    end
    local total = #steps + 2
    for index, item in ipairs(steps) do
        if state.cancel then
            break
        end
        setStatus(string.format("[%d/%d] %s", index, total, item.label), (index - 1) / total)
        runTask(item)
    end
    if not state.cancel then
        setStatus(string.format("[%d/%d] building AI summary", #steps + 1, total), #steps / total)
        runTask({ label = "AI summary", run = buildBrief })
        setStatus(string.format("[%d/%d] building output bundle", total, total), (total - 1) / total)
        runTask({ label = "output bundle", run = buildBundle })
    end
    writeIndex(startedAt)
    if type(setclipboard) == "function" then
        pcall(setclipboard, ROOT)
    end
end

local function buildGui()
    local parent = (type(gethui) == "function" and gethui()) or CoreGui
    local camera = workspace.CurrentCamera
    local viewport = camera and camera.ViewportSize or Vector2.new(800, 600)
    local width = math.clamp(viewport.X - 24, 250, 330)
    local height = math.clamp(viewport.Y - 70, 300, 560)

    local gui = Instance.new("ScreenGui")
    gui.Name = "MeowXDumpUI"
    gui.ResetOnSpawn = false
    gui.DisplayOrder = 999
    gui.Parent = parent
    ui.gui = gui

    local frame = Instance.new("Frame")
    frame.Size = UDim2.fromOffset(width, height)
    frame.Position = UDim2.fromOffset(12, 54)
    frame.BackgroundColor3 = Color3.fromRGB(18, 18, 24)
    frame.BorderSizePixel = 0
    frame.Parent = gui
    Instance.new("UICorner", frame).CornerRadius = UDim.new(0, 10)
    local stroke = Instance.new("UIStroke", frame)
    stroke.Color = Color3.fromRGB(70, 60, 110)
    stroke.Thickness = 1

    local header = Instance.new("Frame")
    header.Size = UDim2.new(1, 0, 0, 40)
    header.BackgroundTransparency = 1
    header.Parent = frame

    local title = Instance.new("TextLabel")
    title.Size = UDim2.new(1, -84, 1, 0)
    title.Position = UDim2.fromOffset(12, 0)
    title.BackgroundTransparency = 1
    title.Text = "MeowX Dump & Debug v3"
    title.TextColor3 = Color3.fromRGB(240, 240, 246)
    title.Font = Enum.Font.GothamBold
    title.TextSize = 15
    title.TextXAlignment = Enum.TextXAlignment.Left
    title.Parent = header

    local function headerButton(text, offset)
        local b = Instance.new("TextButton")
        b.Size = UDim2.fromOffset(30, 28)
        b.Position = UDim2.new(1, offset, 0, 6)
        b.BackgroundColor3 = Color3.fromRGB(38, 38, 52)
        b.BorderSizePixel = 0
        b.Text = text
        b.TextColor3 = Color3.fromRGB(240, 240, 246)
        b.Font = Enum.Font.GothamBold
        b.TextSize = 16
        b.Parent = header
        Instance.new("UICorner", b).CornerRadius = UDim.new(0, 6)
        return b
    end

    local minimize = headerButton("-", -74)
    local close = headerButton("X", -40)

    local status = Instance.new("TextLabel")
    status.Size = UDim2.new(1, -24, 0, 48)
    status.Position = UDim2.fromOffset(12, 42)
    status.BackgroundTransparency = 1
    status.Text = "ready. Remote Spy starts automatically, dump starts from the buttons below."
    status.TextColor3 = Color3.fromRGB(190, 150, 255)
    status.Font = Enum.Font.Gotham
    status.TextSize = 12
    status.TextWrapped = true
    status.TextXAlignment = Enum.TextXAlignment.Left
    status.TextYAlignment = Enum.TextYAlignment.Top
    status.Parent = frame
    ui.status = status

    local barBack = Instance.new("Frame")
    barBack.Size = UDim2.new(1, -24, 0, 5)
    barBack.Position = UDim2.fromOffset(12, 94)
    barBack.BackgroundColor3 = Color3.fromRGB(38, 38, 52)
    barBack.BorderSizePixel = 0
    barBack.Parent = frame
    Instance.new("UICorner", barBack).CornerRadius = UDim.new(1, 0)

    local bar = Instance.new("Frame")
    bar.Size = UDim2.new(0, 0, 1, 0)
    bar.BackgroundColor3 = Color3.fromRGB(150, 100, 255)
    bar.BorderSizePixel = 0
    bar.Parent = barBack
    Instance.new("UICorner", bar).CornerRadius = UDim.new(1, 0)
    ui.bar = bar

    local list = Instance.new("ScrollingFrame")
    list.Size = UDim2.new(1, -16, 1, -108)
    list.Position = UDim2.fromOffset(8, 106)
    list.BackgroundTransparency = 1
    list.BorderSizePixel = 0
    list.ScrollBarThickness = 4
    list.AutomaticCanvasSize = Enum.AutomaticSize.Y
    list.CanvasSize = UDim2.new()
    list.Parent = frame
    local layout = Instance.new("UIListLayout", list)
    layout.Padding = UDim.new(0, 6)
    layout.SortOrder = Enum.SortOrder.LayoutOrder
    local nextOrder = 0
    list.ChildAdded:Connect(function(child)
        if child:IsA("GuiObject") then
            nextOrder = nextOrder + 1
            child.LayoutOrder = nextOrder
        end
    end)

    local function section(text)
        local label = Instance.new("TextLabel")
        label.Size = UDim2.new(1, -6, 0, 20)
        label.BackgroundTransparency = 1
        label.Text = text
        label.TextColor3 = Color3.fromRGB(130, 130, 150)
        label.Font = Enum.Font.GothamBold
        label.TextSize = 11
        label.TextXAlignment = Enum.TextXAlignment.Left
        label.Parent = list
    end

    local function hint(text)
        local label = Instance.new("TextLabel")
        label.Size = UDim2.new(1, -6, 0, 0)
        label.AutomaticSize = Enum.AutomaticSize.Y
        label.BackgroundTransparency = 1
        label.Text = text
        label.TextColor3 = Color3.fromRGB(200, 200, 214)
        label.Font = Enum.Font.Gotham
        label.TextSize = 12
        label.TextWrapped = true
        label.TextXAlignment = Enum.TextXAlignment.Left
        label.Parent = list
    end

    local function button(text, callback, accent)
        local b = Instance.new("TextButton")
        b.Size = UDim2.new(1, -6, 0, 38)
        b.BackgroundColor3 = accent and Color3.fromRGB(110, 70, 220) or Color3.fromRGB(34, 34, 46)
        b.BorderSizePixel = 0
        b.Text = text
        b.TextColor3 = Color3.fromRGB(240, 240, 246)
        b.Font = Enum.Font.Gotham
        b.TextSize = 13
        b.Parent = list
        Instance.new("UICorner", b).CornerRadius = UDim.new(0, 8)
        b.Activated:Connect(function()
            task.spawn(callback, b)
        end)
        return b
    end

    section("QUICK START")
    hint("1. Remote Spy is already active automatically. Play the game for 1-2 min: collect, buy, hatch, teleport.")
    hint("2. Press FULL DUMP and wait for the status to finish.")
    hint("3. Send the AI_SUMMARY.txt file from the DUMP MX folder.")
    button("FULL DUMP", function()
        runExclusive("Full Dump", function(startedAt)
            withOptions({ Decompile = true, Modules = true, Getters = true, Environments = true, Memory = true }, dumpAll, startedAt)
        end)
    end, true)
    button("Quick Dump (no decompile)", function()
        runExclusive("Quick Dump", function(startedAt)
            withOptions({ Decompile = false, Modules = false, Getters = false, Environments = false, Memory = false }, dumpAll, startedAt)
        end)
    end)
    button("Build Summary and Bundle Only", function()
        runExclusive("Summary and Bundle", function(startedAt)
            runTask({ label = "AI summary", run = buildBrief })
            runTask({ label = "output bundle", run = buildBundle })
            writeIndex(startedAt)
        end)
    end)
    button("Cancel Process", function()
        if state.busy then
            state.cancel = true
            setStatus("cancelling...")
        end
    end)

    section("REMOTE SPY")
    ui.spyButton = button("Remote Spy: OFF", function()
        if state.spyOn then
            spyStop()
        else
            spyStart()
        end
    end)
    button("Save Spy Log", spySave)
    button("Reset Spy", spyReset)

    section("INDIVIDUAL DUMPS")
    for _, item in ipairs(TASKS) do
        button(item.label, function()
            runExclusive(item.label, function(startedAt)
                runTask(item)
                writeIndex(startedAt)
            end)
        end)
    end

    section("OTHER")
    button("Copy Folder Path", function()
        if type(setclipboard) == "function" then
            pcall(setclipboard, ROOT)
            setStatus("path copied: " .. ROOT)
        else
            setStatus("folder path: " .. ROOT)
        end
    end)
    button("Close", function()
        if env.MeowXDump then
            env.MeowXDump.Destroy()
        end
    end)

    local minimized = false
    minimize.Activated:Connect(function()
        minimized = not minimized
        list.Visible = not minimized
        status.Visible = not minimized
        barBack.Visible = not minimized
        frame.Size = minimized and UDim2.fromOffset(width, 40) or UDim2.fromOffset(width, height)
        minimize.Text = minimized and "+" or "-"
    end)
    close.Activated:Connect(function()
        if env.MeowXDump then
            env.MeowXDump.Destroy()
        end
    end)

    local dragging, dragStart, startPosition
    connections[#connections + 1] = header.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
            dragging = true
            dragStart = input.Position
            startPosition = frame.Position
            input.Changed:Connect(function()
                if input.UserInputState == Enum.UserInputState.End then
                    dragging = false
                end
            end)
        end
    end)
    connections[#connections + 1] = UserInputService.InputChanged:Connect(function(input)
        if dragging and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
            local delta = input.Position - dragStart
            frame.Position = UDim2.new(startPosition.X.Scale, startPosition.X.Offset + delta.X, startPosition.Y.Scale, startPosition.Y.Offset + delta.Y)
        end
    end)

    refreshSpyButton = function()
        if ui.spyButton and ui.spyButton.Parent then
            ui.spyButton.Text = state.spyOn and "Remote Spy: ON" or "Remote Spy: OFF"
            ui.spyButton.BackgroundColor3 = state.spyOn and Color3.fromRGB(70, 48, 130) or Color3.fromRGB(34, 34, 46)
        end
    end
end

env.MeowXDump = {
    State = state,
    Root = ROOT,
    DumpAll = function()
        task.spawn(runExclusive, "Full Dump", dumpAll)
    end,
    SpyStart = spyStart,
    SpyStop = spyStop,
    SpySave = spySave,
    SpyReset = spyReset,
    Destroy = function()
        state.alive = false
        state.spyOn = false
        state.cancel = true
        spyFlush()
        env.MeowXSpyDispatch = nil
        env.MeowXKickNotify = nil
        env.MeowXProbe = nil
        env.MeowXProbeMethods = nil
        for _, connection in ipairs(connections) do
            pcall(function()
                connection:Disconnect()
            end)
        end
        if ui.gui then
            pcall(function()
                ui.gui:Destroy()
            end)
        end
        env.MeowXDump = nil
    end,
}

local okGui, guiError = pcall(buildGui)
if not okGui then
    errors[#errors + 1] = "gui: " .. tostring(guiError)
end
if not HAS_WRITE then
    errors[#errors + 1] = "writefile unavailable, results cannot be saved"
end
setStatus("ready, output folder: " .. ROOT)
if CONFIG.AutoStartSpy then
    task.spawn(spyStart)
end
task.spawn(acm.start)
