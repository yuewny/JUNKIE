local env = getgenv()
if env.SeedHub and env.SeedHub.Unload then
	pcall(env.SeedHub.Unload)
end

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local VirtualUser = game:GetService("VirtualUser")
local HttpService = game:GetService("HttpService")
local TeleportService = game:GetService("TeleportService")
local GuiService = game:GetService("GuiService")
local Lighting = game:GetService("Lighting")
local RunService = game:GetService("RunService")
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
	env.SeedHub = nil
end

env.SeedHub = { Unload = Lifecycle.unload }

local Setup = {}

function Setup.isThisGame()
	local waited = 0
	while waited < 25 do
		local remotes = ReplicatedStorage:FindFirstChild("Remotes")
		if remotes and remotes:FindFirstChild("Request") and remotes:FindFirstChild("Throw") and remotes:FindFirstChild("Aim") and remotes:FindFirstChild("Collect") then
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

function Util.waitFor(check, seconds, abort)
	local waited = 0
	while Lifecycle.alive and waited < seconds do
		if abort and abort() then
			return false
		end
		if check() then
			return true
		end
		waited = waited + (task.wait(0.03) or 0.03)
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

local Status = { label = nil, last = nil }

function Status.set(text)
	if Status.label and Status.last ~= text then
		Status.last = text
		pcall(function()
			Status.label:Set("Status: " .. text)
		end)
	end
end

local Remotes = {
	request = Util.find(ReplicatedStorage, "Remotes.Request"),
	aim = Util.find(ReplicatedStorage, "Remotes.Aim"),
	here = Util.find(ReplicatedStorage, "Remotes.Here"),
	throw = Util.find(ReplicatedStorage, "Remotes.Throw"),
	collect = Util.find(ReplicatedStorage, "Remotes.Collect"),
}

function Remotes.ask(name, payload)
	local ok, success, message = pcall(function()
		return Remotes.request:InvokeServer(name, payload)
	end)
	if ok then
		return success, message
	end
	return false, nil
end

function Remotes.fire(remote)
	if remote then
		pcall(function()
			remote:FireServer()
		end)
	end
end

local Game = {
	balance = Util.require(ReplicatedStorage, "Balance"),
	state = Util.require(player:WaitForChild("PlayerScripts"), "ClientState"),
}

local Player = {}

function Player.root()
	local character = player.Character
	return character and character:FindFirstChild("HumanoidRootPart")
end

function Player.moveTo(position)
	local root = Player.root()
	if not root then
		return false
	end
	root.AssemblyLinearVelocity = Vector3.zero
	root.CFrame = CFrame.new(position)
	return true
end

function Player.training()
	local character = player.Character
	return character ~= nil and character:GetAttribute("Training") == true
end

function Player.money()
	return tonumber(player:GetAttribute("Money")) or 0
end

local Gui = {}

function Gui.press(signal)
	if firesignal then
		return pcall(firesignal, signal)
	end
	if getconnections then
		for _, connection in ipairs(getconnections(signal)) do
			pcall(function()
				connection:Fire()
			end)
		end
		return true
	end
	return false
end

function Gui.playerGui()
	return player:FindFirstChild("PlayerGui")
end

local Input = { events = nil, order = { "primary", "swapped", "button", "key" } }

function Input.find()
	if Input.events then
		return Input.events
	end
	local reader = debug.getupvalues or getupvalues
	if not (getconnections and reader) then
		return nil
	end
	local ok, list = pcall(getconnections, UserInputService.InputBegan)
	for _, connection in ipairs(ok and list or {}) do
		local found, upvalues = pcall(reader, connection.Function)
		if found and type(upvalues) == "table" then
			local indexes = {}
			for index in pairs(upvalues) do
				table.insert(indexes, index)
			end
			table.sort(indexes)
			local events, mine = {}, false
			for _, index in ipairs(indexes) do
				local value = upvalues[index]
				if typeof(value) == "Instance" and value:IsA("BindableEvent") then
					table.insert(events, value)
				end
				mine = mine or value == player
			end
			if mine and #events == 2 then
				Input.events = events
				return events
			end
		end
	end
	return nil
end

