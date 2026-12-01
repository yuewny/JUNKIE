local env = getgenv()
if env.FSAHub and env.FSAHub.Unload then
	pcall(env.FSAHub.Unload)
end

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local VirtualUser = game:GetService("VirtualUser")
local HttpService = game:GetService("HttpService")
local TeleportService = game:GetService("TeleportService")
local GuiService = game:GetService("GuiService")
local Lighting = game:GetService("Lighting")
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
	env.FSAHub = nil
end

env.FSAHub = { Unload = Lifecycle.unload }

local Setup = {}

function Setup.isThisGame()
	local waited = 0
	while waited < 25 do
		local remotes = ReplicatedStorage:FindFirstChild("Remotes")
		if remotes and remotes:FindFirstChild("Cast") and remotes:FindFirstChild("Land") and workspace:FindFirstChild("Map") then
			return true
		end
		waited = waited + task.wait(0.5)
	end
	return false
end

local isThisGame = Setup.isThisGame()
local MX = loadstring(game:HttpGet("https://raw.githubusercontent.com/yuewny/MX/main/Source.lua"))()

if not isThisGame then
	MX:Error("Fish For Sea Animals", "This is not the right game, nothing was started.", 5)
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

function Util.format(value)
	local suffixes = { "", "K", "M", "B", "T", "Qa", "Qi", "Sx", "Sp", "Oc", "No", "Dc" }
	local index = 1
	while value >= 1000 and index < #suffixes do
		value = value / 1000
		index = index + 1
	end
	if index == 1 then
		return tostring(math.floor(value))
	end
	return string.format("%.2f%s", value, suffixes[index])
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
	return ok and result or nil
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

local Status = { label = nil, last = nil }

function Status.set(text)
	if Status.label and Status.last ~= text then
		Status.last = text
		pcall(function()
			Status.label:Set("Status: " .. text)
		end)
	end
end

local Session = { startedAt = os.clock(), casts = 0, caught = 0, sold = 0, bought = 0, upgrades = 0, rebirths = 0, bosses = 0 }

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

local Game = {
	config = Util.safeRequire("Shared.Config"),
	animals = Util.safeRequire("Shared.Animals"),
	playtime = Util.safeRequire("Shared.Playtime"),
}

function Game.legacy()
	return player:GetAttribute("LegacyPrices") == true
end

local Stats = {}

function Stats.number(name, default)
	local value = player:GetAttribute(name)
	return type(value) == "number" and value or default
end

function Stats.money()
	return Stats.number("Money", 0)
end

local Player = {}

function Player.character()
	return player.Character
end

function Player.root()
	local char = player.Character
	return char and char:FindFirstChild("HumanoidRootPart")
end

function Player.isFishing()
	local char = player.Character
	return char ~= nil and char:GetAttribute("Fishing") == true
end

function Player.isLifting()
	local char = player.Character
	return char ~= nil and char:GetAttribute("Lifting") == true
end

function Player.moveTo(position)
	local char = player.Character
	if not (char and char:FindFirstChild("HumanoidRootPart")) then
		return false
	end
	local root = char.HumanoidRootPart
	root.AssemblyLinearVelocity = Vector3.zero
	char:PivotTo(CFrame.new(position) * (root.CFrame - root.CFrame.Position))
	return true
end

local World = {}

function World.worldNumber()
	local config = Game.config
	if config and config.playerWorld then
		local ok, number = pcall(config.playerWorld, player)
		if ok and type(number) == "number" then
			return number
		end
	end
	return tonumber(player:GetAttribute("World")) or 1
end

function World.castZone()
	local map = workspace:FindFirstChild("Map")
	if not map then
		return nil
	end
	local preferred = World.worldNumber()
	local best, bestDistance = nil, math.huge
	local root = Player.root()
	for number = 1, 3 do
		local world = map:FindFirstChild("World" .. number)
		local dock = world and world:FindFirstChild("FishingDock")
		local zone = dock and dock:FindFirstChild("CastZone")
		if zone then
			if number == preferred then
				return zone
			end
			local distance = root and (zone.Position - root.Position).Magnitude or number
			if distance < bestDistance then
				best, bestDistance = zone, distance
			end
		end
	end
	return best
end

function World.castSpot()
	local zone = World.castZone()
	if not zone then
		return nil
	end
	local local_ = Vector3.new(0, 0, -zone.Size.Z / 2 + 2.5)
	local point = zone.CFrame:PointToWorldSpace(local_)
	return Vector3.new(point.X, zone.Position.Y - zone.Size.Y / 2 + 4, point.Z)
end

function World.plot()
	local config = Game.config
	if not (config and config.plotOf) then
		return nil
	end
	local ok, plot = pcall(config.plotOf, player.UserId, World.worldNumber())
	return ok and plot or nil
end

function World.outsideSpot()
	local zone = World.castZone()
	if not zone then
		return nil
	end
	local point = zone.CFrame:PointToWorldSpace(Vector3.new(0, 0, zone.Size.Z / 2 + 8))
	return Vector3.new(point.X, zone.Position.Y - zone.Size.Y / 2 + 4, point.Z)
end

function World.inCastZone()
	local zone = World.castZone()
	local root = Player.root()
	if not (zone and root) then
		return false
	end
	local offset = zone.CFrame:PointToObjectSpace(root.Position)
	return math.abs(offset.X) <= zone.Size.X / 2 and math.abs(offset.Z) <= zone.Size.Z / 2
end

function World.liftSpot()
	local plot = World.plot()
	local zone = plot and plot:FindFirstChild("LiftZone")
	local center = zone and zone:FindFirstChild("Center")
	if not center then
		return nil
	end
	return Vector3.new(center.Position.X, center.Position.Y + 3, center.Position.Z)
end


local RunService = game:GetService("RunService")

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

local Modules = {
	controller = Util.playerModule("Fishing.Controller"),
	bossRod = Util.playerModule("Boss.BossRod"),
	harpoon = Util.playerModule("SubBoss.SubHarpoon"),
	pilot = Util.playerModule("SubBoss.SubPilot"),
	fleet = Util.playerModule("SubBoss.SubFleet"),
}

local Geometry = {}

function Geometry.flat(vector)
	return Vector3.new(vector.X, 0, vector.Z)
end

function Geometry.wrap(angle)
	return (angle + math.pi) % (2 * math.pi) - math.pi
end

function Geometry.closestOnSegment(point, a, b)
	local line = b - a
	local length = line:Dot(line)
	if length < 1e-6 then
		return a
	end
	local t = math.clamp((point - a):Dot(line) / length, 0, 1)
	return a + line * t
end

local Boss = { nextJoinAt = 0, lastCastAt = 0, lastDodgeAt = 0 }

