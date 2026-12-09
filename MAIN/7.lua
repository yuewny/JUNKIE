local env = getgenv()
if env.CastForFishHub and env.CastForFishHub.Unload then
	pcall(env.CastForFishHub.Unload)
end

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local VirtualUser = game:GetService("VirtualUser")
local HttpService = game:GetService("HttpService")
local TeleportService = game:GetService("TeleportService")
local GuiService = game:GetService("GuiService")
local Lighting = game:GetService("Lighting")
local RunService = game:GetService("RunService")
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
	env.CastForFishHub = nil
end

env.CastForFishHub = { Unload = Lifecycle.unload }

local Setup = {}

function Setup.isThisGame()
	local waited = 0
	while waited < 25 do
		local remotes = ReplicatedStorage:FindFirstChild("Remotes")
		if remotes and remotes:FindFirstChild("Cast") then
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

Util.last = {}

function Util.ready(key, gap)
	local now = os.clock()
	if now - (Util.last[key] or 0) < gap then
		return false
	end
	Util.last[key] = now
	return true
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

function Util.find(root, path)
	local node = root
	for part in string.gmatch(path, "[^%.]+") do
		node = node and node:FindFirstChild(part)
	end
	return node
end

function Util.require(root, path)
	local node = Util.find(root, path)
	if not node then
		return nil
	end
	local ok, result = pcall(require, node)
	return ok and type(result) == "table" and result or nil
end

function Util.count(map)
	local total = 0
	for _ in pairs(map) do
		total = total + 1
	end
	return total
end

function Util.list(value)
	local items = {}
	if type(value) == "table" then
		for _, item in ipairs(value) do
			table.insert(items, item)
		end
	end
	return items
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

function Settings.selected(name)
	local set = {}
	local value = Settings.get(name, {})
	if type(value) == "table" then
		for key, entry in pairs(value) do
			if type(entry) == "string" then
				set[entry] = true
			elseif entry == true and type(key) == "string" then
				set[key] = true
			end
		end
	end
	return set
end

local Remotes = { folder = ReplicatedStorage:WaitForChild("Remotes") }

function Remotes.call(name, ...)
	local remote = Remotes.folder:FindFirstChild(name)
	if not remote then
		return false
	end
	return pcall(remote.InvokeServer, remote, ...)
end

function Remotes.ask(name, ...)
	local ok, result = Remotes.call(name, ...)
	if ok and type(result) == "table" then
		return result
	end
	return nil
end

function Remotes.fire(name, ...)
	local remote = Remotes.folder:FindFirstChild(name)
	if remote then
		pcall(remote.FireServer, remote, ...)
	end
end

local scripts = player:WaitForChild("PlayerScripts")

local Game = {
	data = Util.require(scripts, "Client.Modules.DataClient"),
	config = Util.require(ReplicatedStorage, "Shared.GameConfig"),
	rods = Util.require(ReplicatedStorage, "Shared.Data.Rods"),
	baits = Util.require(ReplicatedStorage, "Shared.Data.Baits"),
	dumbbells = Util.require(ReplicatedStorage, "Shared.Data.Dumbbells"),
	missions = Util.require(ReplicatedStorage, "Shared.Data.Missions"),
	progression = Util.require(ReplicatedStorage, "Shared.Data.Progression"),
	fish = Util.require(ReplicatedStorage, "Shared.Data.Fish"),
	cargo = Util.require(ReplicatedStorage, "Shared.Data.LostCargo"),
	events = Util.require(ReplicatedStorage, "Shared.Data.Events"),
	products = Util.require(ReplicatedStorage, "Shared.Data.Products"),
	roll = Util.require(ReplicatedStorage, "Shared.Roll"),
	zones = Util.require(ReplicatedStorage, "Shared.Data.Zones"),
}

local Data = { cache = {}, fetchedAt = 0 }

function Data.get(key)
	if Game.data and type(Game.data.Get) == "function" then
		local ok, value = pcall(Game.data.Get, key)
		if ok and value ~= nil then
			return value
		end
	end
	if os.clock() - Data.fetchedAt > 1 then
		Data.fetchedAt = os.clock()
		local ok, snapshot = Remotes.call("GetData")
		if ok and type(snapshot) == "table" then
			Data.cache = snapshot
		end
	end
	return Data.cache[key]
end