function Input.button()
	local gui = Gui.playerGui()
	for _, item in ipairs(gui and gui:GetDescendants() or {}) do
		if item.Name == "Encore" and item:IsA("GuiButton") and item.Visible then
			return item
		end
	end
	return nil
end

function Input.attempt(name, kind)
	local events = Input.find()
	if name == "primary" or name == "swapped" then
		if not events then
			return false
		end
		local target = events[(kind == "again") == (name == "primary") and 1 or 2]
		return pcall(function()
			if kind == "again" then
				target:Fire("again")
			else
				target:Fire()
			end
		end)
	end
	if name == "button" then
		local button = kind == "again" and Input.button()
		return button ~= nil and button ~= false and Gui.press(button.Activated)
	end
	if GuiService.MenuIsOpen then
		return false
	end
	local ok, manager = pcall(game.GetService, game, "VirtualInputManager")
	return ok and pcall(function()
		manager:SendKeyEvent(true, Enum.KeyCode.Space, false, game)
		manager:SendKeyEvent(false, Enum.KeyCode.Space, false, game)
	end)
end

function Input.confirm(kind, done)
	for position, name in ipairs(Input.order) do
		if Input.attempt(name, kind) and Util.waitFor(done, 0.15) then
			table.remove(Input.order, position)
			table.insert(Input.order, 1, name)
			return true
		end
	end
	return false
end

local Throw = { lead = 0.02, cycle = 1.5 }

function Throw.state()
	local gui = Gui.playerGui()
	local screen = gui and gui:FindFirstChild("ThrowFX")
	return screen and screen:GetAttribute("State") or nil
end

function Throw.read()
	local gui = Gui.playerGui()
	local cursor = gui and Util.find(gui, "HudLancer.Jauge.Capsule.Curseur")
	if not cursor then
		return 0, false
	end
	local bonus = cursor:FindFirstChild("Bonus")
	return (317 - cursor.Position.Y.Offset) / 304, bonus ~= nil and bonus.Text == "+20"
end

function Throw.strip()
	return Util.find(workspace, "Map.Canyon.LaunchStrip")
end

function Throw.onStrip()
	local root = Player.root()
	local strip = Throw.strip()
	if not (root and strip) then
		return false
	end
	local offset = strip.CFrame:PointToObjectSpace(root.Position)
	local half = strip.Size / 2
	return math.abs(offset.X) < half.X - 2 and math.abs(offset.Z) < half.Z and offset.Y > -1 and offset.Y < 7
end

function Throw.goToStrip()
	local strip = Throw.strip()
	if not strip then
		return false
	end
	return Player.moveTo(strip.Position + Vector3.new(0, strip.Size.Y / 2 + 3, 0))
end

function Throw.active()
	return Lifecycle.alive and Settings.on("AutoThrow")
end

function Throw.peakIn(value)
	local phase = math.acos(math.clamp(1 - 2 * value, -1, 1))
	return (math.pi - phase) * Throw.cycle / (2 * math.pi)
end

function Throw.release()
	if not Input.confirm("throw", function()
		return Throw.state() ~= "aiming"
	end) then
		task.wait(0.3)
	end
end

function Throw.aim()
	Status.set("Waiting for the peak")
	local started = os.clock()
	local armed = false
	local last = nil
	while Throw.active() and Throw.state() == "aiming" do
		local value, perfect = Throw.read()
		local rising = last ~= nil and value > last
		last = value
		armed = armed or value < 0.6 or os.clock() - started > 1.6
		if armed and perfect then
			if value >= 0.995 then
				Throw.release()
				return
			end
			if rising then
				local due = os.clock() + Throw.peakIn(value) - Throw.lead
				while Throw.active() and Throw.state() == "aiming" and os.clock() < due do
					RunService.Heartbeat:Wait()
				end
				Throw.release()
				return
			end
		end
		RunService.Heartbeat:Wait()
	end
end

function Throw.result()
	Status.set("Throwing again")
	if not Input.confirm("again", function()
		return Throw.state() ~= "result"
	end) then
		task.wait(0.3)
	end
end

function Throw.idle()
	if not Throw.onStrip() then
		Status.set("Going to the launch strip")
		Throw.goToStrip()
	end
	Status.set("Starting a throw")
	Util.waitFor(function()
		return Throw.state() ~= "idle"
	end, 3, function()
		return not Throw.active()
	end)