function Boss.config()
	local config = Game.config
	return config and config.Boss or {}
end

function Boss.state()
	return workspace:GetAttribute("BossState")
end

function Boss.joined()
	return player:GetAttribute("BossJoined") == true
end

function Boss.fighting()
	return player:GetAttribute("BossIn") ~= nil
end

function Boss.holding()
	return Boss.joined() or Boss.fighting()
end

function Boss.monster()
	local arena = workspace:FindFirstChild("BossArena")
	return arena and arena:FindFirstChild("LochNessBoss")
end

function Boss.join()
	if Boss.state() ~= "Join" or Boss.joined() or os.clock() < Boss.nextJoinAt then
		return
	end
	Boss.nextJoinAt = os.clock() + 1.5
	Remotes.fire("Boss", "Join")
	Status.set("Joining the boss")
end

function Boss.aimAtMonster()
	local monster = Boss.monster()
	local camera = workspace.CurrentCamera
	if not (monster and camera) then
		return nil
	end
	local position = monster:GetPivot().Position
	camera.CFrame = CFrame.lookAt(camera.CFrame.Position, position)
	return camera.ViewportSize / 2
end

function Boss.canAct()
	local fightAt = tonumber(workspace:GetAttribute("BossFightAt")) or 0
	return player:GetAttribute("BossIn") == true and Boss.state() == "Fight" and workspace:GetServerTimeNow() >= fightAt - 0.5
end

function Boss.fight()
	local rod = Modules.bossRod
	if not (rod and Boss.canAct()) then
		return
	end
	if rod.isHooked() then
		Status.set("Reeling the boss")
		pcall(rod.press, Vector2.zero)
		return
	end
	local gap = tonumber(Boss.config().CastGap) or 0.7
	if os.clock() - Boss.lastCastAt < gap then
		return
	end
	local screen = Boss.aimAtMonster()
	if screen then
		Boss.lastCastAt = os.clock()
		Status.set("Casting at the boss")
		pcall(rod.press, screen)
	end
end

function Boss.walkAway(center, distance)
	local root = Player.root()
	local humanoid = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
	if not (root and humanoid) then
		return Vector3.new(0, 0, -1)
	end
	local away = Geometry.flat(root.Position - center)
	if away.Magnitude < 1 then
		away = Vector3.new(1, 0, 0)
	end
	humanoid:MoveTo(root.Position + away.Unit * distance)
	return away.Unit
end

function Boss.dodge(warning)
	if type(warning) ~= "table" or not Settings.on("AutoBoss") then
		return
	end
	task.spawn(function()
		local center = typeof(warning.At) == "Vector3" and warning.At or nil
		local direction = nil
		if center then
			direction = Boss.walkAway(center, (tonumber(warning.Radius) or 10) + 16)
		end
		local hitAt = tonumber(warning.HitAt)
		if hitAt then
			local wait = hitAt - workspace:GetServerTimeNow() - 0.2
			if wait > 0 then
				task.wait(wait)
			end
		end
		local cooldown = tonumber(Boss.config().DodgeCooldown) or 1.4
		if Boss.canAct() and os.clock() - Boss.lastDodgeAt >= cooldown then
			Boss.lastDodgeAt = os.clock()
			local root = Player.root()
			if root then
				local push = direction or Geometry.flat(root.CFrame.LookVector)
				root.AssemblyLinearVelocity = (push.Magnitude > 0.01 and push.Unit or Vector3.new(0, 0, -1)) * 85 + Vector3.new(0, 18, 0)
			end
			Remotes.fire("Boss", "Dodge")
			Status.set("Dodged an attack")
		end
	end)
end

function Boss.listen()
	local remote = Remotes.find("Boss")
	if remote and remote:IsA("RemoteEvent") then
		Lifecycle.track(remote.OnClientEvent:Connect(function(kind, payload)
			if kind == "Warn" then
				Boss.dodge(payload)
			end
		end))
	end
end

function Boss.step()
	if not Settings.on("AutoBoss") then
		return
	end
	Boss.join()
	Boss.fight()
end

local SubBoss = { nextJoinAt = 0, nextSkipAt = 0, attacks = {}, boostAt = {}, lastBoostAt = 0, boostUntil = 0, wasFighting = false, active = false, wrapped = nil, arena = nil, lastKey = nil }

SubBoss.hazards = {}

function SubBoss.state()
	return workspace:GetAttribute("SubBossState") or ""
end

function SubBoss.joined()
	return player:GetAttribute("SubBossJoined") == true
end

function SubBoss.inside()
	return player:GetAttribute("SubBossIn") ~= nil
end

function SubBoss.holding()
	return SubBoss.joined() or SubBoss.inside()
end

function SubBoss.offered()
	return player:GetAttribute("World2Unlocked") == true or player:GetAttribute("World3Unlocked") == true
end

function SubBoss.canAct()
	local pilot = Modules.pilot
	if not (pilot and pilot.isOn()) then
		return false
	end
	local fightAt = tonumber(workspace:GetAttribute("SubBossFightAt")) or 0
	return player:GetAttribute("SubBossIn") == true and SubBoss.state() == "Fight" and workspace:GetServerTimeNow() >= fightAt - 0.5
end

function SubBoss.arenaModule()
	SubBoss.arena = SubBoss.arena or Util.safeRequire("Shared.SubArena")
	return SubBoss.arena
end

function SubBoss.limits()
	local arena = SubBoss.arenaModule()
	return arena and arena.LOW or -1090, arena and arena.HIGH or -980
end

function SubBoss.join()
	if SubBoss.state() ~= "Join" or SubBoss.joined() or not SubBoss.offered() or os.clock() < SubBoss.nextJoinAt then
		return
	end
	SubBoss.nextJoinAt = os.clock() + 1.5
	Remotes.fire("SubBoss", "Join")
	Status.set("Joining the sub boss")
end

function SubBoss.skipIntro()
	local gui = player:FindFirstChild("PlayerGui") and player.PlayerGui:FindFirstChild("SubIntroSkip")
	local button = gui and gui:FindFirstChild("Skip")
	if button and button.Visible and os.clock() >= SubBoss.nextSkipAt then
		SubBoss.nextSkipAt = os.clock() + 2
		Input.activate(button)
	end
end