function Data.cash()
	local value = Data.get("Cash")
	return type(value) == "number" and value or 0
end

function Data.table(key)
	local value = Data.get(key)
	return type(value) == "table" and value or {}
end

local Fish = {}

function Fish.rarity(entry)
	local info = Game.fish and Game.fish.ById and Game.fish.ById[entry.fishId or entry.id]
	return info and info.rarity or nil
end

function Fish.rarities()
	local names, seen = {}, {}
	for _, info in ipairs(Game.fish and Util.list(Game.fish.List) or {}) do
		if type(info.rarity) == "string" and not seen[info.rarity] then
			seen[info.rarity] = true
			table.insert(names, info.rarity)
		end
	end
	if #names == 0 then
		return { "Common", "Uncommon", "Rare", "Epic", "Legendary", "Mythic", "Secret", "Divine", "Celestial" }
	end
	return names
end

local Travel = { away = false }

function Travel.root()
	local character = player.Character
	return character and character:FindFirstChild("HumanoidRootPart")
end

function Travel.visit(position, action)
	local root = Travel.root()
	if not root then
		return
	end
	local origin = root.CFrame
	Travel.away = true
	root.CFrame = CFrame.new(position)
	task.wait(0.25)
	pcall(action)
	root = Travel.root()
	if root then
		root.CFrame = origin
	end
	Travel.away = false
end

local Hunt = { applied = false }

function Hunt.target()
	local rebirths = tonumber(Data.get("Rebirths")) or 0
	local step = Game.progression and Util.list(Game.progression.Rebirths)[rebirths + 1]
	if not step then
		return nil, nil
	end
	local fish = Game.fish and Game.fish.ById and Game.fish.ById[step.need]
	return step.need, fish
end

function Hunt.owns(id)
	for _, key in ipairs({ "Backpack", "Placed", "Aquarium" }) do
		for _, entry in ipairs(Util.list(Data.get(key))) do
			if entry.fishId == id or entry.id == id then
				return true
			end
		end
	end
	return false
end

function Hunt.active()
	if not Settings.on("HuntRebirthFish") then
		return false
	end
	local id, fish = Hunt.target()
	return id ~= nil and fish ~= nil and not Hunt.owns(id)
end

function Hunt.limitFor(fish)
	local config = Game.config
	local zone = Game.zones and Game.zones.ById and Game.zones.ById[fish.zone]
	if not (config and zone) then
		return 0
	end
	local meter = 20
	local power = tonumber(Data.get("CastPower")) or config.START_CAST_POWER or 1
	if config.distanceForPower(power + meter) < zone.startDistance then
		return 0
	end
	local distance = zone.startDistance + config.ZONE_LENGTH * 0.9
	local wanted = math.floor(config.powerForDistance(distance) - meter + 0.5)
	if wanted >= power then
		return 0
	end
	return math.max(wanted, 1)
end

function Hunt.apply()
	if not Settings.on("HuntRebirthFish") then
		if Hunt.applied then
			Hunt.applied = false
			Remotes.call("SetCastLimit", 0)
		end
		return
	end
	local limit = 0
	if Hunt.active() then
		local _, fish = Hunt.target()
		limit = Hunt.limitFor(fish)
	end
	if (tonumber(Data.get("CastLimit")) or 0) ~= limit then
		Remotes.call("SetCastLimit", limit)
	end
	Hunt.applied = true
end

local Fishing = { lastCast = 0 }

function Fishing.backpackFull()
	local limit = Game.config and Game.config.BACKPACK_LIMIT or 100
	return #Util.list(Data.get("Backpack")) >= limit
end

function Fishing.cooldown()
	return Game.config and Game.config.CAST_COOLDOWN or 2
end

function Fishing.atDock(position)
	return math.abs(position.X) <= 56 and position.Z >= -7 and position.Z <= 9.5 and position.Y < 9
end

function Fishing.goToDock()
	local root = Travel.root()
	if not root or Fishing.atDock(root.Position) then
		return
	end
	local ground = workspace:Raycast(Vector3.new(0, 60, 2), Vector3.new(0, -120, 0))
	local height = ground and ground.Position.Y + 3.5 or 4
	root.AssemblyLinearVelocity = Vector3.zero
	root.CFrame = CFrame.new(0, height, 2)
end

