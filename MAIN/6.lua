local env = getgenv()
if env.ThrowFoodHub and env.ThrowFoodHub.Unload then
	pcall(env.ThrowFoodHub.Unload)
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
	env.ThrowFoodHub = nil
end

env.ThrowFoodHub = { Unload = Lifecycle.unload }

local Setup = {}

function Setup.isThisGame()
	local waited = 0
	while waited < 25 do
		local remotes = ReplicatedStorage:FindFirstChild("Remotes")
		if remotes and remotes:FindFirstChild("Throw_Start") then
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

function Remotes.ask(name, ...)
	local remote = Remotes.folder:FindFirstChild(name)
	if not remote then
		return nil
	end
	local ok, result = pcall(remote.InvokeServer, remote, ...)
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
	snowGlobe = Util.require(ReplicatedStorage, "Shared.SnowGlobe"),
	data = Util.require(scripts, "Client.Controllers.DataController"),
	indexController = Util.require(scripts, "Client.Controllers.IndexRewardsController"),
	advent = Util.require(ReplicatedStorage, "Shared.Advent"),
	foods = Util.require(ReplicatedStorage, "Config.FoodsConfig"),
	stands = Util.require(ReplicatedStorage, "Config.StandsConfig"),
	fence = Util.require(ReplicatedStorage, "Config.FenceConfig"),
	economy = Util.require(ReplicatedStorage, "Config.AnimalEconomy"),
	balance = Util.require(ReplicatedStorage, "Shared.BalanceCurve"),
	indexConfig = Util.require(ReplicatedStorage, "Config.IndexRewardsConfig"),
}

local Player = {}

function Player.price(entry)
	if Game.balance and Game.balance.GetItemPrice then
		local ok, price = pcall(Game.balance.GetItemPrice, player, entry)
		if ok and type(price) == "number" then
			return price
		end
	end
	return entry.Price
end

local Data = {}

function Data.get(key)
	if not Game.data then
		return nil
	end
	local ok, value = pcall(Game.data.Get, Game.data, key)
	return ok and value or nil
end

function Data.path(path)
	if not Game.data then
		return nil
	end
	local ok, value = pcall(Game.data.GetPath, Game.data, path)
	return ok and value or nil
end

function Data.money()
	local value = Data.get("Money")
	return type(value) == "number" and value or 0
end

local RARITIES = {
	"Common", "Uncommon", "Rare", "Epic", "Legendary", "Mythic", "Secret", "Divine",
	"Celestial", "Eternal", "Cosmic", "Supreme", "Sovereign", "Astral", "Godly",
}
local TASK_KEYS = { "Throw", "PullUps", "Mutated", "Perfect", "Fuse" }
local DAILY_KEYS = { "Throw", "PullUps", "Fuse", "All" }
local THROW_SPOT = Vector3.new(0, 5, -39)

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

local Throw = { flying = false }

function Throw.moveToSpot()
	local root = Travel.root()
	if not root or (root.Position - THROW_SPOT).Magnitude < 8 then
		return
	end
	player.Character:MoveTo(THROW_SPOT)
	task.wait(0.2)
end

function Throw.step()
	Throw.flying = true
	Throw.moveToSpot()
	local started = Remotes.ask("Throw_Start")
	if started and started.Ok then
		Remotes.fire("Throw_MeterStarted")
		task.wait()
		Remotes.ask("Throw_Resolve", 1)
		Remotes.ask("Throw_Complete")
	else
		task.wait(0.2)
	end
	Throw.flying = false
end

local Train = { active = false }

function Train.training()
	return player:GetAttribute("Training") == true
end

function Train.goToStand()
	local stand = Util.find(workspace, "Plots." .. tostring(player:GetAttribute("PlotIndex")) .. ".Server.PullUpStand")
	local root = Travel.root()
	if stand and root and (root.Position - stand:GetPivot().Position).Magnitude > 12 then
		player.Character:MoveTo(stand:GetPivot().Position)
		task.wait(0.2)
	end
end

function Train.step()
	if not Train.training() then
		Train.goToStand()
		Remotes.ask("Training_Start")
	end
	Train.active = true
	task.wait(0.2)
end