function SubBoss.hazards.TailSweep(a, pos, t)
	local radius, top, startAt = tonumber(a.Radius), tonumber(a.Top), tonumber(a.StartAt)
	if typeof(a.Center) ~= "Vector3" or not (radius and top and startAt) then
		return 0
	end
	local span = tonumber(a.Time) or 3
	if t < startAt - 0.1 or t > startAt + span + 0.3 or pos.Y > top + 8 then
		return 0
	end
	local rel = Geometry.flat(pos - a.Center)
	local distance = rel.Magnitude
	if distance > radius + 6 then
		return 0
	end
	local wall = (tonumber(a.FromYaw) or 0) + math.clamp(t - startAt, 0, span) * (tonumber(a.Speed) or 2.6)
	local diff = math.abs(Geometry.wrap(math.atan2(rel.X, rel.Z) - wall))
	local half = math.atan2(9, math.max(distance, 1))
	if diff < half then
		return 1000
	end
	return diff < half + 0.3 and 120 or 0
end

function SubBoss.hazards.SpikeRows(a, pos, t)
	local top = tonumber(a.Top)
	if typeof(a.Origin) ~= "Vector3" or type(a.Sets) ~= "table" or not top or pos.Y > top + 8 then
		return 0
	end
	local speed, length, width = tonumber(a.Speed) or 130, tonumber(a.Length) or 420, tonumber(a.Width) or 16
	local rel = Geometry.flat(pos - a.Origin)
	local worst = 0
	for _, set in ipairs(a.Sets) do
		local startAt = tonumber(set.StartAt)
		for _, dir in ipairs(startAt and set.Dirs or {}) do
			if typeof(dir) == "Vector3" then
				local along = rel:Dot(dir)
				local lateral = (rel - dir * along).Magnitude
				if along > -10 and along < length + 10 and lateral < width / 2 + 10 then
					local rise = startAt + (along - 20) / speed - 0.15
					local sink = startAt + (length + 60) / speed + 0.5
					if t >= rise and t <= sink then
						worst = math.max(worst, lateral < width / 2 + 3 and 1000 or 150)
					elseif t >= startAt - 0.5 and t < rise then
						worst = math.max(worst, 40)
					end
				end
			end
		end
	end
	return worst
end

function SubBoss.hazards.LaserWall(a, pos, t)
	if type(a.Walls) ~= "table" or type(a.Bottom) ~= "number" then
		return 0
	end
	local speed, gap = tonumber(a.Speed) or 90, tonumber(a.Gap) or 26
	local worst = 0
	for _, wall in ipairs(a.Walls) do
		if typeof(wall.From) == "Vector3" and typeof(wall.Dir) == "Vector3" and type(wall.StartAt) == "number" and type(wall.GapY) == "number" then
			local dir = Geometry.flat(wall.Dir)
			if dir.Magnitude > 0.01 then
				local along = Geometry.flat(pos - wall.From):Dot(dir.Unit)
				local distance = math.abs(along - (t - wall.StartAt) * speed)
				local inside = pos.Y >= a.Bottom - 4 and pos.Y <= (tonumber(a.Top) or pos.Y) + 4
				if distance < 14 and inside and math.abs(pos.Y - wall.GapY) > gap / 2 - 4 then
					worst = math.max(worst, distance < 7 and 1000 or 200)
				end
			end
		end
	end
	return worst
end

function SubBoss.hazards.BlackHole(a, pos, t)
	local startAt = tonumber(a.StartAt)
	if typeof(a.Center) ~= "Vector3" or not startAt then
		return 0
	end
	if t < startAt - 0.3 or t > startAt + (tonumber(a.Duration) or 3.5) + 0.5 then
		return 0
	end
	local reach = math.max(tonumber(a.Burst) or 80, tonumber(a.Core) or 14) + 25
	local distance = Geometry.flat(pos - a.Center).Magnitude
	if distance < reach then
		return 1000
	end
	return distance < reach + 30 and 100 or 0
end

function SubBoss.hazards.Vortex(a, pos, t)
	local startAt = tonumber(a.StartAt)
	if typeof(a.Center) ~= "Vector3" or not startAt then
		return 0
	end
	if t < startAt - 0.3 or t > startAt + (tonumber(a.Duration) or 3) + 0.5 then
		return 0
	end
	if a.Top and pos.Y > tonumber(a.Top) + 8 then
		return 0
	end
	local reach = (tonumber(a.Core) or 20) + 25
	local distance = Geometry.flat(pos - a.Center).Magnitude
	if distance < reach then
		return 1000
	end
	return distance < reach + 30 and 100 or 0
end

function SubBoss.hazards.Constellation(a, pos, t)
	local fireAt = tonumber(a.FireAt)
	if type(a.Lines) ~= "table" or not fireAt then
		return 0
	end
	if t < fireAt - 0.2 or t > fireAt + (tonumber(a.FireFor) or 0.7) + 0.2 then
		return 0
	end
	local reach = (tonumber(a.Width) or 6) / 2 + 10
	local worst = 0
	for _, line in ipairs(a.Lines) do
		if typeof(line.A) == "Vector3" and typeof(line.B) == "Vector3" then
			local distance = (pos - Geometry.closestOnSegment(pos, line.A, line.B)).Magnitude
			if distance < reach then
				worst = 1000
			elseif distance < reach + 12 then
				worst = math.max(worst, 100)
			end
		end
	end
	return worst
end

function SubBoss.circle(center, radius, hitAt, pos, t)
	if typeof(center) ~= "Vector3" or type(hitAt) ~= "number" or t < hitAt - 0.15 or t > hitAt + 0.5 then
		return 0
	end
	local reach = (tonumber(radius) or 20) + 8
	local distance = Geometry.flat(pos - center).Magnitude
	if distance < reach then
		return 1000
	end
	return distance < reach + 12 and 100 or 0
end

function SubBoss.hazards.ClawSnap(a, pos, t)
	return SubBoss.circle(a.At, a.Radius, a.HitAt, pos, t)
end

function SubBoss.hazards.Anchors(a, pos, t)
	local worst = 0
	for _, spot in ipairs(type(a.Spots) == "table" and a.Spots or {}) do
		worst = math.max(worst, SubBoss.circle(spot.At, a.Radius, spot.HitAt, pos, t))
	end
	return worst
end

function SubBoss.hazards.Charge(a, pos, t)
	local hitAt = tonumber(a.HitAt)
	if typeof(a.From) ~= "Vector3" or typeof(a.Dir) ~= "Vector3" or not hitAt then
		return 0
	end
	if t < hitAt - 0.5 or t > hitAt + 1.2 or (a.Top and pos.Y > tonumber(a.Top) + 8) then
		return 0
	end
	local dir = Geometry.flat(a.Dir)
	if dir.Magnitude < 0.01 then
		return 0
	end
	local rel = Geometry.flat(pos - a.From)
	local along = rel:Dot(dir.Unit)
	if along < -10 or along > (tonumber(a.Length) or 200) + 10 then
		return 0
	end
	return (rel - dir.Unit * along).Magnitude < (tonumber(a.Width) or 20) / 2 + 8 and 1000 or 0
end