function Fishing.cast()
	local wait = Fishing.cooldown() - (os.clock() - Fishing.lastCast)
	if wait > 0 then
		task.wait(math.max(wait, 0.02))
		return
	end
	if Fishing.backpackFull() then
		task.wait(0.1)
		return
	end
	Hunt.apply()
	Fishing.goToDock()
	local lucky = Settings.on("UseLuckyCast") and (tonumber(Data.get("LuckyCasts")) or 0) > 0
	Fishing.lastCast = os.clock()
	local result = Remotes.ask("Cast", 20, lucky)
	if not (result and result.ok) then
		Fishing.lastCast = os.clock() - Fishing.cooldown() + 0.1
	end
end

local Train = { active = false, started = false }

function Train.spot()
	local plot = Util.find(workspace, "World.Plots.Plot" .. tostring(player:GetAttribute("PlotId")))
	local spot = plot and plot:FindFirstChild("TrainingSpot")
	return spot and spot:FindFirstChild("Center")
end

function Train.goToSpot()
	local center = Train.spot()
	local root = Travel.root()
	if not (center and root) then
		return false
	end
	local flat = Vector3.new(center.Position.X - root.Position.X, 0, center.Position.Z - root.Position.Z)
	if flat.Magnitude > 3 then
		root.CFrame = CFrame.new(center.Position + Vector3.new(0, 3, 0))
		task.wait(0.15)
	end
	return true
end

function Train.step()
	if (tonumber(Data.get("DumbbellTier")) or 0) < 1 then
		task.wait(0.5)
		return
	end
	if not Train.active and Train.goToSpot() then
		Remotes.fire("Train", true)
		Train.started = true
	end
	task.wait(0.2)
end

function Train.stop()
	if Train.started then
		Train.started = false
		Train.active = false
		Remotes.fire("Train", false)
	end
end

function Train.onState(state)
	Train.active = state == true
end

function Train.onBonus(kind)
	if kind == "offer" and Settings.on("AutoTrain") then
		Remotes.fire("TrainBonus")
	end
end

local Automation = {}

function Automation.fishing()
	return Settings.on("AutoFish") or Hunt.active()
end

function Automation.step()
	if Travel.away then
		task.wait(0.1)
		return
	end
	if Automation.fishing() then
		Train.stop()
		Fishing.cast()
		return
	end
	if Settings.on("AutoTrain") then
		Train.step()
		return
	end
	Train.stop()
	task.wait(0.25)
end

local Inventory = { known = nil, pending = false }

function Inventory.placeFree()
	if not Settings.on("AutoPlaceFish") then
		return
	end
	local limit = Game.config and Game.config.CAPACITY_LEVELS or {}
	local capacity = limit[tonumber(Data.get("CapacityLevel")) or 1] or limit[1] or 10
	local free = capacity - #Util.list(Data.get("Placed"))
	for _, entry in ipairs(Util.list(Data.get("Backpack"))) do
		if free <= 0 or not entry.uid then
			break
		end
		local ok, placed = Remotes.call("PlaceFish", entry.uid)
		if ok and placed then
			free = free - 1
		end
	end
end

function Inventory.equipBest()
	if not Settings.on("AutoEquipBest") then
		Inventory.known = nil
		return
	end
	local fresh = Inventory.known == nil
	Inventory.known = Inventory.known or {}
	for _, entry in ipairs(Util.list(Data.get("Backpack"))) do
		if entry.uid and not Inventory.known[entry.uid] then
			Inventory.known[entry.uid] = true
			fresh = true
		end
	end
	if fresh or Inventory.pending then
		local ok = Remotes.call("EquipBest")
		Inventory.pending = not ok
	end
end

function Inventory.sellFull()
	if not Settings.on("AutoSellFull") then
		return
	end
	local backpack = Util.list(Data.get("Backpack"))
	local limit = Game.config and Game.config.BACKPACK_LIMIT or 100
	if #backpack < limit then
		return
	end
	for _, entry in ipairs(backpack) do
		if entry.uid and Game.products and Game.products.IsCrateFish(entry) then
			Remotes.call("SellFish", entry.uid)
		end
	end
	Remotes.call("SellAll")
end

function Inventory.sell()
	if Settings.on("AutoSellAll") then
		if #Util.list(Data.get("Backpack")) > 0 then
			Remotes.call("SellAll")
		end
		return
	end
	if not Settings.on("AutoSell") then
		return
	end
	local wanted = Settings.selected("SellRarity")
	if next(wanted) == nil then
		return
	end
	for _, entry in ipairs(Util.list(Data.get("Backpack"))) do
		if entry.uid and wanted[Fish.rarity(entry)] == true then
			Remotes.call("SellFish", entry.uid)
		end
	end
