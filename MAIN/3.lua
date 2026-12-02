local env = getgenv()
if env.SnipeHub and env.SnipeHub.Unload then
	pcall(env.SnipeHub.Unload)
end

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local VirtualUser = game:GetService("VirtualUser")
local HttpService = game:GetService("HttpService")
local TeleportService = game:GetService("TeleportService")
local GuiService = game:GetService("GuiService")
local Lighting = game:GetService("Lighting")
local RunService = game:GetService("RunService")
local CollectionService = game:GetService("CollectionService")
local UserInputService = game:GetService("UserInputService")
local player = Players.LocalPlayer or Players.PlayerAdded:Wait()

if not game:IsLoaded() then
	game.Loaded:Wait()
end

local Lifecycle = { alive = true, connections = {}, cleanups = {} }

function Lifecycle.track(connection)
	table.insert(Lifecycle.connections, connection)
	return connection
end

function Lifecycle.onCleanup(callback)
	table.insert(Lifecycle.cleanups, callback)
end

function Lifecycle.unload()
	if not Lifecycle.alive then
		return
	end
	Lifecycle.alive = false
	for _, connection in ipairs(Lifecycle.connections) do
		pcall(function()
			connection:Disconnect()
		end)
	end
	for _, callback in ipairs(Lifecycle.cleanups) do
		pcall(callback)
	end
	env.SnipeHub = nil
end

env.SnipeHub = { Unload = Lifecycle.unload }

local Setup = {}

function Setup.isThisGame()
	local waited = 0
	while waited < 25 do
		local remotes = ReplicatedStorage:FindFirstChild("Remotes")
		if remotes and remotes:FindFirstChild("HerdShoot") and remotes:FindFirstChild("HerdWatch") then
			return true
		end
		waited = waited + task.wait(0.5)
	end
	return false
end

local isThisGame = Setup.isThisGame()
local MX = loadstring(game:HttpGet("https://raw.githubusercontent.com/yuewny/MX/main/Source.lua"))()

for _, name in ipairs({ "Notify", "Info", "Error", "Warn", "Success" }) do
	MX[name] = function() end
end

if not isThisGame then
	Lifecycle.unload()
	return
end

local Util = {}

function Util.waitFor(check, seconds)
	local waited = 0
	while Lifecycle.alive and waited < seconds do
		if check() then
			return true
		end
		waited = waited + (task.wait(0.05) or 0.05)
	end
	return check()
end

function Util.loop(interval, callback)
	task.spawn(function()
		while Lifecycle.alive do
			if not pcall(callback) then
				task.wait(1)
			end
			task.wait(interval)
		end
	end)
end

function Util.playerModule(path)
	local node = player:FindFirstChild("PlayerScripts")
	node = node and node:FindFirstChild("Client")
	for part in string.gmatch(path, "[^%.]+") do
		node = node and node:FindFirstChild(part)
	end
	if not node then
		return nil
	end
	local ok, result = pcall(require, node)
	return ok and type(result) == "table" and result or nil
end

function Util.safeRequire(path)
	local node = ReplicatedStorage
	for part in string.gmatch(path, "[^%.]+") do
		node = node and node:FindFirstChild(part)
	end
	if not node then
		return nil
	end
	local ok, result = pcall(require, node)
	return ok and type(result) == "table" and result or nil
end

local Settings = {}

function Settings.get(name, default)
	local value = MX.Flags[name]
	if value == nil then
		return default
	end
	return value
end

function Settings.on(name)
	return Settings.get(name, false) == true
end

function Settings.has(name, value)
	local list = Settings.get(name, nil)
	return type(list) == "table" and table.find(list, value) ~= nil
end

function Settings.count(name)
	local list = Settings.get(name, nil)
	return type(list) == "table" and #list or 0
end

local Status = { label = nil, last = nil }

function Status.set(text)
	if Status.label and Status.last ~= text then
		Status.last = text
		pcall(function()
			Status.label:Set("Status: " .. text)
		end)
	end
end

local Remotes = {}

function Remotes.find(name)
	local folder = ReplicatedStorage:FindFirstChild("Remotes")
	return folder and folder:FindFirstChild(name)
end

function Remotes.invoke(name, ...)
	local target = Remotes.find(name)
	if not (target and target:IsA("RemoteFunction")) then
		return false, nil
	end
	local args = table.pack(...)
	return pcall(function()
		return target:InvokeServer(table.unpack(args, 1, args.n))
	end)
end

function Remotes.fire(name, ...)
	local target = Remotes.find(name)
	if not (target and target:IsA("RemoteEvent")) then
		return false
	end
	local args = table.pack(...)
	return (pcall(function()
		target:FireServer(table.unpack(args, 1, args.n))
	end))
end

local Shared = {
	eggs = Util.safeRequire("Shared.Eggs"),
	herd = Util.safeRequire("Shared.Herd"),
	reach = Util.safeRequire("Shared.ScopeReach"),
	quests = Util.safeRequire("Shared.Quests"),
	guns = Util.safeRequire("Shared.GunShop"),
	afk = Util.safeRequire("Shared.AfkStation"),
	farm = Util.safeRequire("Shared.Farm"),
}

local Modules = {
	scope = Util.playerModule("Scope"),
	cutscene = Util.playerModule("ShotCutscene"),
	inventory = Util.playerModule("Inventory"),
}

local Stats = {}

function Stats.number(name, default)
	local value = player:GetAttribute(name)
	return type(value) == "number" and value or default
end

function Stats.money()
	return Stats.number("Money", 0)
end

local Player = {}

function Player.root()
	local char = player.Character
	return char and char:FindFirstChild("HumanoidRootPart")
end

function Player.gui()
	return player:FindFirstChild("PlayerGui")
end

function Player.moveTo(position)
	local root = Player.root()
	if not root then
		return false
	end
	root.AssemblyLinearVelocity = Vector3.zero
	player.Character:PivotTo(CFrame.new(position) * (root.CFrame - root.CFrame.Position))
	return true
end

local Input = {}