function SubBoss.hazards.Sonar(a, pos, t)
	if typeof(a.Center) ~= "Vector3" or type(a.Rings) ~= "table" then
		return 0
	end
	local speed, band = tonumber(a.Speed) or 95, tonumber(a.Band) or 9
	local distance = Geometry.flat(pos - a.Center).Magnitude
	for _, ring in ipairs(a.Rings) do
		if type(ring.StartAt) == "number" and type(ring.Y) == "number" then
			local radius = (t - ring.StartAt) * speed
			if radius > 0 and math.abs(distance - radius) < band + 10 and math.abs(pos.Y - ring.Y) < band + 10 then
				return 1000
			end
		end
	end
	return 0
end

function SubBoss.penalty(pos, t)
	local total = 0
	for _, attack in ipairs(SubBoss.attacks) do
		local check = SubBoss.hazards[attack.Kind]
		if check then
			local ok, value = pcall(check, attack, pos, t)
			if ok and type(value) == "number" then
				total = total + value
			end
		end
	end
	return total
end

function SubBoss.record(warning)
	if type(warning) ~= "table" or not Settings.on("AutoBoss") then
		return
	end
	warning.seenAt = workspace:GetServerTimeNow()
	table.insert(SubBoss.attacks, warning)
	if warning.Kind == "Missiles" and type(warning.Targets) == "table" and table.find(warning.Targets, player.UserId) then
		local launch = tonumber(warning.LaunchAt) or warning.seenAt
		table.insert(SubBoss.boostAt, launch + 0.7)
		table.insert(SubBoss.boostAt, launch + 2.3)
	end
end

function SubBoss.listen()
	local remote = Remotes.find("SubBoss")
	if remote and remote:IsA("RemoteEvent") then
		Lifecycle.track(remote.OnClientEvent:Connect(function(kind, payload)
			if kind == "Warn" then
				SubBoss.record(payload)
			end
		end))
	end
end

function SubBoss.prune(now)
	for index = #SubBoss.attacks, 1, -1 do
		if now - (SubBoss.attacks[index].seenAt or now) > 14 then
			table.remove(SubBoss.attacks, index)
		end
	end
end

function SubBoss.boost()
	local pilot = Modules.pilot
	local cooldown = tonumber(Util.safeRequire("Shared.Economy").SubBoss.BoostCooldown) or 1.6
	if pilot and os.clock() - SubBoss.lastBoostAt >= cooldown then
		SubBoss.lastBoostAt = os.clock()
		SubBoss.boostUntil = os.clock() + 0.4
		pcall(pilot.boost)
		return true
	end
	return false
end

function SubBoss.boostIfDue(now)
	for index = #SubBoss.boostAt, 1, -1 do
		local due = SubBoss.boostAt[index]
		if now >= due then
			table.remove(SubBoss.boostAt, index)
			if now - due < 1.2 then
				SubBoss.boost()
			end
		end
	end
end

function SubBoss.choose(pos, now)
	local low, high = SubBoss.limits()
	local arena = SubBoss.arenaModule()
	local fleet = Modules.fleet
	local middle = fleet and fleet.middle()
	local horizons = { { 0.15, 1 }, { 0.35, 1 }, { 0.7, 1 }, { 1.1, 0.7 } }
	local best, bestScore, bestKey = Vector3.zero, math.huge, nil
	for dx = -1, 1 do
		for dz = -1, 1 do
			local flat = Vector3.new(dx, 0, dz)
			if flat.Magnitude > 1 then
				flat = flat.Unit
			end
			for dy = -1, 1 do
				local velocity = Vector3.new(flat.X * 42, dy * 26, flat.Z * 42)
				local key = dx * 9 + dz * 3 + dy
				local score = key == SubBoss.lastKey and -15 or 0
				for _, horizon in ipairs(horizons) do
					local point = pos + velocity * horizon[1]
					point = Vector3.new(point.X, math.clamp(point.Y, low, high), point.Z)
					if arena and Geometry.flat(point - arena.CENTER).Magnitude > arena.RADIUS then
						score = score + 500
					end
					score = score + SubBoss.penalty(point, now + horizon[1]) * horizon[2]
				end
				local ahead = pos + velocity * 0.7
				if middle then
					local distance = Geometry.flat(middle - ahead).Magnitude
					score = score + math.max(0, distance - 135, 80 - distance) * 0.5
				end
				score = score + math.abs(math.clamp(ahead.Y, low, high) - (high - 5)) * 0.08 + velocity.Magnitude * 0.01
				if score < bestScore then
					best, bestScore, bestKey = velocity, score, key
				end
			end
		end
	end
	SubBoss.lastKey = bestKey
	return best, bestScore
end

function SubBoss.drive(dt)
	if not SubBoss.active or os.clock() < SubBoss.boostUntil then
		return
	end
	local root = Player.root()
	local mover = root and root:FindFirstChild("SubPilotMove")
	if not mover then
		return
	end
	local now = workspace:GetServerTimeNow()
	SubBoss.prune(now)
	SubBoss.boostIfDue(now)
	local velocity, score = SubBoss.choose(root.Position, now)
	if score >= 900 and SubBoss.boost() then
		return
	end
	local arena, fleet = SubBoss.arenaModule(), Modules.fleet
	local pivot = fleet and fleet.monsterPivot()
	local step = math.max(dt or 0.016, 0.008)
	local target = root.Position + velocity * step
	if arena and arena.clamp then
		local ok, clamped = pcall(arena.clamp, target, pivot and pivot.Position)
		if ok and typeof(clamped) == "Vector3" then
			target = clamped
		end
	end
	local final = (target - root.Position) / step
	if final.Magnitude > 220 then
		final = final.Unit * 220
	end
	mover.VectorVelocity = final
end

function SubBoss.install()
	local pilot = Modules.pilot
	if SubBoss.wrapped or not pilot then
		return
	end
	local original = pilot.update
	pilot.update = function(dt)
		original(dt)
		pcall(SubBoss.drive, dt)
	end
	SubBoss.wrapped = original
end

function SubBoss.release()
	SubBoss.active = false
	if SubBoss.wrapped and Modules.pilot then
		Modules.pilot.update = SubBoss.wrapped
		SubBoss.wrapped = nil
	end
	table.clear(SubBoss.attacks)
	table.clear(SubBoss.boostAt)
end

function SubBoss.attack()
	local harpoon, fleet = Modules.harpoon, Modules.fleet
	if not (harpoon and fleet) then
		return
	end
	local middle = fleet.middle()
	local camera = workspace.CurrentCamera
	if not (middle and camera) then
		return
	end
	if harpoon.isHooked() then
		Status.set("Reeling the sub boss")
		pcall(harpoon.press, camera.ViewportSize / 2)
		return
	end
	local nose = fleet.nose(player)
	if nose and (middle - nose).Magnitude <= 180 then
		Status.set("Harpooning the sub boss")
		camera.CFrame = CFrame.lookAt(camera.CFrame.Position, middle)
		pcall(harpoon.press, camera.ViewportSize / 2)
	end