end

function Inventory.step()
	Inventory.equipBest()
	Inventory.placeFree()
	Inventory.sell()
end

local Shop = { lastDumbbell = 0, lastCapacity = 0, lastRebirth = 0 }

function Shop.bestOwned(list, owned)
	local best = 0
	for index, entry in ipairs(list) do
		if owned[entry.id] or (entry.price or 0) <= 0 then
			best = index
		end
	end
	return best
end

function Shop.upgrade(list, ownedKey, equippedKey, buyRemote, equipRemote)
	local owned = Data.table(ownedKey)
	local balance = Data.cash()
	local best = Shop.bestOwned(list, owned)
	for index = #list, best + 1, -1 do
		local entry = list[index]
		if entry.price and entry.price <= balance then
			local ok, bought = Remotes.call(buyRemote, entry.id)
			if ok and bought then
				owned[entry.id] = true
				best = index
			end
			break
		end
	end
	local top = list[best]
	if top and Data.get(equippedKey) ~= top.id then
		Remotes.call(equipRemote, top.id)
	end
end

function Shop.rods()
	if Settings.on("AutoBuyRod") and Game.rods then
		Shop.upgrade(Util.list(Game.rods.List), "RodsOwned", "EquippedRod", "BuyRod", "EquipRod")
	end
end

function Shop.baits()
	if Settings.on("AutoBuyBait") and Game.baits then
		Shop.upgrade(Util.list(Game.baits.List), "BaitsOwned", "EquippedBait", "BuyBait", "EquipBait")
	end
end

function Shop.dumbbell()
	if not (Settings.on("AutoBuyDumbbell") and Game.dumbbells) then
		return
	end
	local entry = Util.list(Game.dumbbells.List)[(tonumber(Data.get("DumbbellTier")) or 0) + 1]
	if entry and (entry.price or 0) <= Data.cash() and os.clock() - Shop.lastDumbbell > 0.1 then
		Shop.lastDumbbell = os.clock()
		Remotes.call("BuyDumbbell")
	end
end

function Shop.capacity()
	if not (Settings.on("AutoUpgradeCapacity") and Game.config) then
		return
	end
	local price = Game.config.CAPACITY_PRICES and Game.config.CAPACITY_PRICES[tonumber(Data.get("CapacityLevel")) or 1]
	if price and price <= Data.cash() and os.clock() - Shop.lastCapacity > 0.1 then
		Shop.lastCapacity = os.clock()
		Remotes.call("UpgradeCapacity")
	end
end

function Shop.rebirth()
	if not (Settings.on("AutoRebirth") and Game.progression) then
		return
	end
	local step = Util.list(Game.progression.Rebirths)[(tonumber(Data.get("Rebirths")) or 0) + 1]
	if step and Hunt.owns(step.need) and os.clock() - Shop.lastRebirth > 1 then
		Shop.lastRebirth = os.clock()
		Remotes.call("Rebirth")
	end
end

local Rewards = { lastGifts = 0, lastDaily = 0, lastFree = 0 }

function Rewards.missions()
	local missions = Game.missions
	if not (Settings.on("AutoClaimMission") and missions) then
		return
	end
	local state = Data.table("Missions")
	if state.season ~= missions.Season() then
		return
	end
	for _, category in ipairs(Util.list(missions.Categories)) do
		local entry = state[category.id]
		local goal = type(entry) == "table" and missions.Goal(category.id, tonumber(entry.tier) or 1)
		if goal and (tonumber(entry.n) or 0) >= goal.goal and Util.ready("mission" .. category.id, 0.4) then
			Remotes.call("ClaimMission", category.id)
		end
	end
end

function Rewards.index()
	local progression = Game.progression
	if not (Settings.on("AutoClaimIndex") and progression) then
		return
	end
	local discovered = progression.IndexCount(Data.get("Index"))
	local claimed = Data.table("IndexClaimed")
	for position, reward in ipairs(Util.list(progression.IndexRewards)) do
		if discovered >= reward.at and not claimed[tostring(reward.at)] and Util.ready("index" .. position, 0.4) then
			Remotes.call("ClaimIndexReward", position)
		end
	end
