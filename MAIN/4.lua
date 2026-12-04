local env = getgenv()
if env.TossHub and env.TossHub.Unload then
	pcall(env.TossHub.Unload)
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
	env.TossHub = nil
end

env.TossHub = { Unload = Lifecycle.unload }

local Setup = {}

function Setup.isThisGame()
	local waited = 0
	while waited < 25 do
		local remotes = ReplicatedStorage:FindFirstChild("Remotes")
		if remotes and remotes:FindFirstChild("Act") and remotes:FindFirstChild("Fx") and ReplicatedStorage:FindFirstChild("Shared") then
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

function Util.require(path)
	local node = Util.find(ReplicatedStorage, path)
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
	act = Util.find(ReplicatedStorage, "Remotes.Act"),
	fx = Util.find(ReplicatedStorage, "Remotes.Fx"),
	data = Util.find(ReplicatedStorage, "Remotes.Data"),
	note = Util.find(ReplicatedStorage, "Remotes.Note"),
}

function Remotes.fire(...)
	local act = Remotes.act
	if not act then
		return false
	end
	local args = table.pack(...)
	return (pcall(function()
		act:FireServer(table.unpack(args, 1, args.n))
	end))
end

local Shared = {
	config = Util.require("Shared.Config"),
	sellPlan = Util.require("Shared.SellPlan"),
	trails = Util.require("Shared.Trails"),
}

local Client = { cache = {} }

function Client.module(name)
	if Client.cache[name] == nil then
		local scripts = player:FindFirstChild("PlayerScripts")
		local folder = scripts and scripts:FindFirstChild("TossClient")
		local ok, result = pcall(require, folder and folder:FindFirstChild(name))
		Client.cache[name] = ok and type(result) == "table" and result or false
	end
	return Client.cache[name] or nil
end

local Player = {}

function Player.root()
	local char = player.Character
	return char and char:FindFirstChild("HumanoidRootPart")
end

function Player.flag(name)
	return player:GetAttribute(name) == true
end

local Data = { value = nil }

function Data.listen()
	if Remotes.data then
		Lifecycle.track(Remotes.data.OnClientEvent:Connect(function(state)
			if type(state) == "table" then
				Data.value = state
			end
		end))
	end
end

function Data.get()
	if Data.value then
		return Data.value
	end
	local state = Client.module("State")
	return state and type(state.data) == "table" and state.data or nil
end

function Data.cash()
	local data = Data.get()
	return data and tonumber(data.Cash) or nil
end

function Data.plot()
	local folder = Util.find(workspace, "Map.Plots")
	for _, plot in ipairs(folder and folder:GetChildren() or {}) do
		if plot:GetAttribute("Owner") == player.UserId then
			return plot
		end
	end
	return nil
end

local Train = {}

function Train.pad()
	local plot = Data.plot()
	local index = plot and plot:GetAttribute("Index") or player:GetAttribute("Plot")
	local folder = workspace:FindFirstChild("CurlFx")
	local curl = folder and index and folder:FindFirstChild("Curl" .. tostring(index))
	local ring = curl and curl:FindFirstChild("PadRing")
	return ring and ring:IsA("BasePart") and ring or nil
end

function Train.leave()
	for _ = 1, 3 do
		if not Player.flag("Benching") then
			return true
		end
		Remotes.fire("bench", false)
		Util.waitFor(function()
			return not Player.flag("Benching")
		end, 1.2)
	end
	return not Player.flag("Benching")
end

function Train.step()
	if Player.flag("Benching") then
		Status.set("Training")
		return
	end
	local pad = Train.pad()
	if not pad then
		Status.set("Bar not found")
		return
	end
	Status.set("Teleporting to the bar")
	local root = Player.root()
	if not root then
		return
	end
	root.AssemblyLinearVelocity = Vector3.zero
	root.CFrame = CFrame.new(pad.Position + Vector3.new(0, 3, 0))
	task.wait(0.2)
	Remotes.fire("bench", true)
	Util.waitFor(function()
		return Player.flag("Benching")
	end, 3)
end

local Boost = { last = 0 }

function Boost.step()
	if not Settings.on("AutoTrain") or not Player.flag("Benching") then
		Boost.last = 0
		return
	end
	local id = tonumber(player:GetAttribute("CurlBubble")) or 0
	if id == 0 then
		Boost.last = 0
	elseif id ~= Boost.last then
		Boost.last = id
		Remotes.fire("curlBoost", id)
	end
end

local Throw = {}

function Throw.peak()
	local config = Shared.config
	if config and config.meterHalf then
		local ok, value = pcall(config.meterHalf)
		if ok and tonumber(value) then
			return value
		end
	end
	return math.log(2.6) / (0.55 * 1.6)
end

function Throw.halted()
	return not Settings.on("AutoThrow")
end

function Throw.perfect(meter)
	local opened, peak = os.clock(), Throw.peak()
	Status.set("Stopping at frame perfect")
	if not Util.waitFor(function()
		return os.clock() - opened >= peak
	end, peak + 1, Throw.halted) then
		return
	end
	meter.replayStop(peak)
	Util.waitFor(function()
		return not meter.isOpen()
	end, 3)