function Input.activate(button)
	if not getconnections then
		return false
	end
	local fired = false
	for _, connection in ipairs(getconnections(button.Activated)) do
		if pcall(connection.Fire, connection) then
			fired = true
		end
	end
	return fired
end

function Input.upvalues(func)
	local reader = getupvalues or (debug and debug.getupvalues)
	if not reader then
		return {}
	end
	local ok, list = pcall(reader, func)
	return ok and type(list) == "table" and list or {}
end

local World = {}

function World.tagged(tag)
	for _, part in ipairs(CollectionService:GetTagged(tag)) do
		if part:IsA("BasePart") and part:IsDescendantOf(workspace) then
			return part
		end
	end
	return nil
end

function World.top(part, lift)
	return Vector3.new(part.Position.X, part.Position.Y + part.Size.Y / 2 + lift, part.Position.Z)
end

function World.station()
	local folder = workspace:FindFirstChild("AfkStations")
	return folder and folder:FindFirstChild(tostring(player.UserId))
end

function World.plot()
	if not (Shared.farm and Shared.farm.plotOf) then
		return nil
	end
	local ok, plot = pcall(Shared.farm.plotOf, player.UserId)
	return ok and plot or nil
end

function World.front(part, forward, side)
	if not (part and part:IsA("BasePart")) then
		return nil
	end
	local sign = part:GetAttribute("Face") == "Back" and -1 or 1
	local look = part.CFrame.LookVector * sign
	local flat = Vector3.new(look.X, 0, look.Z)
	if flat.Magnitude < 0.01 then
		return nil
	end
	flat = flat.Unit
	local origin = part.Position + flat * forward + flat:Cross(Vector3.new(0, 1, 0)) * side
	local hit = workspace:Raycast(origin + Vector3.new(0, 20, 0), Vector3.new(0, -60, 0))
	local height = hit and hit.Position.Y or part.Position.Y - part.Size.Y
	return Vector3.new(origin.X, height + 3.5, origin.Z)
end

local Travel = { busy = false, nextAt = 0 }

function Travel.visit(position, action, done, timeout, stay)
	local root = Player.root()
	if not (root and position) then
		return false
	end
	Travel.busy = true
	local origin = root.CFrame
	Player.moveTo(position)
	task.wait(0.4)
	pcall(action)
	task.wait(0.25)
	if done then
		Util.waitFor(function()
			local ok, finished = pcall(done)
			return ok and finished == true
		end, timeout or 6)
		task.wait(0.3)
	end
	root = Player.root()
	if root and not stay then
		root.AssemblyLinearVelocity = Vector3.zero
		root.CFrame = origin
	end
	Travel.busy = false
	return true
end

local Tiers = {}

function Tiers.rank(name)
	local eggs = Shared.eggs
	return eggs and eggs.TierRank and eggs.TierRank[name] or 0
end

function Tiers.of(animal)
	local eggs = Shared.eggs
	if not eggs then
		return "Common"
	end
	local ok, tier = pcall(eggs.tierOf, animal)
	return ok and tier or "Common"
end

function Tiers.stageOf(animal)
	local eggs = Shared.eggs
	if not eggs then
		return nil
	end
	local ok, stage = pcall(eggs.stageOf, animal)
	return ok and tonumber(stage) or nil
end

function Tiers.list()
	local order = Shared.eggs and Shared.eggs.TierOrder or { "Common", "Uncommon", "Rare", "Epic", "Legendary", "Mythic" }
	local list = {}
	for _, name in ipairs(order) do
		if name ~= "Event" then
			table.insert(list, name)
		end
	end
	return list
end

local Pools = { stages = nil, byName = nil }

function Pools.load()
	if Pools.stages then
		return Pools.stages
	end
	Pools.stages = {}
	local herd = Shared.herd
	if not (herd and herd.pools) then
		return Pools.stages
	end
	local ok, normal, mystery = pcall(herd.pools)
	if not ok then
		return Pools.stages
	end
	for stage, list in pairs(normal or {}) do
		Pools.stages[stage] = Pools.stages[stage] or {}
		for _, item in ipairs(list) do
			table.insert(Pools.stages[stage], item.name)
		end
	end
	for stage, list in pairs(mystery or {}) do
		Pools.stages[stage] = Pools.stages[stage] or {}
		for _, name in ipairs(list) do
			table.insert(Pools.stages[stage], name)
		end
	end
	return Pools.stages
end

function Pools.highest(predicate, minimum)
	local reach = Stats.number("ReachStage", 1)
	local stages = Pools.load()
	for stage = reach, math.max(minimum or 1, 1), -1 do
		for _, name in ipairs(stages[stage] or {}) do
			if predicate(name) then
				return stage
			end
		end
	end
	return nil
end

local Quest = { nextClaimAt = 0, nextIntroAt = 0 }

function Quest.read()
	local raw = player:GetAttribute("DailyQuests")
	if type(raw) ~= "string" or raw == "" then
		return nil
	end
	local ok, data = pcall(HttpService.JSONDecode, HttpService, raw)
	return ok and type(data) == "table" and data or nil
end

function Quest.unlocked()
	local stage = Shared.quests and Shared.quests.UnlockStage or 5
	return Stats.number("ReachStage", 1) >= stage
end

function Quest.claim()
	if os.clock() < Quest.nextClaimAt or not Quest.unlocked() then
		return
	end
	local data = Quest.read()
	if not (data and type(data.Slots) == "table") then
		return
	end
	if data.Intro ~= true then
		if os.clock() >= Quest.nextIntroAt then
			Quest.nextIntroAt = os.clock() + 5
			Remotes.fire("Bounty", "Intro")
		end
		return
	end
	local done = 0
	for _, slot in ipairs(data.Slots) do
		if (tonumber(slot.Got) or 0) >= (tonumber(slot.Goal) or math.huge) then
			done = done + 1
		end
	end
	local claimed = tonumber(data.Claimed) or 0
	local total = Shared.quests and Shared.quests.Rewards and #Shared.quests.Rewards or 3
	if claimed < total and claimed < done then
		Quest.nextClaimAt = os.clock() + 1.5
		Remotes.fire("Bounty", "Reward", claimed + 1)
		Status.set("Claimed a quest reward")
	end