end

function Rewards.gifts()
	if not Settings.on("AutoClaimGift") or os.clock() - Rewards.lastGifts < 1 then
		return
	end
	Rewards.lastGifts = os.clock()
	local gifts = Game.progression and Util.list(Game.progression.Gifts) or {}
	for position = 1, #gifts do
		Remotes.call("ClaimGift", position)
	end
end

function Rewards.daily()
	if not Settings.on("AutoClaimDaily") or os.clock() - Rewards.lastDaily < 2 then
		return
	end
	Rewards.lastDaily = os.clock()
	Remotes.call("ClaimDaily")
end

function Rewards.free()
	if not Settings.on("AutoClaimFreeFish") or os.clock() - Rewards.lastFree < 2 then
		return
	end
	Rewards.lastFree = os.clock()
	if not Data.get("FreeFishClaimed") then
		Remotes.call("ClaimFreeFish")
	end
	Remotes.call("ClaimRandomFish")
end

function Rewards.step()
	Rewards.missions()
	Rewards.index()
	Rewards.gifts()
	Rewards.daily()
	Rewards.free()
end

local Cargo = { lastBuy = 0, lastFuse = 0, lastClaim = 0 }

function Cargo.live()
	if not Game.cargo then
		return false
	end
	local ok, active = pcall(Game.cargo.Active)
	return ok and active == true
end

function Cargo.stock(item, state)
	if not item.stock then
		return math.huge
	end
	local levels = type(state.stock) == "table" and state.stock or {}
	local ok, index = pcall(Game.cargo.RestockIndex)
	if ok and levels.idx == index then
		return levels[item.id] or 0
	end
	return item.stock
end

function Cargo.potionsWanted()
	local value = Settings.get("PotionsPerFuse", "4 Potions (100%)")
	if type(value) == "table" then
		value = next(Settings.selected("PotionsPerFuse")) or ""
	end
	local amount = tonumber(tostring(value):match("%d")) or 4
	return math.clamp(amount, 1, Game.cargo and Game.cargo.SLOTS or 4)
end

function Cargo.buyPotions()
	if not (Settings.on("AutoBuyPotion") and Cargo.live()) then
		return
	end
	local state = Data.table("Cargo")
	local canes = tonumber(state.canes) or 0
	local owned = tonumber(state.potions) or 0
	for _, item in ipairs(Util.list(Game.cargo.Shop)) do
		if item.id == "potion" then
			while owned < Cargo.potionsWanted() and canes >= item.price and Util.ready("potion", 0.3) do
				local result = Remotes.ask("Cargo", "buy", item.id)
				if not (result and result.ok) then
					return
				end
				owned = owned + 1
				canes = canes - item.price
			end
		end
	end
end

function Cargo.boostNames()
	local names = {}
	for _, item in ipairs(Util.list(Game.cargo and Game.cargo.Shop)) do
		if item.buff then
			table.insert(names, item.name)
		end
	end
	if #names == 0 then
		names = { "Present Magnet", "2x Cash", "Super Luck" }
	end
	return names
end

function Cargo.buyBoosts()
	if not (Settings.on("AutoBuyBoost") and Cargo.live()) then
		return
	end
	local wanted = Settings.selected("BoostItems")
	local state = Data.table("Cargo")
	local canes = tonumber(state.canes) or 0
	if Settings.on("AutoBuyPotion") and (tonumber(state.potions) or 0) < Cargo.potionsWanted() then
		return
	end
	if next(wanted) == nil then
		return
	end
	for _, item in ipairs(Util.list(Game.cargo.Shop)) do
		if item.buff and wanted[item.name] and Cargo.stock(item, state) > 0 and canes >= item.price and Util.ready("boost" .. item.id, 0.4) then
			local result = Remotes.ask("Cargo", "buy", item.id)
			if result and result.ok then
				canes = canes - item.price
			end
		end
	end
end