function Train.stop()
	if Train.active then
		Train.active = false
		Remotes.ask("Training_Stop")
	end
end

function Train.dismiss()
	local gui = player:FindFirstChild("PlayerGui")
	local layer = gui and gui:FindFirstChild("TapBonusLayer", true)
	if not layer then
		return
	end
	for _, item in ipairs(layer:GetDescendants()) do
		if item:IsA("GuiButton") and firesignal then
			pcall(firesignal, item.MouseButton1Click)
			pcall(firesignal, item.Activated)
		end
	end
end

function Train.tapBonus(id)
	if not (Settings.on("AutoTrain") and type(id) == "number") then
		return
	end
	task.spawn(function()
		for _ = 1, 4 do
			local result = Remotes.ask("Training_TapBonus", id)
			if result and result.Ok then
				break
			end
			task.wait(0.1)
		end
		Train.dismiss()
	end)
end

local Automation = {}

function Automation.step()
	if Travel.away then
		task.wait(0.2)
		return
	end
	if Settings.on("AutoTrain") then
		Train.step()
		return
	end
	Train.stop()
	if Settings.on("AutoThrow") then
		Throw.step()
	else
		task.wait(0.5)
	end
end

local Sell = {}

function Sell.rarity(entry)
	local info = Game.economy and Game.economy.Get(entry.ModelName)
	return info and info.Rarity or nil
end

function Sell.candidates(everything)
	local animals = Data.get("Animals")
	local ids = {}
	if type(animals) ~= "table" then
		return ids
	end
	local wanted = Settings.selected("SellRarity")
	local limited = not everything and next(wanted) ~= nil
	local keepMutated = not everything and Settings.on("KeepMutated")
	for id, entry in pairs(animals) do
		if type(entry) == "table" and not entry.Placed and not entry.Favorite then
			local rarityOk = not limited or wanted[Sell.rarity(entry)] == true
			local mutatedOk = not (keepMutated and entry.Mutation ~= nil)
			if rarityOk and mutatedOk then
				table.insert(ids, id)
			end
		end
	end
	return ids
end

function Sell.run()
	if Settings.on("AutoSellAll") then
		if #Sell.candidates(true) > 0 then
			Remotes.ask("Plot_SellAll")
		end
		return
	end
	if not Settings.on("AutoSell") then
		return
	end
	local ids = Sell.candidates()
	if #ids == 0 then
		return
	end
	if next(Settings.selected("SellRarity")) == nil and not Settings.on("KeepMutated") then
		Remotes.ask("Plot_SellAll")
		return
	end
	for _, id in ipairs(ids) do
		if not (Lifecycle.alive and Settings.on("AutoSell")) then
			return
		end
		Remotes.ask("Plot_SellAnimal", id)
	end
end

local Pets = { known = nil, fence = nil, pending = false }

function Pets.equipBest()
	if not Settings.on("AutoEquipBest") then
		Pets.known = nil
		return
	end
	local animals = Data.get("Animals")
	if type(animals) ~= "table" then
		return
	end
	local fence = Data.get("FenceLevel")
	if Pets.known == nil then
		Pets.known = {}
		Pets.pending = true
	end
	for id in pairs(animals) do
		if not Pets.known[id] then
			Pets.known[id] = true
			Pets.pending = true
		end
	end
	if fence ~= Pets.fence then
		Pets.fence = fence
		Pets.pending = true
	end
	if Pets.pending then
		local result = Remotes.ask("Plot_EquipBest")
		if result and result.Ok then
			Pets.pending = false
		end
	end
end

local Upgrades = { lastBase = 0 }

function Upgrades.food()
	local foods = Game.foods
	if not (Settings.on("AutoBuyFood") and foods) then
		return
	end
	local total = foods.Count()
	local ownedPosition = 0
	for position = 1, total do
		local entry = foods.Get(position)
		if entry and Data.path("OwnedFoods." .. entry.Index) == true then
			ownedPosition = position
		end
	end
	local balance = Data.money()
	for position = total, ownedPosition + 1, -1 do
		local entry = foods.Get(position)
		local price = entry and Player.price(entry)
		if price and price > 0 and price <= balance then
			local result = Remotes.ask("Shop_Buy", entry.Index)
			if result and result.Ok then
				ownedPosition = position
			end
			break
		end
	end
	local best = ownedPosition > 0 and foods.Get(ownedPosition)
	if best and Data.get("EquippedFood") ~= best.Index then
		Remotes.ask("Shop_Equip", best.Index)
	end