end

function SubBoss.step()
	if not Settings.on("AutoBoss") then
		if SubBoss.wasFighting then
			SubBoss.wasFighting = false
			SubBoss.release()
		end
		return
	end
	SubBoss.join()
	if SubBoss.inside() then
		SubBoss.skipIntro()
	end
	if SubBoss.canAct() then
		SubBoss.wasFighting = true
		SubBoss.install()
		SubBoss.active = true
		SubBoss.attack()
	else
		SubBoss.active = false
		if SubBoss.wasFighting then
			SubBoss.wasFighting = false
			SubBoss.release()
		end
	end
end

local Fishing = { nextCastAt = 0, keepFishingSet = false, idleSince = nil, keepServer = false, hooked = false, lastGuiAt = 0 }

function Fishing.blockAutoEnter()
	if Boss.holding() or SubBoss.holding() then
		return true
	end
	return Player.isFishing()
end

function Fishing.guard()
	local controller = Modules.controller
	if controller and controller.setBusyCheck then
		controller.setBusyCheck(Fishing.blockAutoEnter)
	end
end

function Fishing.state()
	local controller = Modules.controller
	return controller and controller.stateName() or "Idle"
end

function Fishing.keepFishing()
	if Fishing.keepFishingSet then
		return
	end
	Fishing.keepFishingSet = true
	Remotes.fire("SetSetting", "KeepFishing", true)
end

function Fishing.installHook()
	if Fishing.hooked or not (hookfunction and newcclosure) then
		return
	end
	local remote = Remotes.find("FishMode")
	if not (remote and remote:IsA("RemoteFunction")) then
		return
	end
	local original
	local ok = pcall(function()
		original = hookfunction(remote.InvokeServer, newcclosure(function(self, ...)
			if Lifecycle.alive and Fishing.keepServer and self == remote and (...) == false then
				return true
			end
			return original(self, ...)
		end))
	end)
	Fishing.hooked = ok and original ~= nil
	Lifecycle.onCleanup(function()
		Fishing.keepServer = false
	end)
end

function Fishing.exitGui()
	local controller = Modules.controller
	if not (controller and controller.isAiming()) then
		return
	end
	Fishing.installHook()
	Fishing.keepServer = true
	controller.leaveDock()
	Util.waitFor(function()
		return Fishing.state() == "Idle"
	end, 2)
	Fishing.keepServer = false
	if not Player.isFishing() then
		Remotes.invoke("FishMode", true)
	end
end

function Fishing.leave()
	local controller = Modules.controller
	if controller and controller.isAiming() then
		controller.leaveDock()
		Util.waitFor(function()
			return Fishing.state() == "Idle"
		end, 2)
	end
	if Player.isFishing() and Fishing.state() == "Idle" then
		Remotes.invoke("FishMode", false)
	end
end

function Fishing.power()
	return 0.9 + math.random() * 0.09
end

function Fishing.land(allowed)
	for attempt = 1, 4 do
		local ok, landing = Remotes.invoke("Land", allowed)
		if ok and type(landing) == "table" and landing.ok ~= false then
			return landing
		end
		task.wait(0.3)
	end
	return nil
end

function Fishing.castInstant()
	local ok, result = Remotes.invoke("Cast", Fishing.power())
	local cooldown = tonumber(Game.config and Game.config.CastCooldown) or 3
	Fishing.nextCastAt = os.clock() + cooldown + 0.05
	if not (ok and type(result) == "table" and result.ok) then
		Status.set(type(result) == "table" and tostring(result.msg or "Cast failed") or "Cast failed")
		return
	end
	Session.casts = Session.casts + 1
	local fight = type(result.Fight) == "table" and result.Fight or {}
	local ratio = tonumber(fight.Ratio) or 0
	local tooStrong = ratio >= (tonumber(Game.config and Game.config.TooStrongRatio) or 2)
	Status.set("Catching " .. tostring(result.Id))
	task.wait(0.05)
	local landing = Fishing.land(not tooStrong)
	Remotes.fire("CastDone")
	if landing and not tooStrong and landing.Stay ~= true and landing.Uid then
		Remotes.fire("HoldAnimal", landing.Uid)
	end
end

function Fishing.approachDock()
	if Fishing.idleSince == nil then
		Fishing.idleSince = os.clock()
	end
	if World.inCastZone() and os.clock() - Fishing.idleSince < 1.5 then
		task.wait(0.05)
		return
	end
	local outside, spot = World.outsideSpot(), World.castSpot()
	if not (outside and spot) then
		Status.set("Fishing dock not found")
		return
	end
	Status.set("Going to the fishing dock")
	Remotes.fire("Lift", false)
	Player.moveTo(outside)
	task.wait(0.25)
	Player.moveTo(spot)
	Fishing.idleSince = os.clock()
	task.wait(0.25)
end

function Fishing.stepInstant()
	local state = Fishing.state()
	if state == "Aiming" then
		Fishing.exitGui()
		return
	end
	if state ~= "Idle" then
		task.wait(0.05)
		return
	end
	if not Player.isFishing() then
		Fishing.approachDock()
		return
	end
	Fishing.idleSince = nil
	local remaining = Fishing.nextCastAt - os.clock()
	if remaining > 0 then
		task.wait(math.min(remaining, 0.1))
		return
	end
	Fishing.castInstant()
end

function Fishing.step()
	Fishing.keepFishing()
	Fishing.guard()
	Fishing.stepInstant()
end

local Training = { lastBoostAt = 0, lastPopupAt = 0, lastLiftAt = 0 }

function Training.enter()
	local spot = World.liftSpot()
	if not spot then
		Status.set("Train area not found")
		task.wait(0.5)
		return false
	end
	Fishing.leave()
	local root = Player.root()
	if root and (root.Position - spot).Magnitude > 6 then
		Status.set("Going to the train area")
		Player.moveTo(spot)
		task.wait(0.2)
	end
	return true
end

function Training.ensureLifting()
	if Player.isLifting() then
		return
	end
	if Stats.number("BarbellTier", 0) <= 0 then
		Status.set("Buy a barbell first")
		return
	end
	if Util.waitFor(Player.isLifting, 0.5) then
		return
	end
	if os.clock() - Training.lastLiftAt < 2 then
		return
	end
	Training.lastLiftAt = os.clock()
	Remotes.fire("Lift", true)
end