end

function Throw.step()
	local state = Throw.state()
	if state == "aiming" then
		Throw.aim()
	elseif state == "result" then
		Throw.result()
	elseif state == "idle" or state == nil then
		Throw.idle()
	else
		Status.set("Throwing")
		RunService.Heartbeat:Wait()
	end
end

local Train = { started = false }

function Train.prompt()
	local plot = Game.state and Game.state.MyPlot and Game.state.MyPlot()
	return plot and Util.find(plot, "BarStation.Bar.TrainSpot.TrainPrompt")
end

function Train.position(prompt)
	local spot = prompt and prompt.Parent
	if not spot then
		return nil
	end
	if spot:IsA("Attachment") then
		return spot.WorldPosition
	end
	if spot:IsA("BasePart") then
		return spot.Position
	end
	return spot:IsA("Model") and spot:GetPivot().Position or nil
end

function Train.trigger(prompt)
	if fireproximityprompt then
		pcall(fireproximityprompt, prompt)
		if Util.waitFor(Player.training, 1) then
			return
		end
	end
	pcall(function()
		prompt:InputHoldBegin()
		task.wait(0.1)
		prompt:InputHoldEnd()
	end)
end

function Train.leave()
	if Player.training() then
		Remotes.ask("StopTrain")
		Util.waitFor(function()
			return not Player.training()
		end, 2)
	end
	Train.started = false
end

function Train.begin()
	local prompt = Train.prompt()
	local position = Train.position(prompt)
	if not position then
		Status.set("Bar not found")
		return
	end
	Status.set("Teleporting to the bar")
	Player.moveTo(position + Vector3.new(0, 3, 0))
	task.wait(0.1)
	Train.trigger(prompt)
	Train.started = Util.waitFor(Player.training, 3)
end

function Train.step()
	if Player.training() then
		Status.set("Training")
		Train.started = true
		return
	end
	Train.begin()
end

function Train.watch(gui)
	Lifecycle.track(gui.DescendantAdded:Connect(function(item)
		if not (item:IsA("ImageButton") and item.Name == "XPOffer" and Settings.on("AutoTrain")) then
			return
		end
		task.delay(0.2, function()
			if item.Parent and Settings.on("AutoTrain") then
				Gui.press(item.Activated)
			end
		end)
	end))
end

function Train.listen()
	task.spawn(function()
		local gui = player:WaitForChild("PlayerGui", 15)
		if gui then
			Train.watch(gui)
		end
	end)
end

local Plants = {}

function Plants.rarities()
	local names = {}
	local list = Game.balance and Game.balance.Rarities
	for index, name in ipairs(type(list) == "table" and list or {}) do
		names[index] = type(name) == "table" and name.name or name
	end
	if #names == 0 then
		names = { "Common", "Uncommon", "Rare", "Epic", "Legendary", "Mythic", "Divine", "Cosmic", "Celestial", "Secret", "Eternal", "Infinity" }
	end
	return names
end

function Plants.chosen()
	local selected = Settings.get("SellRarities", {})
	local set = {}
	if type(selected) ~= "table" then
		return set
	end
	for index, label in ipairs(Plants.rarities()) do
		if table.find(selected, label) ~= nil or selected[label] == true then
			set[index] = true
		end
	end
	return set
end

function Plants.stored(filter)
	local ids = {}
	local plants = Game.state and Game.state.plants
	for _, plant in ipairs(type(plants) == "table" and plants or {}) do
		if not plant.placed and (not filter or filter[plant.rarity]) then
			table.insert(ids, plant.id)
		end
	end
	return ids
end