end

function Quest.active()
	local data = Quest.read()
	local list = {}
	if not (data and type(data.Slots) == "table") then
		return list
	end
	for _, slot in ipairs(data.Slots) do
		if (tonumber(slot.Got) or 0) < (tonumber(slot.Goal) or 0) then
			table.insert(list, slot)
		end
	end
	return list
end

local Plan = { current = { kind = "rarity" }, stage = nil, train = false }

function Plan.stageNumber(name)
	local creatures = Shared.eggs and Shared.eggs.info
	if not creatures then
		return nil
	end
	local map = Plan.stageMap
	if not map then
		map = {}
		local source = Util.safeRequire("Shared.Creatures")
		for _, item in ipairs(source and source.index and source.index() or {}) do
			local number = Tiers.stageOf(item.name)
			if number and item.stage then
				map[item.stage] = number
			end
		end
		Plan.stageMap = map
	end
	return map[name]
end

function Plan.indexTarget()
	local source = Util.safeRequire("Shared.Creatures")
	local book = Util.safeRequire("Shared.AnimalIndex")
	if not (source and source.index) then
		return nil
	end
	local owned = {}
	for name in string.gmatch(player:GetAttribute("UnlockedAnimals") or "", "[^,]+") do
		owned[name] = true
	end
	local reach = Stats.number("ReachStage", 1)
	for _, item in ipairs(source.index()) do
		local hidden = book and (book.adminOnly(item.stage) or book.limited(item.stage))
		if not owned[item.name] and not hidden and item.tier ~= "Mystery" then
			local stage = Tiers.stageOf(item.name)
			if stage and stage <= reach then
				return { kind = "index", animal = item.name, stage = stage }
			end
		end
	end
	return nil
end

function Plan.fromQuests()
	local slots = Quest.active()
	local reach = Stats.number("ReachStage", 1)
	local plan = { train = false }
	local target, tier, kinds, any = nil, nil, nil, false
	for _, slot in ipairs(slots) do
		local id = slot.Id
		if id == "Target" then
			local stage = Tiers.stageOf(slot.Animal)
			if stage and stage <= reach then
				target = target or { kind = "target", animal = slot.Animal, stage = stage }
			end
		elseif id == "Tier" then
			tier = tier or { kind = "tier", rank = Tiers.rank(slot.Tier) }
		elseif id == "Kinds" then
			local number = Plan.stageNumber(slot.Stage) or 1
			if number <= reach then
				local seen = {}
				for _, name in ipairs(slot.Seen or {}) do
					seen[name] = true
				end
				kinds = kinds or { kind = "kinds", minimum = number, seen = seen }
			end
		elseif id == "Train" then
			plan.train = true
		else
			any = true
		end
	end
	plan.choice = target or tier or kinds or (any and { kind = "any" } or nil)
	return plan
end

function Plan.rarityAllowed(tier)
	local list = Settings.get("Rarities", nil)
	if type(list) ~= "table" or #list == 0 then
		return true
	end
	local lowest = math.huge
	for _, name in ipairs(list) do
		lowest = math.min(lowest, Tiers.rank(name))
	end
	return Tiers.rank(tier) >= lowest
end

function Plan.allows(entry)
	local choice = Plan.current
	if choice.kind == "target" or choice.kind == "index" then
		return entry.Name == choice.animal
	elseif choice.kind == "tier" then
		return Tiers.rank(Tiers.of(entry.Name)) >= choice.rank
	elseif choice.kind == "kinds" then
		return (tonumber(entry.Stage) or 0) >= choice.minimum and not choice.seen[entry.Name]
	elseif choice.kind == "any" then
		return true
	end
	return Plan.rarityAllowed(Tiers.of(entry.Name))
end

function Plan.bestStage(choice)
	local reach = Stats.number("ReachStage", 1)
	if choice.kind == "target" or choice.kind == "index" then
		return choice.stage
	elseif choice.kind == "tier" then
		return Pools.highest(function(name)
			return Tiers.rank(Tiers.of(name)) >= choice.rank
		end) or reach
	elseif choice.kind == "kinds" then
		return Pools.highest(function(name)
			return not choice.seen[name]
		end, choice.minimum) or reach
	elseif choice.kind == "any" then
		return reach
	end
	return Pools.highest(function(name)
		return Plan.rarityAllowed(Tiers.of(name))
	end) or reach
end

function Plan.update()
	local plan = { train = false }
	if Settings.on("AutoQuest") and Quest.unlocked() then
		plan = Plan.fromQuests()
	end
	local index = not plan.choice and Settings.on("AutoIndex") and Plan.indexTarget() or nil
	Plan.current = plan.choice or index or { kind = "rarity" }
	Plan.train = plan.train
	Plan.stage = Plan.bestStage(Plan.current)
end

local Herd = { entries = {}, shot = {}, lastShotAt = 0, lastWatchAt = 0, lastWatch = "" }

function Herd.listen()
	local spawn = Remotes.find("HerdSpawn")
	if spawn then
		Lifecycle.track(spawn.OnClientEvent:Connect(function(entry)
			if type(entry) == "table" and entry.Id then
				Herd.entries[entry.Id] = entry
			end
		end))
	end
	local kill = Remotes.find("HerdKill")
	if kill then
		Lifecycle.track(kill.OnClientEvent:Connect(function(id)
			Herd.entries[id] = nil
			Herd.shot[id] = nil
		end))
	end
end

function Herd.position(entry, now)
	local herd = Shared.herd
	if not (herd and herd.pose) then
		return nil
	end
	local ok, pose = pcall(herd.pose, entry, now)
	return ok and pose and pose.Position or nil
end