function Cargo.claim()
	if not (Settings.on("AutoClaimCargo") and Cargo.live()) then
		return
	end
	local state = Data.table("Cargo")
	local found = 0
	for id in pairs(type(state.found) == "table" and state.found or {}) do
		if id ~= "_" then
			found = found + 1
		end
	end
	local claimed = type(state.claimed) == "table" and state.claimed or {}
	for _, milestone in ipairs(Util.list(Game.cargo.Milestones)) do
		if found >= milestone.at and not claimed[tostring(milestone.at)] and Util.ready("claim" .. milestone.at, 0.4) then
			Remotes.ask("Cargo", "claim", milestone.at)
		end
	end
	local personal = type(state.personal) == "table" and state.personal or {}
	for _, reward in ipairs(Util.list(Game.cargo.Personal)) do
		if (tonumber(state.presents) or 0) >= reward.at and not personal[tostring(reward.at)] and Util.ready("personal" .. reward.at, 0.4) then
			Remotes.ask("Cargo", "personal", reward.at)
		end
	end
end

function Cargo.eligible(record)
	local info = type(record) == "table" and Game.fish and Game.fish.ById and Game.fish.ById[record.id]
	if not info or info.endgame or info.legend then
		return false
	end
	if record.e == Game.cargo.MUTATION then
		return false
	end
	if Game.products and Game.products.IsPercentFish and Game.products.IsPercentFish(record) then
		return false
	end
	local own = record.e and Game.events and Game.events.ById and Game.events.ById[record.e]
	local target = Game.events and Game.events.ById and Game.events.ById[Game.cargo.MUTATION]
	if own and target and own.mult > target.mult then
		return false
	end
	return true
end

function Cargo.bestFish()
	local best, bestIncome = nil, -1
	for _, key in ipairs({ "Backpack", "Placed", "Aquarium" }) do
		for _, record in ipairs(Util.list(Data.get(key))) do
			if record.uid and Cargo.eligible(record) then
				local ok, income = pcall(Game.roll.incomeOf, record)
				income = ok and tonumber(income) or 0
				if income > bestIncome then
					best, bestIncome = record, income
				end
			end
		end
	end
	return best
end

function Cargo.fuse()
	if not (Settings.on("AutoFuse") and Cargo.live() and Game.roll) then
		return
	end
	local amount = Cargo.potionsWanted()
	if (tonumber(Data.table("Cargo").potions) or 0) < amount or os.clock() - Cargo.lastFuse < 0.5 then
		return
	end
	local record = Cargo.bestFish()
	if not record then
		return
	end
	Cargo.lastFuse = os.clock()
	local result = Remotes.ask("Cargo", "fuse", record.uid, amount)
	if not (result and result.ok) then
		Cargo.lastFuse = os.clock() + 1
	end
end

function Cargo.step()
	Cargo.claim()
	Cargo.buyPotions()
	Cargo.buyBoosts()
	Cargo.fuse()
end

local Lanterns = { lastPlace = 0 }

function Lanterns.place()
	if not Settings.on("AutoPlaceLantern") or os.clock() - Lanterns.lastPlace < 0.2 then
		return
	end
	for _, key in ipairs(Util.list(Data.get("Eggs"))) do
		local ok, placed = Remotes.call("PlaceEgg", key)
		if not (ok and placed) then
			Lanterns.lastPlace = os.clock() + 0.5
			return
		end
	end
end

function Lanterns.plot()
	local plots = Util.find(workspace, "World.Plots")
	for _, plot in ipairs(plots and plots:GetChildren() or {}) do
		if plot:GetAttribute("OwnerUserId") == player.UserId then
			return plot
		end
	end
	return nil
end

function Lanterns.prompts()
	local folder = Lanterns.plot()
	folder = folder and folder:FindFirstChild("Eggs")
	local list = {}
	for _, item in ipairs(folder and folder:GetDescendants() or {}) do
		if item:IsA("ProximityPrompt") and item.Enabled and item.ActionText == "Open" then
			table.insert(list, item)
		end
	end
	return list
end

function Lanterns.open(prompt)
	prompt.HoldDuration = 0
	if fireproximityprompt then
		fireproximityprompt(prompt)
		return
	end
	prompt:InputHoldBegin()
	prompt:InputHoldEnd()
end

function Lanterns.hatch()
	if not Settings.on("AutoOpenLantern") or Travel.away then
		return
	end
	for _, prompt in ipairs(Lanterns.prompts()) do
		local anchor = prompt.Parent
		if anchor and anchor:IsA("BasePart") then
			Travel.visit(anchor.Position + Vector3.new(0, 3, 5), function()
				Lanterns.open(prompt)
				task.wait(0.2)
			end)
		end
	end
end

function Lanterns.step()
	Lanterns.place()
	Lanterns.hatch()