function Training.popup()
	local gui = player:FindFirstChild("PlayerGui") and player.PlayerGui:FindFirstChild("BoostGui")
	if not gui then
		return
	end
	gui.Enabled = false
	local spot = gui:FindFirstChild("Spot")
	local bubble = spot and spot:FindFirstChild("Bubble")
	if bubble and spot.Visible and Input.activate(bubble) then
		Training.lastPopupAt = os.clock()
		Status.set("Claimed x2 from the popup")
	end
end

function Training.boost()
	Training.popup()
	local char = player.Character
	if not (char and Player.isLifting()) then
		return
	end
	local boostUntil = tonumber(char:GetAttribute("BoostUntil")) or 0
	if boostUntil - workspace:GetServerTimeNow() > 0 then
		return
	end
	if os.clock() - Training.lastPopupAt < 15 or os.clock() - Training.lastBoostAt < 15 then
		return
	end
	Training.lastBoostAt = os.clock()
	Remotes.fire("Boost")
end

function Training.step()
	if not Training.enter() then
		return
	end
	Training.ensureLifting()
	if Player.isLifting() then
		Status.set("Training with x2")
	end
	task.wait(0.1)
end

function Training.leave()
	local plot = World.plot()
	local zone = plot and plot:FindFirstChild("LiftZone")
	local center = zone and zone:FindFirstChild("Center")
	local root = Player.root()
	if center and root then
		local size = tonumber(zone:GetAttribute("Size")) or 9
		local behind = center.Position - center.CFrame.LookVector * (size / 2 + 8)
		Player.moveTo(Vector3.new(behind.X, center.Position.Y + 3, behind.Z))
	end
	if Player.isLifting() then
		Remotes.fire("Lift", false)
	end
end

local Inventory = { items = {}, placed = {}, discovered = {}, lastCount = -1 }