function Herd.reachStages()
	local reach = Shared.reach
	if not reach then
		return {}
	end
	local list = {}
	local ok, edge = pcall(function()
		return reach.edge(reach.zoomOf(player))
	end)
	if ok and edge then
		local distance = reach.ViewDistance or 100
		for _, point in ipairs({ edge - 0.01, edge - distance }) do
			local _, number = reach.stageAt(point)
			if number and not table.find(list, number) then
				table.insert(list, number)
			end
		end
	end
	return list
end

function Herd.watch(stage)
	if not stage then
		return
	end
	local stages = Herd.reachStages()
	if not table.find(stages, stage) then
		table.insert(stages, stage)
	end
	local key = table.concat(stages, ",")
	if key == Herd.lastWatch and os.clock() - Herd.lastWatchAt < 4 then
		return
	end
	Herd.lastWatch, Herd.lastWatchAt = key, os.clock()
	Remotes.fire("HerdWatch", stages)
	task.spawn(function()
		local ok, list = Remotes.invoke("HerdList", stage)
		if ok and type(list) == "table" then
			for _, entry in ipairs(list) do
				if type(entry) == "table" and entry.Id then
					Herd.entries[entry.Id] = entry
				end
			end
		end
	end)
end

function Herd.inReach(position)
	local reach = Shared.reach
	if not reach then
		return true
	end
	local ok, result = pcall(reach.canShoot, player, position.Z)
	return ok and result == true
end

function Herd.pick(now)
	local herd = Shared.herd
	local best, bestKey, bestPosition = nil, -math.huge, nil
	for id, entry in pairs(Herd.entries) do
		local locked = Herd.shot[id] and os.clock() < Herd.shot[id]
		local position = Herd.position(entry, now)
		if not position then
			Herd.entries[id] = nil
		elseif not locked and Plan.allows(entry) and Herd.inReach(position) then
			local remaining = (herd.duration(entry) or 0) - (now - (entry.T0 or now))
			local key = Tiers.rank(Tiers.of(entry.Name)) * 100000 - remaining
			if key > bestKey then
				best, bestKey, bestPosition = entry, key, position
			end
		end
	end
	return best, bestPosition
end

local Hunt = { enterAt = 0, enterUntil = 0, fireCache = nil, normalTried = {}, cancelled = false }

function Hunt.scoped()
	return Modules.scope ~= nil and Modules.scope.isActive() == true
end

function Hunt.inZone()
	local zone = World.tagged("ScopeZone")
	local root = Player.root()
	if not (zone and root) then
		return false
	end
	local offset = zone.CFrame:PointToObjectSpace(root.Position)
	return math.abs(offset.X) <= zone.Size.X / 2 and math.abs(offset.Z) <= zone.Size.Z / 2 and offset.Y > -zone.Size.Y and offset.Y < 10
end

function Hunt.enter(instant)
	if os.clock() < Hunt.enterAt then
		return
	end
	local zone = World.tagged("ScopeZone")
	if not zone then
		return
	end
	Status.set("Moving to the shooting area")
	if instant then
		Hunt.enterAt = os.clock() + 1.5
		Player.moveTo(World.top(zone, 3))
		return
	end
	Hunt.enterAt = os.clock() + 12
	local outside = zone.CFrame:PointToWorldSpace(Vector3.new(0, 0, -zone.Size.Z / 2 - 12))
	Player.moveTo(Vector3.new(outside.X, zone.Position.Y + 4, outside.Z))
	task.wait(0.4)
	Player.moveTo(World.top(zone, 3))
end

function Hunt.reset()
	Hunt.enterAt = 0
	table.clear(Hunt.normalTried)
end

function Hunt.instant(entry, position)
	Herd.shot[entry.Id] = os.clock() + 0.9
	Herd.lastShotAt = os.clock()
	Remotes.fire("ShotFx", position)
	Remotes.fire("HerdShoot", entry.Id)
end

function Hunt.fireFunction()
	if Hunt.fireCache then
		return Hunt.fireCache
	end
	if not (getconnections and Modules.scope) then
		return nil
	end
	for _, connection in ipairs(getconnections(UserInputService.InputBegan)) do
		local func = connection.Function
		if type(func) == "function" and not (isexecutorclosure and isexecutorclosure(func)) then
			local holdsScope, target = false, nil
			for _, value in pairs(Input.upvalues(func)) do
				if value == Modules.scope then
					holdsScope = true
				elseif type(value) == "function" then
					target = value
				end
			end
			if holdsScope and target then
				Hunt.fireCache = target
				return target
			end
		end
	end
	return nil
end

function Hunt.state()
	if not Modules.scope then
		return nil
	end
	for _, value in pairs(Input.upvalues(Modules.scope.isActive)) do
		if type(value) == "table" and value.yaw ~= nil and value.pitch ~= nil then
			return value
		end
	end
	return nil
end

function Hunt.model(id)
	local view = workspace:FindFirstChild("HerdView")
	if not view then
		return nil
	end
	for _, model in ipairs(view:GetChildren()) do
		if model:IsA("Model") and model:GetAttribute("HerdId") == id then
			return model
		end
	end
	return nil
end

function Hunt.aim(position)
	local state, camera = Hunt.state(), workspace.CurrentCamera
	if not (state and camera) then
		return false
	end
	local direction = position - camera.CFrame.Position
	if direction.Magnitude < 1 then
		return false
	end
	state.yaw = math.atan2(-direction.X, -direction.Z)
	state.pitch = math.asin(math.clamp(direction.Unit.Y, -1, 1))
	return true
end

function Hunt.normal(entry, position)
	local fire, model = Hunt.fireFunction(), Hunt.model(entry.Id)
	local hitbox = model and model:FindFirstChild("Hitbox")
	if not (fire and hitbox and Hunt.scoped()) or Hunt.normalTried[entry.Id] then
		Hunt.instant(entry, position)
		return
	end
	Hunt.normalTried[entry.Id] = true
	Herd.shot[entry.Id] = os.clock() + 2.5
	Herd.lastShotAt = os.clock()
	if Hunt.aim(hitbox.Position) then
		RunService.RenderStepped:Wait()
		RunService.RenderStepped:Wait()
		if Hunt.aim(hitbox.Position) then
			RunService.RenderStepped:Wait()
		end
		pcall(fire)
	else
		Hunt.instant(entry, position)
	end