end

function Throw.step()
	local toss, meter = Client.module("Toss"), Client.module("ThrowMeter")
	if not (toss and meter) then
		Status.set("Game client unavailable")
		task.wait(1)
		return
	end
	if meter.isOpen() then
		Throw.perfect(meter)
		return
	end
	if Player.flag("Benching") and not Train.leave() then
		return
	end
	if toss.canStart() then
		Status.set("Throwing")
		pcall(toss.begin, true)
		Util.waitFor(meter.isOpen, 2, Throw.halted)
		if meter.isOpen() then
			Throw.perfect(meter)
		end
	else
		task.wait(0.1)
	end
end

local Presents = {}

function Presents.press(button)
	if firesignal then
		return pcall(firesignal, button.MouseButton1Down)
	end
	if getconnections then
		for _, connection in ipairs(getconnections(button.MouseButton1Down)) do
			pcall(function()
				connection:Fire()
			end)
		end
		return true
	end
	return false
end

function Presents.canPress()
	return firesignal ~= nil or getconnections ~= nil
end

function Presents.watch(gui)
	Lifecycle.track(gui.DescendantAdded:Connect(function(item)
		if not (Settings.on("AutoThrow") and item:IsA("Frame") and string.match(item.Name, "^Present%d+$")) then
			return
		end
		task.spawn(function()
			local button = item:WaitForChild("Button", 2)
			if button and button:IsA("TextButton") and Settings.on("AutoThrow") then
				Presents.press(button)
			end
		end)
	end))
end

function Presents.timed(info)
	local plan = type(info.presents) == "table" and info.presents.plan
	if type(plan) ~= "table" or not tonumber(info.at) then
		return
	end
	for index, offset in ipairs(plan) do
		task.spawn(function()
			local due = info.at + (tonumber(offset) or 0)
			local waited = 0
			while Lifecycle.alive and workspace:GetServerTimeNow() < due and waited < 30 do
				waited = waited + RunService.Heartbeat:Wait()
			end
			if Lifecycle.alive and Settings.on("AutoThrow") then
				Remotes.fire("present", info.id, index)
			end
		end)
	end
end

function Presents.listen()
	task.spawn(function()
		local gui = player:WaitForChild("PlayerGui"):WaitForChild("TossPresents", 15)
		if gui and Presents.canPress() then
			Presents.watch(gui)
		end
	end)
	if Remotes.note then
		Lifecycle.track(Remotes.note.OnClientEvent:Connect(function(kind, info)
			if kind == "tossed" and type(info) == "table" and Settings.on("AutoThrow") and not Presents.canPress() then
				Presents.timed(info)
			end
		end))
	end
end

local Upgrades = { nextAt = 0 }

function Upgrades.barbelReady()
	local config, cash = Shared.config, Data.cash()
	local data = Data.get()
	if not (config and cash and data and config.benchTier and config.Benches) then
		return false
	end
	local ok, tier = pcall(config.benchTier, data)
	local nextTier = ok and config.Benches[tier + 1]
	return nextTier ~= nil and cash >= nextTier.cost
end

function Upgrades.penReady()
	local config, cash, plot = Shared.config, Data.cash(), Data.plot()
	if not (config and cash and plot and config.slotCost and config.SLOTS) then
		return false
	end
	local slots = plot:GetAttribute("Slots") or config.START_SLOTS or 1
	if slots >= config.SLOTS then
		return false
	end
	local ok, cost = pcall(config.slotCost, slots + 1)
	return ok and cash >= cost
end

function Upgrades.step()
	if os.clock() < Upgrades.nextAt then
		return
	end
	Upgrades.nextAt = os.clock() + 2
	if Settings.on("UpgradeBarbel") and Upgrades.barbelReady() then
		Remotes.fire("upgrade", "Bench")
	end
	if Settings.on("UpgradeTrail") then
		local trails, data = Shared.trails, Data.get()
		local ok, trail = pcall(trails and trails.nextToBuy or function() end, data)
		if ok and type(trail) == "table" and trail.id then
			Remotes.fire("trail", { id = trail.id })
		end
	end
	if Settings.on("UpgradePen") and Upgrades.penReady() then
		if Player.flag("Benching") then
			Train.leave()
		end
		Remotes.fire("unlock")
	end
end

local Claims = { index = 0 }

function Claims.indexReady()
	local config, data = Shared.config, Data.get()
	if not (config and config.indexWaiting and data) then
		return true
	end
	local ok, count = pcall(config.indexWaiting, data)
	return not ok or (tonumber(count) or 0) > 0
end

function Claims.step()
	local now = os.clock()
	if Settings.on("ClaimIndex") and now - Claims.index >= 5 and Claims.indexReady() then
		Claims.index = now
		Remotes.fire("indexClaim", "all")
	end
end