end

local View = { hideOthers = nil, hideOwn = nil, weather = nil, hidden = false }

function View.castGui()
	local fishing = Automation.fishing()
	if not fishing and not View.hidden then
		return
	end
	local gui = player:FindFirstChild("PlayerGui")
	for _, name in ipairs({ "Cast", "CastExit" }) do
		local screen = gui and gui:FindFirstChild(name)
		if screen and screen:IsA("ScreenGui") then
			screen.Enabled = not fishing
		end
	end
	View.hidden = fishing
end

function View.apply(name, value, last)
	if value ~= last then
		Remotes.call("SetSetting", name, value)
	end
	return value
end

function View.sync()
	View.hideOthers = View.apply("HideOthersFish", Settings.on("HideOthersFish"), View.hideOthers)
	View.hideOwn = View.apply("HideOwnFish", Settings.on("HideOwnFish"), View.hideOwn)
	View.weather = View.apply("Weather", not Settings.on("NoWeather"), View.weather)
end

local Utility = { originals = {}, lowApplied = false, lastCap = nil, rejoining = false, renderOff = false, lowConnection = nil }

function Utility.rejoin()
	if Utility.rejoining then
		return
	end
	Utility.rejoining = true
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
	task.spawn(Train.stop)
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
		SubTitle = "Cast For Fish",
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
		farming = window:AddTab({ Title = "Farming", Icon = "layout-dashboard" }),
		shop = window:AddTab({ Title = "Upgrade", Icon = "trending-up" }),
		event = window:AddTab({ Title = "Event", Icon = "snowflake" }),
		rewards = window:AddTab({ Title = "Rewards", Icon = "gift" }),
		utility = window:AddTab({ Title = "Utility", Icon = "wrench" }),
	}
	pcall(function()
		tabs.utility.Btn.LayoutOrder = 1000000
		window._settingsTab.Btn.LayoutOrder = 1000001
	end)
	return tabs
end

function Interface.farming(tab)
	local fishing = tab:AddSection({ Title = "Fishing", Icon = "anchor", Side = "Left" })
	fishing:AddToggle({ Title = "Auto Fish Instant", Flag = "AutoFish", Default = false })
	fishing:AddToggle({ Title = "Use Lucky Cast", Flag = "UseLuckyCast", Default = false })

	local training = tab:AddSection({ Title = "Training", Icon = "activity", Side = "Left" })
	training:AddToggle({ Title = "Auto Train", Flag = "AutoTrain", Default = false })

	local lantern = tab:AddSection({ Title = "Spirit Lantern", Icon = "gift", Side = "Left" })
	lantern:AddToggle({ Title = "Auto Place Spirit Lantern", Flag = "AutoPlaceLantern", Default = false })
	lantern:AddToggle({ Title = "Auto Open Spirit Lantern", Flag = "AutoOpenLantern", Default = false })

	local rebirth = tab:AddSection({ Title = "Rebirth", Icon = "rotate-cw", Side = "Right" })
	rebirth:AddToggle({ Title = "Auto Hunt Rebirth Fish", Flag = "HuntRebirthFish", Default = false })
	rebirth:AddToggle({ Title = "Auto Rebirth", Flag = "AutoRebirth", Default = false })

	local inventory = tab:AddSection({ Title = "Inventory", Icon = "backpack", Side = "Right" })
	inventory:AddToggle({ Title = "Auto Equip Best", Flag = "AutoEquipBest", Default = false })
	inventory:AddToggle({ Title = "Auto Place Fish", Flag = "AutoPlaceFish", Default = false })

	local sell = tab:AddSection({ Title = "Sell", Icon = "banknote", Side = "Right" })
	sell:AddToggle({ Title = "Auto Sell All", Flag = "AutoSellAll", Default = false })
	sell:AddToggle({ Title = "Auto Sell When Bag Full", Flag = "AutoSellFull", Default = false })
	sell:AddToggle({ Title = "Auto Sell", Flag = "AutoSell", Default = false })
	sell:AddDropdown({ Title = "Sell Rarity", Flag = "SellRarity", Values = Fish.rarities(), Default = {}, Multi = true })
end