end

function Hunt.step()
	if Travel.busy then
		return
	end
	Plan.update()
	Herd.watch(Plan.stage)
	local mode = Plan.current.kind == "index" and "Instant" or Settings.get("ShootMode", "Instant")
	if mode == "Instant" then
		if not Hunt.inZone() then
			Hunt.enter(true)
			return
		end
		if Hunt.scoped() then
			pcall(Modules.scope.exit)
		end
	elseif not (Hunt.scoped() or Hunt.inZone()) then
		Hunt.enter()
		return
	elseif not Hunt.scoped() then
		Status.set("Waiting for the scope")
		return
	end
	if os.clock() - Herd.lastShotAt < (mode == "Instant" and 0.31 or 0.4) then
		return
	end
	local now = workspace:GetServerTimeNow()
	local entry, position = Herd.pick(now)
	if not entry then
		Status.set("Waiting for animals")
		return
	end
	Status.set("Sniping " .. tostring(entry.Name))
	if mode == "Normal" then
		Hunt.normal(entry, position)
	else
		Hunt.instant(entry, position)
	end
end

local Training = { enterAt = 0, lastBoostAt = 0, lastReturn = nil }

function Training.active()
	local value = player:GetAttribute("AfkTraining")
	return value ~= nil and value ~= false
end

function Training.enter()
	if os.clock() < Training.enterAt then
		return
	end
	local station = World.station()
	local origin = station and station:GetAttribute("Origin")
	if typeof(origin) ~= "CFrame" then
		return
	end
	Training.enterAt = os.clock() + 4
	if Hunt.scoped() then
		pcall(Modules.scope.exit)
	end
	Status.set("Moving to the dummy")
	Player.moveTo(Vector3.new(origin.X, origin.Y + 3, origin.Z))
end

function Training.popup()
	local gui = Player.gui()
	gui = gui and gui:FindFirstChild("AfkStation")
	if not gui then
		return
	end
	for _, label in ipairs(gui:GetDescendants()) do
		if label:IsA("TextLabel") and label.Name == "Times" and label.Text == "x2" then
			local button = label.Parent
			if button and button:IsA("GuiButton") and not button:GetAttribute("Tapped") then
				button:SetAttribute("Tapped", true)
				button.Visible = false
				if not Input.activate(button) then
					Remotes.fire("AfkBoost")
				end
				Status.set("Claimed the x2 boost")
				return
			end
		end
	end
end

function Training.step()
	if Travel.busy then
		return
	end
	if Training.active() then
		Status.set("Training")
		Training.popup()
	else
		Training.enter()
	end
end

function Training.leave()
	if Training.active() then
		Remotes.fire("AfkLeave")
	end
	local plot = Shared.farm and Shared.farm.frontOf
	local ok, front = pcall(function()
		return plot and plot(player.UserId)
	end)
	local root = Player.root()
	if root and ok and typeof(front) == "CFrame" then
		root.AssemblyLinearVelocity = Vector3.zero
		root.CFrame = front + Vector3.new(0, 3, 0)
	end
end

local Sell = { nextAt = 0 }

function Sell.padSpot()
	local pad = World.tagged("SellPad")
	return pad and World.top(pad, 3) or nil
end

function Sell.pets()
	local inventory = Modules.inventory
	local state = inventory and inventory.state
	local pets, list = state and state.Pets or {}, {}
	for _, pet in ipairs(pets) do
		if not pet.Equipped and not pet.NoSell then
			table.insert(list, pet)
		end
	end
	return list
end

function Sell.all()
	local threshold = math.max(tonumber(Settings.get("SellAllAt", 30)) or 30, 1)
	if os.clock() < Sell.nextAt or #Sell.pets() < threshold then
		return false
	end
	Sell.nextAt = os.clock() + 5
	Status.set("Selling everything")
	Travel.visit(Sell.padSpot(), function()
		Remotes.fire("EggAction", "SellAll")
	end, function()
		return #Sell.pets() == 0
	end, 10, true)
	return true
end

function Sell.within(tier)
	local list = Settings.get("SellRarities", nil)
	if type(list) ~= "table" then
		return false
	end
	local highest = -1
	for _, name in ipairs(list) do
		highest = math.max(highest, Tiers.rank(name))
	end
	return Tiers.rank(tier) <= highest
end

function Sell.byRarity()
	if os.clock() < Sell.nextAt or Settings.count("SellRarities") == 0 then
		return false
	end
	local ids = {}
	for _, pet in ipairs(Sell.pets()) do
		if Sell.within(Tiers.of(pet.Animal)) then
			table.insert(ids, pet.Id)
		end
	end
	if #ids == 0 then
		return false
	end
	Sell.nextAt = os.clock() + 3
	Status.set("Selling by rarity")
	Travel.visit(Sell.padSpot(), function()
		for _, id in ipairs(ids) do
			Remotes.fire("EggAction", "Sell", id)
			task.wait(0.08)
		end
	end, function()
		for _, pet in ipairs(Sell.pets()) do
			if Sell.within(Tiers.of(pet.Animal)) then
				return false
			end
		end
		return true
	end, 10, true)
	return true
end

local Shop = { nextAt = 0 }

function Shop.owned()
	return Shared.guns and Shared.guns.owned(player) or {}
end

function Shop.target()
	local guns = Shared.guns
	if not (guns and guns.Guns) then
		return nil
	end
	local owned, money = Shop.owned(), Stats.money()
	local highest, pick = 0, nil
	for id in pairs(owned) do
		highest = math.max(highest, id)
	end
	for _, gun in ipairs(guns.Guns) do
		if gun[1] > highest and gun[4] <= money then
			pick = gun[1]
		end
	end
	return pick, highest
end