end

function Upgrades.base()
	if not Settings.on("AutoUpgradeBase") then
		return
	end
	local upgrades = Game.fence and Game.fence.Upgrades
	local entry = upgrades and upgrades[(Data.get("FenceLevel") or 0) + 1]
	if entry and entry.Price then
		if Player.price(entry) > Data.money() then
			return
		end
	elseif os.clock() - Upgrades.lastBase < 5 then
		return
	end
	Upgrades.lastBase = os.clock()
	Remotes.ask("Plot_UpgradeFence")
end

function Upgrades.pullUp()
	if not (Settings.on("AutoUpgradePullUp") and Game.stands) then
		return
	end
	local entry = Game.stands.Get((Data.get("Stand") or 0) + 1)
	if not entry or Player.price(entry) > Data.money() then
		return
	end
	Remotes.ask("Stand_Upgrade")
end

local Rewards = { lastPlaytime = 0 }

function Rewards.decode(name)
	local gui = Util.find(player, "PlayerGui.ChristmasPass")
	local raw = gui and gui:GetAttribute(name)
	if type(raw) ~= "string" or raw == "" then
		return nil
	end
	local ok, value = pcall(HttpService.JSONDecode, HttpService, raw)
	return ok and type(value) == "table" and value or nil
end

function Rewards.reached(entry)
	return type(entry) == "table" and not entry.claimed and type(entry.prog) == "number" and type(entry.goal) == "number" and entry.prog >= entry.goal
end

function Rewards.claimList(action, list, keys)
	for index, entry in ipairs(list or {}) do
		local key = keys[index]
		if key and Rewards.reached(entry) then
			for _ = 1, 5 do
				local result = Remotes.ask("ChristmasPass_Action", action, key)
				if not (result and result.Ok) then
					break
				end
			end
		end
	end
end

function Rewards.playtimeReady()
	local gui = Util.find(player, "PlayerGui.ChristmasPass")
	local list = Rewards.decode("Rewards")
	local seconds = gui and gui:GetAttribute("PlaytimeSeconds")
	local claimed = gui and gui:GetAttribute("FreeClaimed")
	if not (list and type(seconds) == "number" and type(claimed) == "string") then
		return false
	end
	for index, reward in ipairs(list) do
		if type(reward.t) == "number" and seconds >= reward.t * 60 and string.sub(claimed, index, index) == "0" then
			return true
		end
	end
	return false
end

function Rewards.tasks()
	if not Settings.on("AutoClaimTask") then
		return
	end
	Rewards.claimList("ClaimTask", Rewards.decode("Tasks"), TASK_KEYS)
	local daily = Rewards.decode("Daily")
	Rewards.claimList("ClaimDaily", daily, DAILY_KEYS)
	local gui = Util.find(player, "PlayerGui.ChristmasPass")
	if daily and #daily > 0 and gui and gui:GetAttribute("DailyBonusClaimed") == false then
		local all = true
		for _, entry in ipairs(daily) do
			all = all and entry.claimed == true
		end
		if all then
			Remotes.ask("ChristmasPass_Action", "ClaimDaily", "All")
		end
	end
	local weekly = Rewards.decode("Weekly")
	if Rewards.reached(weekly) then
		Remotes.ask("ChristmasPass_Action", "ClaimWeekly")
	end
end

function Rewards.advent()
	if not Game.advent then
		return
	end
	local day = Game.advent.Today()
	local state = Data.get("Advent")
	if Game.advent.CanClaim(type(state) == "table" and state or {}, day) then
		Remotes.ask("Advent_Action", "Claim", day)
	end
end

function Rewards.index()
	local config = Game.indexConfig
	if not (Game.indexController and config and type(config.Collections) == "table") then
		return
	end
	for _, collection in pairs(config.Collections) do
		local ok, state = pcall(Game.indexController.State, collection.Key)
		if ok and state == "Claim" then
			Remotes.ask("IndexRewards_Claim", collection.Key)
		end
	end