function Interface.shop(tab)
	local gear = tab:AddSection({ Title = "Shop", Icon = "shopping-bag", Side = "Left" })
	gear:AddToggle({ Title = "Auto Buy Rod", Flag = "AutoBuyRod", Default = false })
	gear:AddToggle({ Title = "Auto Buy Bait", Flag = "AutoBuyBait", Default = false })

	local growth = tab:AddSection({ Title = "Upgrade", Icon = "trending-up", Side = "Right" })
	growth:AddToggle({ Title = "Auto Upgrade Capacity", Flag = "AutoUpgradeCapacity", Default = false })
	growth:AddToggle({ Title = "Auto Upgrade Dumbbell", Flag = "AutoBuyDumbbell", Default = false })
end

function Interface.event(tab)
	local cargo = tab:AddSection({ Title = "Christmas Cargo", Icon = "snowflake", Side = "Left" })
	cargo:AddToggle({ Title = "Auto Buy Cargo Items", Flag = "AutoBuyBoost", Default = false })
	cargo:AddDropdown({ Title = "Cargo Items", Flag = "BoostItems", Values = Cargo.boostNames(), Default = {}, Multi = true })
	cargo:AddToggle({ Title = "Auto Claim Cargo", Flag = "AutoClaimCargo", Default = false })

	local fuse = tab:AddSection({ Title = "Fuse", Icon = "flask-conical", Side = "Right" })
	fuse:AddToggle({ Title = "Auto Buy Fuse Potions", Flag = "AutoBuyPotion", Default = false })
	fuse:AddToggle({ Title = "Auto Fuse Best Fish", Flag = "AutoFuse", Default = false })
	fuse:AddDropdown({
		Title = "Potions Per Fuse",
		Flag = "PotionsPerFuse",
		Values = { "1 Potion (25%)", "2 Potions (50%)", "3 Potions (75%)", "4 Potions (100%)" },
		Default = "4 Potions (100%)",
		Multi = false,
	})
end

function Interface.rewards(tab)
	local claims = tab:AddSection({ Title = "Claim", Icon = "gift", Side = "Left" })
	claims:AddToggle({ Title = "Auto Claim Mission", Flag = "AutoClaimMission", Default = false })
	claims:AddToggle({ Title = "Auto Claim Index", Flag = "AutoClaimIndex", Default = false })
	claims:AddToggle({ Title = "Auto Claim Gift", Flag = "AutoClaimGift", Default = false })
	claims:AddToggle({ Title = "Auto Claim Daily", Flag = "AutoClaimDaily", Default = false })
	claims:AddToggle({ Title = "Auto Claim Free Fish", Flag = "AutoClaimFreeFish", Default = false })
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
	performance:AddToggle({ Title = "Hide Others Fish", Flag = "HideOthersFish" })
	performance:AddToggle({ Title = "Hide Own Fish", Flag = "HideOwnFish" })
	performance:AddToggle({ Title = "Disable Weather", Flag = "NoWeather" })
	performance:AddSlider({ Title = "FPS Cap", Flag = "FpsCap", Min = 0, Max = 240, Default = 0, Increment = 5 })
end

local tabs = Interface.build()
Interface.farming(tabs.farming)
Interface.shop(tabs.shop)
Interface.event(tabs.event)
Interface.rewards(tabs.rewards)
Interface.utility(tabs.utility)

local trainState = Remotes.folder:FindFirstChild("TrainState")
if trainState then
	Lifecycle.track(trainState.OnClientEvent:Connect(Train.onState))
end

local trainBonus = Remotes.folder:FindFirstChild("TrainBonus")
if trainBonus then
	Lifecycle.track(trainBonus.OnClientEvent:Connect(Train.onBonus))
end

Util.loop(0, Automation.step)
Util.loop(0.1, Inventory.step)
Util.loop(0.1, Shop.rods)
Util.loop(0.1, Shop.baits)
Util.loop(0.1, Shop.dumbbell)
Util.loop(0.1, Shop.capacity)
Util.loop(0.2, Shop.rebirth)
Util.loop(0.1, Rewards.step)
Util.loop(1, View.sync)
Util.loop(0.1, View.castGui)
Util.loop(0.2, Hunt.apply)
Util.loop(0.1, Inventory.sellFull)
Util.loop(0.1, Cargo.step)
Util.loop(0.1, Lanterns.step)
Lifecycle.track(player.Idled:Connect(Utility.antiAfk))
Utility.watchErrors()
Util.loop(0.5, Utility.sync)

MX:LoadAutoConfig()