function Shop.step()
	if os.clock() < Shop.nextAt then
		return false
	end
	local pick, highest = Shop.target()
	local current = Stats.number("GunId", 0)
	local equip = pick or (highest > current and highest or nil)
	if not equip then
		return false
	end
	local pad = World.tagged("GunShopPad")
	if not pad then
		return false
	end
	Shop.nextAt = os.clock() + 4
	Status.set("Buying a gun")
	Travel.visit(World.top(pad, 3), function()
		if pick then
			Remotes.fire("GunShopBuy", pick)
			task.wait(0.6)
		end
		Remotes.fire("GunShopEquip", equip)
	end, function()
		return (not pick or Shop.owned()[pick] ~= nil) and Stats.number("GunId", 0) == equip
	end, 8, true)
	return true
end

local Upgrades = { dummyAt = 0, baseAt = 0 }

function Upgrades.dummy()
	local afk = Shared.afk
	if not afk or os.clock() < Upgrades.dummyAt then
		return false
	end
	local next = afk.after(afk.level(player))
	if not (next and next.Price and Stats.money() >= next.Price) then
		return false
	end
	Upgrades.dummyAt = os.clock() + 3
	Status.set("Upgrading the dummy")
	if Training.active() then
		Remotes.fire("AfkUpgrade")
		return true
	end
	local station = World.station()
	local sign = station and station:FindFirstChild("Sign")
	local spot = sign and World.front(sign:FindFirstChild("Screen"), 9, 0)
	if not spot then
		return false
	end
	local before = afk.level(player)
	Travel.visit(spot, function()
		Remotes.fire("AfkUpgrade")
	end, function()
		return afk.level(player) > before
	end, 6)
	return true
end

function Upgrades.base()
	local farm = Shared.farm
	if not farm or os.clock() < Upgrades.baseAt then
		return false
	end
	local level = Stats.number("FarmLevel", 1)
	local price = farm.Prices[level + 1]
	local plot = World.plot()
	if not (price and plot and Stats.money() >= price and (plot:GetAttribute("MaxLevel") or 0) >= level + 1) then
		return false
	end
	local screen = plot:FindFirstChild("Upgrade")
	screen = screen and screen:FindFirstChild("Screen")
	local spot = World.front(screen, 9, 0)
	if not spot then
		return false
	end
	Upgrades.baseAt = os.clock() + 4
	Status.set("Upgrading the base")
	Travel.visit(spot, function()
		Remotes.fire("FarmUpgrade")
	end, function()
		return Stats.number("FarmLevel", 1) > level
	end, 6)
	return true
end

local Pets = { nextAt = 0 }

function Pets.improvable()
	local inventory = Modules.inventory
	local state = inventory and inventory.state
	if not state then
		return false
	end
	local equipped, lowest, best, count = 0, math.huge, 0, 0
	for _, pet in ipairs(state.Pets or {}) do
		local cash = tonumber(pet.Cash) or 0
		if pet.Equipped then
			equipped = equipped + 1
			lowest = math.min(lowest, cash)
		elseif not pet.NoSell then
			best = math.max(best, cash)
			count = count + 1
		end
	end
	local limit = tonumber(state.MaxEquipped) or 0
	return count > 0 and (equipped < limit or best > lowest)
end

function Pets.equipBest()
	if os.clock() < Pets.nextAt or not Pets.improvable() then
		return
	end
	Pets.nextAt = os.clock() + 1
	Remotes.fire("EggAction", "EquipBest")
end

local Automation = { mode = nil, sliceStart = os.clock(), sliceMode = "shoot" }

Automation.ShootSeconds = 150
Automation.TrainSeconds = 60

function Automation.desired()
	local shoot = Settings.on("AutoShoot")
	local train = Settings.on("AutoTrain") or (Settings.on("AutoQuest") and Plan.train)
	if shoot and train then
		if Settings.on("AutoQuest") and Plan.train then
			return "train"
		end
		local limit = Automation.sliceMode == "shoot" and Automation.ShootSeconds or Automation.TrainSeconds
		if os.clock() - Automation.sliceStart >= limit then
			Automation.sliceMode = Automation.sliceMode == "shoot" and "train" or "shoot"
			Automation.sliceStart = os.clock()
		end
		return Automation.sliceMode
	end
	if shoot then
		return "shoot"
	end
	if train then
		return "train"
	end
	return nil
end

function Automation.switch(mode)
	if Automation.mode == mode then
		return
	end
	if Automation.mode == "train" then
		Training.leave()
	elseif Automation.mode == "shoot" and Hunt.scoped() then
		pcall(Modules.scope.exit)
	end
	Hunt.reset()
	Training.enterAt = 0
	Automation.mode = mode
	if not mode then
		Status.set("Idle")
	end
end

function Automation.chores()
	if Travel.busy then
		return true
	end
	if Settings.on("AutoClaimQuest") then
		Quest.claim()
	end
	if Settings.on("AutoEquipBest") then
		Pets.equipBest()
	end
	if Settings.on("AutoSellAll") and Sell.all() then
		return true
	end
	if Settings.on("AutoSellRarity") and Sell.byRarity() then
		return true
	end
	if Settings.on("AutoGun") and Shop.step() then
		return true
	end
	if Settings.on("AutoDummy") and Upgrades.dummy() then
		return true
	end
	if Settings.on("AutoBase") and Upgrades.base() then
		return true
	end
	return false
end

function Automation.cycle()
	Plan.update()
	if Automation.chores() then
		Hunt.reset()
		return
	end
	local mode = Automation.desired()
	Automation.switch(mode)
	if mode == "shoot" then
		Hunt.step()
	elseif mode == "train" then
		Training.step()
	end
end

local Utility = { originals = {}, lowApplied = false, lastCap = nil, rejoining = false, renderOff = false, lowConnection = nil }

function Utility.rejoin()
	if Utility.rejoining then
		return
	end
	Utility.rejoining = true
	Status.set("Rejoining")
	local ok = pcall(function()
		if #Players:GetPlayers() <= 1 then
			TeleportService:Teleport(game.PlaceId, player)
		else
			TeleportService:TeleportToPlaceInstance(game.PlaceId, game.JobId, player)
		end
	end)
	task.delay(ok and 15 or 3, function()
		Utility.rejoining = false
	end)