end

function Rewards.events()
	if not Settings.on("AutoClaimEvent") then
		return
	end
	Rewards.advent()
	Rewards.index()
	if Rewards.playtimeReady() then
		Remotes.ask("ChristmasPass_Action", "ClaimAllPlaytime")
	end
	if os.clock() - Rewards.lastPlaytime >= 30 then
		Rewards.lastPlaytime = os.clock()
		Remotes.ask("Offline_Claim")
		Remotes.ask("Shop_ClaimFree")
	end
end

local SnowGlobe = { lastTry = 0 }

function SnowGlobe.state()
	local data = Data.get("SnowGlobe")
	return type(data) == "table" and data or {}
end

function SnowGlobe.filled(data)
	local total = 0
	local slots = type(data.Slots) == "table" and data.Slots or {}
	for index = 1, 3 do
		local slot = slots["S" .. index]
		if type(slot) == "table" and slot.Id then
			total = total + 1
		end
	end
	return total
end

function SnowGlobe.fillable(data)
	local shared = Game.snowGlobe
	local animals = Data.get("Animals")
	if not (shared and type(animals) == "table") then
		return 0
	end
	local slots = type(data.Slots) == "table" and data.Slots or {}
	local byIndex = {}
	for index = 1, 3 do
		byIndex[index] = slots["S" .. index]
	end
	local ok, board = pcall(shared.BoardFor, data)
	if not (ok and type(board) == "table" and type(board.Posters) == "table") then
		return 0
	end
	local planned, map = pcall(shared.AutoFill, board.Posters, byIndex, animals)
	return planned and type(map) == "table" and Util.count(map) or 0
end

function SnowGlobe.fusion(data)
	local shared = Game.snowGlobe
	if not shared then
		return nil
	end
	local ok, info = pcall(shared.Fusion, data)
	return ok and info or nil
end

function SnowGlobe.wait(condition, timeout)
	local waited = 0
	while waited < timeout do
		if condition() then
			return true
		end
		waited = waited + task.wait(0.05)
	end
	return condition()
end

function SnowGlobe.position()
	local stand = workspace:FindFirstChild("SnowGlobeStand")
	local pad = stand and stand:FindFirstChild("ZonePad")
	if pad and pad:IsA("BasePart") then
		return pad.Position + Vector3.new(0, 4, 0)
	end
	return Vector3.new(-48, 8, -35)
end

function SnowGlobe.attempt(action, ...)
	for _ = 1, 6 do
		local result = Remotes.ask("SnowGlobe_Action", action, ...)
		if result and result.Ok then
			return true
		end
		if not (result and result.Reason == "TooFast") then
			return false
		end
		task.wait(0.5)
	end
	return false
end

function SnowGlobe.fill()
	for _ = 1, 4 do
		if SnowGlobe.filled(SnowGlobe.state()) >= 3 then
			return true
		end
		SnowGlobe.attempt("AutoFill", "Wanted")
		SnowGlobe.wait(function()
			return SnowGlobe.filled(SnowGlobe.state()) >= 3
		end, 1.5)
	end
	return SnowGlobe.filled(SnowGlobe.state()) >= 3
end

function SnowGlobe.work(ready)
	if ready then
		SnowGlobe.attempt("Reveal")
		SnowGlobe.wait(function()
			return SnowGlobe.fusion(SnowGlobe.state()) == nil
		end, 2)
	end
	local data = SnowGlobe.state()
	if SnowGlobe.fusion(data) then
		return
	end
	if SnowGlobe.filled(data) + SnowGlobe.fillable(data) < 3 then
		return
	end
	if SnowGlobe.fill() then
		SnowGlobe.attempt("Fuse", "Wanted")
	end
end

function SnowGlobe.step()
	if not (Settings.on("AutoFuse") and Game.snowGlobe) then
		return
	end
	if os.clock() - SnowGlobe.lastTry < 3 then
		return
	end
	local data = SnowGlobe.state()
	local fusion = SnowGlobe.fusion(data)
	local ready = fusion ~= nil and fusion.Ready == true
	if fusion and not ready then
		return
	end
	if not fusion and SnowGlobe.filled(data) + SnowGlobe.fillable(data) < 3 then
		return
	end
	for _ = 1, 30 do
		if not Throw.flying then
			break
		end
		task.wait(0.1)
	end
	SnowGlobe.lastTry = os.clock()
	Travel.visit(SnowGlobe.position(), function()
		SnowGlobe.work(ready)
	end)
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