function Plants.sellIds(ids)
	for first = 1, #ids, 100 do
		local chunk = table.move(ids, first, math.min(first + 99, #ids), 1, {})
		Remotes.ask("SellMany", { ids = chunk })
	end
end

function Plants.improvable()
	local plants = Game.state and Game.state.plants
	local capacity = tonumber(Game.state and Game.state.capacity) or 0
	local placed, lowest, best = 0, math.huge, 0
	for _, plant in ipairs(type(plants) == "table" and plants or {}) do
		local rarity = tonumber(plant.rarity) or 0
		if plant.placed then
			placed = placed + 1
			lowest = math.min(lowest, rarity)
		else
			best = math.max(best, rarity)
		end
	end
	return best > 0 and (placed < capacity or best > lowest)
end

function Plants.place()
	if Settings.on("AutoPlace") and Plants.improvable() then
		Remotes.ask("PlaceBest")
	end
end

function Plants.sell()
	if Settings.on("SellAll") then
		if #Plants.stored() > 0 then
			Remotes.ask("SellStored", { rare = true })
		end
	elseif Settings.on("SellByRarity") then
		local ids = Plants.stored(Plants.chosen())
		if #ids > 0 then
			Plants.sellIds(ids)
		end
	end
end

function Plants.step()
	Plants.place()
	Plants.sell()
end

local Seeds = {}

function Seeds.owned(index)
	local owned = Game.state and Game.state.seeds
	return type(owned) == "table" and table.find(owned, index) ~= nil
end

function Seeds.step()
	local list = Game.balance and Game.balance.Seeds
	if type(list) ~= "table" then
		return
	end
	for index, seed in ipairs(list) do
		if not Seeds.owned(index) and not seed.robux then
			if Player.money() >= (seed.price or math.huge) then
				if Remotes.ask("BuySeed", { i = index }) then
					Remotes.ask("EquipSeed", { i = index })
				end
			end
			return
		end
	end
end

local Potions = { usedAt = {} }

Potions.groups = {
	["Strength x2 Potion"] = { "Train" },
	["Luck x2 Potion"] = { "Luck2" },
	["Luck x5 Potion"] = { "Luck5" },
	["Money x2 Potion"] = { "Money" },
	["Lucky Throw Potion"] = { "Lucky", "Lucky10" },
}

Potions.labels = { "Strength x2 Potion", "Luck x2 Potion", "Luck x5 Potion", "Money x2 Potion", "Lucky Throw Potion" }

function Potions.items()
	local raw = player:GetAttribute("Items")
	local ok, items = pcall(HttpService.JSONDecode, HttpService, type(raw) == "string" and raw or "{}")
	return ok and type(items) == "table" and items or {}
end

function Potions.wanted(kind)
	local selected = Settings.get("PotionKinds", {})
	if type(selected) ~= "table" then
		return false
	end
	for _, label in ipairs(Potions.labels) do
		if table.find(selected, label) ~= nil or selected[label] == true then
			if table.find(Potions.groups[label], kind) ~= nil then
				return true
			end
		end
	end
	return false
end

function Potions.boostActive(kind)
	local value = tonumber(player:GetAttribute("Boost_" .. kind)) or 0
	if value > 1e9 then
		return value > workspace:GetServerTimeNow()
	end
	return value > 0
end

function Potions.luckActive()
	return (tonumber(player:GetAttribute("LuckyThrows")) or 0) > 0 or (tonumber(player:GetAttribute("LuckyThrows10")) or 0) > 0
end

function Potions.ready(key)
	if os.clock() - (Potions.usedAt[key] or 0) < 0.5 then
		return false
	end
	if key == "Lucky" or key == "Lucky10" then
		return Potions.wanted(key) and not Potions.luckActive()
	end
	local kind = string.match(key, "^(%w+):%d+$")
	return kind ~= nil and Potions.wanted(kind) and not Potions.boostActive(kind)
end

function Potions.step()
	for key, count in pairs(Potions.items()) do
		if (tonumber(count) or 0) > 0 and Potions.ready(key) then
			Potions.usedAt[key] = os.clock()
			Remotes.ask("UseItem", { key = key })
		end
	end
end

local Upgrades = {}

function Upgrades.bar()
	local balance = Game.balance
	local current = tonumber(Game.state and Game.state.bar) or tonumber(player:GetAttribute("Bar")) or 1
	local nextBar = balance and balance.Bars and balance.Bars[current + 1]
	if not nextBar or (balance.BarMax and current >= balance.BarMax()) then
		return
	end
	if Player.money() >= (nextBar.price or math.huge) then
		Remotes.ask("BuyBar")
	end
end

function Upgrades.capacity()
	local balance = Game.balance
	local current = tonumber(Game.state and Game.state.capacity)
	if not (balance and current and balance.CapacityCost) or current >= balance.CapacityMax then
		return
	end
	if Player.money() >= balance.CapacityCost(current) then
		Remotes.ask("BuyCapacity")
	end
end

function Upgrades.step()
	if Settings.on("UpgradeBar") then
		Upgrades.bar()
	end
	if Settings.on("UpgradeBase") then
		Upgrades.capacity()
	end
	if Settings.on("UpgradeSeed") then
		Seeds.step()
	end
	if Settings.on("AutoPotion") then
		Potions.step()
	end
end

local Rewards = {}

function Rewards.claimed()
	local set = {}
	local raw = player:GetAttribute("GiftsClaimed")
	for number in string.gmatch(type(raw) == "string" and raw or "", "%d+") do
		set[tonumber(number)] = true
	end
	return set
end

function Rewards.gifts()
	local list = Game.balance and Game.balance.Gifts
	local started = tonumber(player:GetAttribute("SessionStart"))
	if type(list) ~= "table" or not started then
		return
	end
	local elapsed = workspace:GetServerTimeNow() - started
	local claimed = Rewards.claimed()
	for index, gift in ipairs(list) do
		if not claimed[index] and elapsed >= (gift.at or math.huge) then
			Remotes.ask("ClaimGift", { i = index })
		end
	end
end

function Rewards.step()
	if Settings.on("ClaimDaily") and player:GetAttribute("DailyReady") == true then
		Remotes.ask("ClaimDaily")
	end
	if Settings.on("ClaimGifts") then
		Rewards.gifts()
	end
end

local Automation = {}

function Automation.cycle()
	if Settings.on("AutoThrow") then
		if Player.training() then
			Train.leave()
			return
		end
		Throw.step()
	elseif Settings.on("AutoTrain") then
		Train.step()
	else
		if Train.started then
			Train.leave()
		end
		Status.set("Idle")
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
		SubTitle = "Throw a Seed",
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
	local main = tab:AddSection({ Title = "Throw & Train", Icon = "flame", Side = "Left" })
	main:AddToggle({ Title = "Auto Throw", Flag = "AutoThrow" })
	main:AddToggle({ Title = "Auto Train", Flag = "AutoTrain" })
	local plants = tab:AddSection({ Title = "Plants", Icon = "sprout", Side = "Left" })
	plants:AddToggle({ Title = "Auto Equip Best Plants", Flag = "AutoPlace" })
	local potion = tab:AddSection({ Title = "Potion", Icon = "flask-conical", Side = "Left" })
	potion:AddToggle({ Title = "Auto Use Potion", Flag = "AutoPotion" })
	potion:AddDropdown({ Title = "Potion Type", Flag = "PotionKinds", Values = Potions.labels, Default = {}, Multi = true })
	local sell = tab:AddSection({ Title = "Sell", Icon = "banknote", Side = "Left" })
	sell:AddToggle({ Title = "Sell All", Flag = "SellAll" })
	sell:AddToggle({ Title = "Sell Rarity", Flag = "SellByRarity" })
	sell:AddDropdown({ Title = "Rarity", Flag = "SellRarities", Values = Plants.rarities(), Default = {}, Multi = true })
	local upgrade = tab:AddSection({ Title = "Upgrade", Icon = "trending-up", Side = "Right" })
	upgrade:AddToggle({ Title = "Auto Upgrade Base", Flag = "UpgradeBase" })
	upgrade:AddToggle({ Title = "Auto Upgrade Bar", Flag = "UpgradeBar" })
	upgrade:AddToggle({ Title = "Auto Buy Seed", Flag = "UpgradeSeed" })
	local rewards = tab:AddSection({ Title = "Rewards", Icon = "gift", Side = "Right" })
	rewards:AddToggle({ Title = "Claim Daily", Flag = "ClaimDaily" })
	rewards:AddToggle({ Title = "Claim Gift Playtime", Flag = "ClaimGifts" })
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
Interface.utility(tabs.utility)

Train.listen()

Util.loop(0, Automation.cycle)
Util.loop(0, Plants.step)
Util.loop(0, Upgrades.step)
Util.loop(0, Rewards.step)
Lifecycle.track(player.Idled:Connect(Utility.antiAfk))
Utility.watchErrors()
Util.loop(0.5, Utility.sync)

MX:LoadAutoConfig()