end

function Utility.servers(order)
	local list, cursor = {}, nil
	for _ = 1, 3 do
		local url = string.format("https://games.roblox.com/v1/games/%d/servers/Public?sortOrder=%s&limit=100", game.PlaceId, order)
		if cursor then
			url = url .. "&cursor=" .. cursor
		end
		local ok, data = pcall(function()
			return HttpService:JSONDecode(game:HttpGet(url))
		end)
		if not (ok and type(data) == "table" and type(data.data) == "table") then
			break
		end
		for _, server in ipairs(data.data) do
			if server.id ~= game.JobId and server.playing and server.maxPlayers and server.playing < server.maxPlayers then
				table.insert(list, server)
			end
		end
		cursor = data.nextPageCursor
		if not cursor then
			break
		end
	end
	return list
end

function Utility.hop(lowest)
	task.spawn(function()
		Status.set("Searching for a server")
		local list = Utility.servers("Asc")
		if #list == 0 then
			return
		end
		if lowest then
			table.sort(list, function(a, b)
				return a.playing < b.playing
			end)
		end
		local pick = lowest and list[1] or list[math.random(1, #list)]
		Status.set("Joining a new server")
		pcall(function()
			TeleportService:TeleportToPlaceInstance(game.PlaceId, pick.id, player)
		end)
	end)
end

function Utility.watchErrors()
	Lifecycle.track(GuiService.ErrorMessageChanged:Connect(function(message)
		if Settings.on("AutoReconnect") and type(message) == "string" and message ~= "" then
			task.wait(2)
			Utility.rejoin()
		end
	end))
	local ok, overlay = pcall(function()
		return game:GetService("CoreGui").RobloxPromptGui:WaitForChild("promptOverlay", 10)
	end)
	if ok and overlay then
		Lifecycle.track(overlay.ChildAdded:Connect(function(child)
			if child.Name == "ErrorPrompt" and Settings.on("AutoReconnect") then
				task.wait(2)
				Utility.rejoin()
			end
		end))
	end
end

function Utility.lowGraphics(instance)
	if instance:IsA("BasePart") then
		if not Utility.originals[instance] then
			Utility.originals[instance] = { instance.Material, instance.Reflectance, instance.CastShadow }
		end
		instance.Material = Enum.Material.SmoothPlastic
		instance.Reflectance = 0
		instance.CastShadow = false
	elseif instance:IsA("Decal") or instance:IsA("Texture") then
		if not Utility.originals[instance] then
			Utility.originals[instance] = { instance.Transparency }
		end
		instance.Transparency = 1
	elseif instance:IsA("ParticleEmitter") or instance:IsA("Trail") or instance:IsA("Beam") or instance:IsA("Fire") or instance:IsA("Smoke") or instance:IsA("Sparkles") then
		if not Utility.originals[instance] then
			Utility.originals[instance] = { instance.Enabled }
		end
		instance.Enabled = false
	elseif instance:IsA("PostEffect") or instance:IsA("Atmosphere") then
		if not Utility.originals[instance] then
			Utility.originals[instance] = { instance:IsA("PostEffect") and instance.Enabled or instance.Density }
		end
		if instance:IsA("PostEffect") then
			instance.Enabled = false
		else
			instance.Density = 0
		end
	end
end

function Utility.applyLow()
	if Utility.lowApplied then
		return
	end
	Utility.lowApplied = true
	Utility.originals.lighting = { Lighting.GlobalShadows, Lighting.FogEnd }
	pcall(function()
		settings().Rendering.QualityLevel = Enum.QualityLevel.Level01
	end)
	Lighting.GlobalShadows = false
	Lighting.FogEnd = 9e8
	local terrain = workspace:FindFirstChildOfClass("Terrain")
	if terrain then
		Utility.originals.terrain = { terrain.WaterWaveSize, terrain.WaterReflectance, terrain.WaterTransparency }
		terrain.WaterWaveSize = 0
		terrain.WaterReflectance = 0
		terrain.WaterTransparency = 1
	end
	task.spawn(function()
		local count = 0
		for _, root in ipairs({ workspace, Lighting }) do
			for _, instance in ipairs(root:GetDescendants()) do
				pcall(Utility.lowGraphics, instance)
				count = count + 1
				if count % 400 == 0 then
					task.wait()
				end
			end
		end
	end)
	Utility.lowConnection = workspace.DescendantAdded:Connect(function(instance)
		if Utility.lowApplied then
			pcall(Utility.lowGraphics, instance)
		end
	end)
	Lifecycle.track(Utility.lowConnection)
end

function Utility.restoreLow()
	if not Utility.lowApplied then
		return
	end
	Utility.lowApplied = false
	if Utility.lowConnection then
		Utility.lowConnection:Disconnect()
		Utility.lowConnection = nil
	end
	local saved = Utility.originals
	Utility.originals = {}
	local lighting = saved.lighting
	if lighting then
		Lighting.GlobalShadows, Lighting.FogEnd = lighting[1], lighting[2]
	end
	local terrain = workspace:FindFirstChildOfClass("Terrain")
	if terrain and saved.terrain then
		terrain.WaterWaveSize, terrain.WaterReflectance, terrain.WaterTransparency = saved.terrain[1], saved.terrain[2], saved.terrain[3]
	end
	for instance, values in pairs(saved) do
		if typeof(instance) == "Instance" and instance.Parent then
			pcall(function()
				if instance:IsA("BasePart") then
					instance.Material, instance.Reflectance, instance.CastShadow = values[1], values[2], values[3]
				elseif instance:IsA("Decal") or instance:IsA("Texture") then
					instance.Transparency = values[1]
				elseif instance:IsA("Atmosphere") then
					instance.Density = values[1]
				else
					instance.Enabled = values[1]
				end
			end)
		end
	end
end

function Utility.sync()
	if Settings.on("LowGraphics") then
		Utility.applyLow()
	else
		Utility.restoreLow()
	end
	local wantOff = Settings.on("NoRender")
	if wantOff ~= Utility.renderOff then
		Utility.renderOff = wantOff
		pcall(function()
			RunService:Set3dRenderingEnabled(not wantOff)
		end)
	end
	local cap = math.floor(tonumber(Settings.get("FpsCap", 0)) or 0)
	if cap ~= Utility.lastCap then
		Utility.lastCap = cap
		if setfpscap then
			pcall(setfpscap, cap > 0 and cap or 1000)
		end
	end
end

function Utility.antiAfk()
	if Settings.on("AntiAfk") then
		pcall(function()
			VirtualUser:CaptureController()
			VirtualUser:ClickButton2(Vector2.zero)
		end)
	end
end

Lifecycle.onCleanup(function()
	Utility.restoreLow()
	if Utility.renderOff then
		pcall(function()
			RunService:Set3dRenderingEnabled(true)
		end)
	end
end)

local Interface = {}

function Interface.build()
	local window = MX:CreateWindow({
		Title = "MX HUB",
		SubTitle = "Snipe For Animals",
		Size = Vector2.new(720, 460),
		TabWidth = 170,
		Theme = "Mono",
		MobileButton = "Auto",
		Effect = "Stars",
		Home = true,
		Settings = true,
	})
	local originalDestroy = MX.Destroy
	MX.Destroy = function(...)
		Lifecycle.unload()
		return originalDestroy(...)
	end
	window:AddCategory("Main")
	local tabs = {
		farming = window:AddTab({ Title = "Farming", Icon = "layout-grid" }),
		shop = window:AddTab({ Title = "Shop", Icon = "shopping-cart" }),
		utility = window:AddTab({ Title = "Utility", Icon = "wrench" }),
	}
	pcall(function()
		tabs.utility.Btn.LayoutOrder = 1000000
		window._settingsTab.Btn.LayoutOrder = 1000001
	end)
	return tabs
end

function Interface.farming(tab)
	local tiers = Tiers.list()
	local shooting = tab:AddSection({ Title = "Shooting", Icon = "crosshair", Side = "Left" })
	shooting:AddToggle({ Title = "Auto Shoot", Flag = "AutoShoot" })
	shooting:AddDropdown({ Title = "Mode", Flag = "ShootMode", Values = { "Normal", "Instant" }, Default = "Instant" })
	shooting:AddDropdown({ Title = "Rarity", Flag = "Rarities", Values = tiers, Default = {}, Multi = true })
	shooting:AddToggle({ Title = "Equip Best Pet", Flag = "AutoEquipBest" })
	local index = tab:AddSection({ Title = "Index", Icon = "list-checks", Side = "Left" })
	index:AddToggle({ Title = "Auto Index", Flag = "AutoIndex" })
	local train = tab:AddSection({ Title = "Train", Icon = "flame", Side = "Right" })
	train:AddToggle({ Title = "Auto Train", Flag = "AutoTrain" })
	local quest = tab:AddSection({ Title = "Quest", Icon = "scroll", Side = "Right" })
	quest:AddToggle({ Title = "Auto Quest", Flag = "AutoQuest" })
	quest:AddToggle({ Title = "Claim Quest", Flag = "AutoClaimQuest" })
end

function Interface.shop(tab)
	local tiers = Tiers.list()
	local sell = tab:AddSection({ Title = "Sell", Icon = "banknote", Side = "Left" })
	sell:AddToggle({ Title = "Sell All", Flag = "AutoSellAll" })
	sell:AddSlider({ Title = "Sell All At", Flag = "SellAllAt", Min = 1, Max = 60, Default = 30, Increment = 1 })
	sell:AddToggle({ Title = "Sell By Rarity", Flag = "AutoSellRarity" })
	sell:AddDropdown({ Title = "Rarities", Flag = "SellRarities", Values = tiers, Default = {}, Multi = true })
	local shop = tab:AddSection({ Title = "Shop", Icon = "shopping-bag", Side = "Right" })
	shop:AddToggle({ Title = "Buy Gun", Flag = "AutoGun" })
	local upgrade = tab:AddSection({ Title = "Upgrade", Icon = "trending-up", Side = "Right" })
	upgrade:AddToggle({ Title = "Dummy", Flag = "AutoDummy" })
	upgrade:AddToggle({ Title = "Base", Flag = "AutoBase" })
end

function Interface.utility(tab)
	local safety = tab:AddSection({ Title = "Safety", Icon = "shield" })
	safety:AddToggle({ Title = "Anti AFK", Flag = "AntiAfk", Default = true })
	safety:AddToggle({ Title = "Auto Reconnect", Flag = "AutoReconnect" })
	local server = tab:AddSection({ Title = "Server", Icon = "server" })
	server:AddButton({ Title = "Rejoin", Callback = Utility.rejoin })
	server:AddButton({ Title = "Server Hop", Callback = function()
		Utility.hop(false)
	end })
	server:AddButton({ Title = "Server Hop Lowest", Callback = function()
		Utility.hop(true)
	end })
	local performance = tab:AddSection({ Title = "Performance", Icon = "gauge" })
	performance:AddToggle({ Title = "Low Graphics", Flag = "LowGraphics" })
	performance:AddToggle({ Title = "Disable 3D Rendering", Flag = "NoRender" })
	performance:AddSlider({ Title = "FPS Cap", Flag = "FpsCap", Min = 0, Max = 240, Default = 0, Increment = 5 })
end

local tabs = Interface.build()
Interface.farming(tabs.farming)
Interface.shop(tabs.shop)
Interface.utility(tabs.utility)

Herd.listen()
Lifecycle.onCleanup(function()
	Automation.switch(nil)
end)

Util.loop(0.1, Automation.cycle)
Lifecycle.track(player.Idled:Connect(Utility.antiAfk))
Utility.watchErrors()
Util.loop(0.5, Utility.sync)

MX:LoadAutoConfig()