local Interface = { pawIcon = "bone" }

function Interface.resolveIcons()
	pcall(function()
		local image = MX:ResolveImage("https://raw.githubusercontent.com/latte-soft/lucide-roblox/master/icons/compiled/48px/paw-print.png")
		if image then
			Interface.pawIcon = image
		end
	end)
end

function Interface.build()
	local window = MX:CreateWindow({
		Title = "MX HUB",
		SubTitle = "Throw Food For Animals",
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
		utility = window:AddTab({ Title = "Utility", Icon = "wrench" }),
	}
	pcall(function()
		tabs.utility.Btn.LayoutOrder = 1000000
		window._settingsTab.Btn.LayoutOrder = 1000001
	end)
	return tabs
end

function Interface.farming(tab)
	local throw = tab:AddSection({ Title = "Throw & Train", Icon = "flame", Side = "Left" })
	throw:AddToggle({ Title = "Auto Throw", Flag = "AutoThrow", Default = false })
	throw:AddToggle({ Title = "Auto Train", Flag = "AutoTrain", Default = false })

	local pets = tab:AddSection({ Title = "Pets", Icon = Interface.pawIcon, Side = "Left" })
	pets:AddToggle({ Title = "Auto Equip Best", Flag = "AutoEquipBest", Default = false })

	local sell = tab:AddSection({ Title = "Sell", Icon = "banknote", Side = "Left" })
	sell:AddToggle({ Title = "Auto Sell All", Flag = "AutoSellAll", Default = false })
	sell:AddToggle({ Title = "Auto Sell", Flag = "AutoSell", Default = false })
	sell:AddToggle({ Title = "Keep Mutated", Flag = "KeepMutated", Default = true })
	sell:AddDropdown({ Title = "Sell Rarity", Flag = "SellRarity", Values = RARITIES, Default = {}, Multi = true })

	local upgrade = tab:AddSection({ Title = "Upgrade", Icon = "trending-up", Side = "Right" })
	upgrade:AddToggle({ Title = "Auto Buy Food", Flag = "AutoBuyFood", Default = false })
	upgrade:AddToggle({ Title = "Auto Upgrade Base", Flag = "AutoUpgradeBase", Default = false })
	upgrade:AddToggle({ Title = "Auto Upgrade Pull Up", Flag = "AutoUpgradePullUp", Default = false })

	local rewards = tab:AddSection({ Title = "Christmas Pass", Icon = "gift", Side = "Right" })
	rewards:AddToggle({ Title = "Auto Claim Task", Flag = "AutoClaimTask", Default = false })
	rewards:AddToggle({ Title = "Auto Claim Event", Flag = "AutoClaimEvent", Default = false })

	local globe = tab:AddSection({ Title = "Snow Globe", Icon = "package", Side = "Right" })
	globe:AddToggle({ Title = "Auto Fill Wanted & Fuse", Flag = "AutoFuse", Default = false })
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

Interface.resolveIcons()
local tabs = Interface.build()
Interface.farming(tabs.farming)
Interface.utility(tabs.utility)

local bonus = Remotes.folder:FindFirstChild("Training_Bonus")
if bonus then
	Lifecycle.track(bonus.OnClientEvent:Connect(Train.tapBonus))
end

Util.loop(0, Automation.step)
Util.loop(0.25, Sell.run)
Util.loop(0.2, Pets.equipBest)
Util.loop(0.25, Upgrades.food)
Util.loop(0.25, Upgrades.base)
Util.loop(0.25, Upgrades.pullUp)
Util.loop(0.5, Rewards.tasks)
Util.loop(1, Rewards.events)
Util.loop(0.5, SnowGlobe.step)
Lifecycle.track(player.Idled:Connect(Utility.antiAfk))
Utility.watchErrors()
Util.loop(0.5, Utility.sync)

MX:LoadAutoConfig()