function Inventory.listen()
	local remote = Remotes.find("Inventory")
	if remote and remote:IsA("RemoteEvent") then
		Lifecycle.track(remote.OnClientEvent:Connect(function(items, placed, discovered)
			local before = #Inventory.items
			Inventory.items = type(items) == "table" and items or {}
			if #Inventory.items > before and before > 0 then
				Session.caught = Session.caught + (#Inventory.items - before)
			end
			Inventory.placed = type(placed) == "table" and placed or {}
			Inventory.discovered = type(discovered) == "table" and discovered or {}
		end))
	end
	Remotes.fire("Inventory")
end

local Sell = { holdUntil = 0 }

function Sell.pad()
	local map = workspace:FindFirstChild("Map")
	local world = map and map:FindFirstChild("World" .. World.worldNumber())
	local stand = world and world:FindFirstChild("SellStand")
	local pad = stand and stand:FindFirstChild("SellPad")
	local inner = pad and pad:FindFirstChild("Inner")
	if not inner then
		return nil
	end
	return Vector3.new(inner.Position.X, inner.Position.Y + 3.5, inner.Position.Z)
end

function Sell.blocked()
	return Boss.holding() or SubBoss.holding()
end

function Sell.backpack()
	local animals = Game.animals
	if not (animals and animals.inWorld) then
		return #Inventory.items
	end
	local world, count = World.worldNumber(), 0
	for _, item in ipairs(Inventory.items) do
		local ok, inWorld = pcall(animals.inWorld, item, world)
		local paid = animals.isPaid and select(2, pcall(animals.isPaid, item)) == true
		if ok and inWorld and not paid then
			count = count + 1
		end
	end
	return count
end

function Sell.visit(action)
	local root, spot = Player.root(), Sell.pad()
	if not (root and spot) then
		action()
		return
	end
	local origin = root.CFrame
	root.AssemblyLinearVelocity = Vector3.zero
	root.CFrame = CFrame.new(spot)
	task.wait(0.3)
	action()
	task.wait(0.2)
	root = Player.root()
	if root then
		root.AssemblyLinearVelocity = Vector3.zero
		root.CFrame = origin
	end
end

function Sell.all()
	local threshold = math.max(tonumber(Settings.get("SellAllAt", 100)) or 100, 1)
	if Sell.blocked() or os.clock() < Sell.holdUntil or Sell.backpack() < threshold then
		return
	end
	Sell.holdUntil = os.clock() + 6
	Session.sold = Session.sold + Sell.backpack()
	Sell.visit(function()
		Remotes.fire("SellAll")
	end)
	Status.set("Sold everything")
end

local Rewards = { nextPlaytimeAt = 0, nextIndexAt = 0, nextGiftAt = 0 }

function Rewards.claimedSet(attribute, pattern)
	local set = {}
	for token in string.gmatch(tostring(player:GetAttribute(attribute) or ""), pattern) do
		set[tonumber(token) or token] = true
	end
	return set
end

function Rewards.indexReady()
	local animals = Game.animals
	if not (animals and animals.ByBiome and animals.cardReward) then
		return false
	end
	local claimed = Rewards.claimedSet("CardsClaimed", "[^,]+")
	for _, biome in pairs(animals.ByBiome) do
		for _, animal in pairs(biome) do
			if Inventory.discovered[animal.Id] == true and not claimed[animal.Id] and animals.cardReward(animal.Id) ~= nil then
				return true
			end
		end
	end
	return false
end

function Rewards.claimIndex()
	if os.clock() < Rewards.nextIndexAt or not Rewards.indexReady() then
		return
	end
	Rewards.nextIndexAt = os.clock() + 1.5
	Remotes.fire("ClaimIndex", "all")
	Status.set("Claimed the index rewards")
end

function Rewards.claimGift()
	local ready = tonumber(player:GetAttribute("FreeGiftReady"))
	if os.clock() < Rewards.nextGiftAt or not ready or workspace:GetServerTimeNow() < ready then
		return
	end
	Rewards.nextGiftAt = os.clock() + 3
	Remotes.fire("ClaimFreeGift")
	Status.set("Claimed the free gift")
end

function Rewards.claimPlaytime()
	local list = Game.playtime and Game.playtime.Rewards
	if os.clock() < Rewards.nextPlaytimeAt or type(list) ~= "table" then
		return
	end
	local played = Stats.number("PlaySeconds", 0)
	local claimed = Rewards.claimedSet("PlayClaimed", "%d+")
	for index, reward in ipairs(list) do
		if not claimed[index] and reward.At * 60 <= played then
			Rewards.nextPlaytimeAt = os.clock() + 0.5
			Remotes.fire("ClaimPlaytime", index)
			Status.set("Claimed a playtime reward")
			return
		end
	end
end

local Gear = { lastEquipAt = 0, lastRodAt = 0, lastBaitAt = 0 }

function Gear.equipBest()
	local count = #Inventory.items
	if count == Inventory.lastCount or os.clock() - Gear.lastEquipAt < 2 then
		return
	end
	Inventory.lastCount = count
	Gear.lastEquipAt = os.clock()
	Remotes.fire("EquipBest")
end

function Gear.ownedRods()
	local owned, highest = {}, 1
	for token in string.gmatch(tostring(player:GetAttribute("RodsOwned") or "1"), "%d+") do
		local index = tonumber(token)
		owned[index] = true
		highest = math.max(highest, index)
	end
	return owned, highest
end

function Gear.bestOwnedRod(owned)
	local rods = Game.config and Game.config.Rods or {}
	local best, bestReel = nil, -1
	for index in pairs(owned) do
		local reel = rods[index] and tonumber(rods[index].Reel) or index
		if reel > bestReel or (reel == bestReel and index > best) then
			best, bestReel = index, reel
		end
	end
	return best
end

function Gear.rodPrice(index)
	local ok, price = pcall(Game.config.rodPrice, index, Game.legacy())
	return ok and tonumber(price) or nil
end

function Gear.bestAffordableRod(highest)
	local rods = Game.config.Rods
	for index = #rods, highest + 1, -1 do
		local price = Gear.rodPrice(index)
		if price and price <= Stats.money() then
			return index
		end
	end
	return nil
end

function Gear.rods()
	if os.clock() - Gear.lastRodAt < 0.4 then
		return
	end
	local config = Game.config
	if not (config and config.Rods and config.rodPrice) then
		return
	end
	local owned, highest = Gear.ownedRods()
	local target = Gear.bestAffordableRod(highest)
	if target then
		Gear.lastRodAt = os.clock()
		Remotes.fire("BuyRod", target)
		Util.waitFor(function()
			return (Gear.ownedRods())[target] == true
		end, 0.8)
		owned, highest = Gear.ownedRods()
		if not owned[target] and target > highest + 1 then
			local safe = highest + 1
			local price = Gear.rodPrice(safe)
			if price and price <= Stats.money() then
				Remotes.fire("BuyRod", safe)
				Util.waitFor(function()
					return (Gear.ownedRods())[safe] == true
				end, 0.8)
				owned, highest = Gear.ownedRods()
			end
		end
		if owned[target] or highest > 1 then
			Session.bought = Session.bought + 1
			Status.set("Bought rod " .. tostring(highest))
		end
	end
	local best = Gear.bestOwnedRod(owned)
	if best and Stats.number("RodTier", 1) ~= best then
		Gear.lastRodAt = os.clock()
		Remotes.fire("EquipRod", best)
	end
end

function Gear.baitList()
	local config = Game.config
	local list = config and config.Baits
	if type(list) ~= "table" then
		local economy = Util.safeRequire("Shared.Economy")
		list = economy and economy.Baits
	end
	return type(list) == "table" and list or {}
end

function Gear.ownedBaits()
	local owned = {}
	for key in string.gmatch(tostring(player:GetAttribute("BaitsOwned") or ""), "[^,]+") do
		owned[key] = true
	end
	return owned
end

function Gear.baits()
	if os.clock() - Gear.lastBaitAt < 0.4 then
		return
	end
	local list = Gear.baitList()
	local owned = Gear.ownedBaits()
	local bestOwned, bestOwnedLuck = nil, -1
	local target, targetLuck = nil, -1
	for _, bait in ipairs(list) do
		local luck = tonumber(bait.Luck) or 0
		if owned[bait.Key] and luck > bestOwnedLuck then
			bestOwned, bestOwnedLuck = bait.Key, luck
		end
	end
	for _, bait in ipairs(list) do
		local luck = tonumber(bait.Luck) or 0
		local price = tonumber(bait.Price)
		if price and not owned[bait.Key] and price <= Stats.money() and luck > bestOwnedLuck and luck > targetLuck then
			target, targetLuck = bait.Key, luck
		end
	end
	if target then
		Gear.lastBaitAt = os.clock()
		Remotes.fire("BuyBait", target)
		Util.waitFor(function()
			return Gear.ownedBaits()[target] == true
		end, 0.8)
		if Gear.ownedBaits()[target] then
			Session.bought = Session.bought + 1
			Status.set("Bought bait " .. target)
			bestOwned = target
		end
	end
	if bestOwned and player:GetAttribute("Bait") ~= bestOwned then
		Gear.lastBaitAt = os.clock()
		Remotes.fire("EquipBait", bestOwned)
	end
end

local Upgrades = { blockedUntil = {}, misses = {} }

function Upgrades.attempt(key, cost, read, fire)
	if os.clock() < (Upgrades.blockedUntil[key] or 0) or cost > Stats.money() then
		return
	end
	local before = read()
	fire()
	Util.waitFor(function()
		return read() ~= before
	end, 0.7)
	if read() ~= before then
		Upgrades.misses[key] = 0
		Session.upgrades = Session.upgrades + 1
		Status.set("Upgraded " .. key)
		return
	end
	Upgrades.misses[key] = (Upgrades.misses[key] or 0) + 1
	Upgrades.blockedUntil[key] = os.clock() + (Upgrades.misses[key] >= 2 and 10 or 1.5)
end

function Upgrades.barbell()
	local config = Game.config
	local tier = Stats.number("BarbellTier", 1)
	if not (config and config.Barbells and config.Barbells[tier + 1]) then
		return
	end
	local ok, price = pcall(config.barbellPrice, tier + 1, Game.legacy())
	if not ok then
		return
	end
	Upgrades.attempt("Barbell", price, function()
		return Stats.number("BarbellTier", 1)
	end, function()
		Remotes.fire("UpgradeBarbell")
	end)
end

function Upgrades.pen()
	local config = Game.config
	local level = Stats.number("PenLevel", 1)
	if not (config and config.PenLevels) then
		return
	end
	if config.PenLevels[level + 1] then
		local ok, price = pcall(config.penPrice, level + 1, Game.legacy())
		if not ok then
			return
		end
		Upgrades.attempt("Base", price, function()
			return Stats.number("PenLevel", 1)
		end, function()
			Remotes.fire("UpgradePen")
		end)
		return
	end
	if not config.tankBoostPrice then
		return
	end
	local ok, price = pcall(config.tankBoostPrice, Stats.number("TankBoost", 0))
	if not ok then
		return
	end
	Upgrades.attempt("Tank", price, function()
		return Stats.number("TankBoost", 0)
	end, function()
		Remotes.fire("UpgradePen")
	end)
end

function Upgrades.rebirth()
	local config = Game.config
	if not (config and config.rebirthCost and config.rebirthStrength) then
		return
	end
	if os.clock() < (Upgrades.blockedUntil.Rebirth or 0) then
		return
	end
	local count = Stats.number("Rebirths", 0)
	local okCost, cost = pcall(config.rebirthCost, count)
	local okStrength, strength = pcall(config.rebirthStrength, count)
	if not (okCost and okStrength) then
		return
	end
	if Stats.number("Strength", 0) < strength or Stats.money() < cost then
		return
	end
	Upgrades.blockedUntil.Rebirth = os.clock() + 2
	Remotes.fire("Rebirth")
	Session.rebirths = Session.rebirths + 1
	Status.set("Rebirth requested")
end

local Automation = { phase = "fish", phaseUntil = 0, active = nil }

function Automation.choose()
	local fish, train = Settings.on("AutoFish"), Settings.on("AutoTrain")
	if Settings.on("AutoBoss") and (Boss.holding() or SubBoss.holding()) then
		return "boss"
	end
	if fish and train then
		local now = os.clock()
		if now >= Automation.phaseUntil then
			if Automation.phase == "fish" then
				Automation.phase = "train"
				Automation.phaseUntil = now + (tonumber(Settings.get("TrainSeconds", 60)) or 60)
			else
				Automation.phase = "fish"
				Automation.phaseUntil = now + (tonumber(Settings.get("FishSeconds", 120)) or 120)
			end
		end
		return Automation.phase
	end
	if fish then
		return "fish"
	end
	if train then
		return "train"
	end
	return nil
end

function Automation.switchTo(activity)
	if Automation.active == activity then
		return
	end
	if activity == "boss" then
		if Automation.active == "fish" then
			Fishing.leave()
		elseif Automation.active == "train" then
			Training.leave()
		end
		Automation.active = activity
		return
	end
	if Automation.active == "train" then
		Training.leave()
	elseif Automation.active == "fish" then
		Fishing.leave()
	end
	Automation.active = activity
end

function Automation.cycle()
	if not Player.root() then
		Status.set("Waiting for your character")
		task.wait(0.3)
		return
	end
	local activity = Automation.choose()
	Automation.switchTo(activity)
	if activity == "fish" then
		Fishing.step()
	elseif activity == "train" then
		Training.step()
	elseif activity == "boss" then
		Status.set("Boss event")
		task.wait(0.05)
	else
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
			MX:Error("Server Hop", "No other server found")
			return
		end
		local pick = list[1]
		if lowest then
			table.sort(list, function(a, b)
				return a.playing < b.playing
			end)
			pick = list[1]
		else
			pick = list[math.random(1, #list)]
		end
		Status.set("Joining a new server")
		local ok = pcall(function()
			TeleportService:TeleportToPlaceInstance(game.PlaceId, pick.id, player)
		end)
		if not ok then
			MX:Error("Server Hop", "Teleport failed")
		end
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
		SubTitle = "Fish For Sea Animals",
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
	local fishing = tab:AddSection({ Title = "Fishing", Icon = "anchor", Side = "Left" })
	fishing:AddToggle({ Title = "Auto Fish", Flag = "AutoFish" })
	fishing:AddToggle({ Title = "Equip Best Fish", Flag = "AutoEquipBest" })
	local rebirth = tab:AddSection({ Title = "Rebirth", Icon = "refresh-cw", Side = "Left" })
	rebirth:AddToggle({ Title = "Auto Rebirth", Flag = "AutoRebirth" })
	local train = tab:AddSection({ Title = "Train", Icon = "flame", Side = "Right" })
	train:AddToggle({ Title = "Auto Train", Flag = "AutoTrain" })
	local boss = tab:AddSection({ Title = "Boss", Icon = "skull", Side = "Right" })
	boss:AddToggle({ Title = "Auto Boss", Flag = "AutoBoss" })
end

function Interface.shop(tab)
	local rewards = tab:AddSection({ Title = "Rewards", Icon = "gift", Side = "Left" })
	rewards:AddToggle({ Title = "Claim Index", Flag = "AutoIndex" })
	rewards:AddToggle({ Title = "Claim Free Gift", Flag = "AutoGift" })
	rewards:AddToggle({ Title = "Claim Playtime", Flag = "AutoPlaytime" })
	local sell = tab:AddSection({ Title = "Sell", Icon = "banknote", Side = "Left" })
	sell:AddToggle({ Title = "Sell All", Flag = "AutoSellAll" })
	sell:AddSlider({ Title = "Sell All At", Flag = "SellAllAt", Min = 0, Max = 1000, Default = 100, Increment = 1 })
	local shop = tab:AddSection({ Title = "Shop", Icon = "shopping-bag", Side = "Right" })
	shop:AddToggle({ Title = "Buy Rod", Flag = "AutoRods" })
	shop:AddToggle({ Title = "Buy Bait", Flag = "AutoBait" })
	local upgrade = tab:AddSection({ Title = "Upgrade", Icon = "trending-up", Side = "Right" })
	upgrade:AddToggle({ Title = "Treadmill", Flag = "AutoBarbell" })
	upgrade:AddToggle({ Title = "Base", Flag = "AutoPen" })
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

Inventory.listen()

Fishing.guard()
Lifecycle.onCleanup(function()
	if Modules.controller and Modules.controller.setBusyCheck then
		Modules.controller.setBusyCheck(function()
			return false
		end)
	end
end)
Boss.listen()
SubBoss.listen()
Lifecycle.onCleanup(SubBoss.release)

Util.loop(0.03, Automation.cycle)
Util.loop(0.1, function()
	if Settings.on("AutoTrain") then
		Training.boost()
	end
end)
Util.loop(0.05, Boss.step)
Util.loop(0.03, SubBoss.step)
Util.loop(0.3, function()
	if Settings.on("AutoSellAll") then
		Sell.all()
	end
end)
Util.loop(0.3, function()
	if Settings.on("AutoIndex") then
		Rewards.claimIndex()
	end
	if Settings.on("AutoGift") then
		Rewards.claimGift()
	end
	if Settings.on("AutoPlaytime") then
		Rewards.claimPlaytime()
	end
end)
Util.loop(0.3, function()
	if Settings.on("AutoEquipBest") then
		Gear.equipBest()
	end
	if Settings.on("AutoRods") then
		Gear.rods()
	end
	if Settings.on("AutoBait") then
		Gear.baits()
	end
end)
Util.loop(0.3, function()
	if Settings.on("AutoBarbell") then
		Upgrades.barbell()
	end
	if Settings.on("AutoPen") then
		Upgrades.pen()
	end
	if Settings.on("AutoRebirth") then
		Upgrades.rebirth()
	end
end)

Lifecycle.track(player.Idled:Connect(Utility.antiAfk))
Utility.watchErrors()
Util.loop(0.5, Utility.sync)

MX:LoadAutoConfig()
MX:Info("Fish For Sea Animals", "Loaded. Tap the MX button or press INSERT.")