local Pets = { equipAt = 0, sellAt = 0, slotsSeen = nil, retries = 0 }

function Pets.rarities()
	local config = Shared.config
	local list = config and config.PetRarities
	return type(list) == "table" and list or { "Common", "Uncommon", "Rare", "Epic", "Legendary", "Mythic", "Cosmic", "Secret", "Eternal", "Divine" }
end

function Pets.slots()
	local plot = Data.plot()
	local data = Data.get()
	return tonumber(plot and plot:GetAttribute("Slots")) or (data and tonumber(data.Slots)) or nil
end

function Pets.equip()
	if not Settings.on("EquipBest") then
		Pets.slotsSeen = nil
		return
	end
	local slots = Pets.slots()
	if slots ~= Pets.slotsSeen then
		Pets.slotsSeen = slots
		Pets.retries = 3
	end
	local due = os.clock() - Pets.equipAt >= 10
	if due or (Pets.retries > 0 and os.clock() - Pets.equipAt >= 1.5) then
		if not due then
			Pets.retries = Pets.retries - 1
		end
		Pets.equipAt = os.clock()
		Remotes.fire("equipBest")
	end
end

function Pets.chosen(item)
	local config = Shared.config
	local selected = Settings.get("SellRarities", {})
	if type(selected) ~= "table" or not (config and config.petDef) then
		return false
	end
	local ok, def = pcall(config.petDef, item.e, item.k)
	local rarity = ok and def and def.rarity
	return rarity ~= nil and (table.find(selected, rarity) ~= nil or selected[rarity] == true)
end

function Pets.sell(filter)
	local plan, data = Shared.sellPlan, Data.get()
	if not (plan and plan.make and data) then
		return
	end
	local ok, result = pcall(plan.make, data)
	if not (ok and type(result) == "table" and type(result.pets) == "table") then
		return
	end
	local ids, lines = {}, {}
	for _, entry in ipairs(result.pets) do
		if not entry.keep and filter(entry.it) then
			if entry.line then
				table.insert(lines, entry.line)
			else
				table.insert(ids, entry.it.id)
			end
		end
	end
	if #ids > 0 or #lines > 0 then
		Remotes.fire("sellMany", { ids = ids, lines = lines })
	end
end

function Pets.step()
	Pets.equip()
	if os.clock() - Pets.sellAt < 3 then
		return
	end
	if Settings.on("SellAll") then
		Pets.sellAt = os.clock()
		Pets.sell(function()
			return true
		end)
	elseif Settings.on("SellByRarity") then
		Pets.sellAt = os.clock()
		Pets.sell(Pets.chosen)
	end
end

local Automation = { trained = false }

function Automation.cycle()
	if Settings.on("AutoThrow") then
		Automation.trained = false
		Throw.step()
	elseif Settings.on("AutoTrain") then
		Automation.trained = true
		Train.step()
	else
		if Automation.trained then
			Automation.trained = false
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

local PawIcon = "bone"

pcall(function()
	local image = MX:ResolveImage("https://raw.githubusercontent.com/latte-soft/lucide-roblox/master/icons/compiled/48px/paw-print.png")
	if image then
		PawIcon = image
	end
end)

function Interface.build()
	local window = MX:CreateWindow({
		Title = "MX HUB",
		SubTitle = "Throw An Egg Into Space",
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
	local pets = tab:AddSection({ Title = "Pets", Icon = PawIcon, Side = "Left" })
	pets:AddToggle({ Title = "Equip Best Pet", Flag = "EquipBest" })
	local sell = tab:AddSection({ Title = "Sell", Icon = "banknote", Side = "Left" })
	sell:AddToggle({ Title = "Sell All", Flag = "SellAll" })
	sell:AddToggle({ Title = "Sell Rarity", Flag = "SellByRarity" })
	sell:AddDropdown({ Title = "Rarity", Flag = "SellRarities", Values = Pets.rarities(), Default = {}, Multi = true })
	local upgrade = tab:AddSection({ Title = "Upgrade", Icon = "trending-up", Side = "Right" })
	upgrade:AddToggle({ Title = "Auto Upgrade Base", Flag = "UpgradePen" })
	upgrade:AddToggle({ Title = "Auto Upgrade Barbel", Flag = "UpgradeBarbel" })
	upgrade:AddToggle({ Title = "Auto Buy Trail", Flag = "UpgradeTrail" })
	local rewards = tab:AddSection({ Title = "Rewards", Icon = "gift", Side = "Right" })
	rewards:AddToggle({ Title = "Claim Index", Flag = "ClaimIndex" })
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

Data.listen()
Presents.listen()
Lifecycle.onCleanup(function()
end)

Util.loop(0.1, Automation.cycle)
Util.loop(0.05, Boost.step)
Util.loop(0.5, Upgrades.step)
Util.loop(1, Claims.step)
Util.loop(1, Pets.step)
Lifecycle.track(player.Idled:Connect(Utility.antiAfk))
Utility.watchErrors()
Util.loop(0.5, Utility.sync)

MX:LoadAutoConfig()
