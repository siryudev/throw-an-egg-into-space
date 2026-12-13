local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local CollectionService = game:GetService("CollectionService")
local Workspace = game:GetService("Workspace")
local UserInputService = game:GetService("UserInputService")
local lp = Players.LocalPlayer

local KEY = "SN_SisengEgg"
local run = (getgenv()[KEY] or 0) + 1
getgenv()[KEY] = run
local stopAt = getgenv().SNStop or 0
local function alive() return getgenv()[KEY] == run and (getgenv().SNStop or 0) == stopAt end

local EggGame = ReplicatedStorage:WaitForChild("EggGame")
local Remotes = EggGame:WaitForChild("Remotes")
local HatchEgg = Remotes:WaitForChild("HatchEgg")
local SellPets = Remotes:WaitForChild("SellPets")
local EquipBestPets = Remotes:WaitForChild("EquipBestPets")
local FreeGift = Remotes:WaitForChild("FreeGift")
local Daily = Remotes:WaitForChild("Daily")
local OfflineEarnings = Remotes:WaitForChild("OfflineEarnings")
local ClaimQuest = Remotes:WaitForChild("ClaimQuest")
local Travel = Remotes:WaitForChild("Travel")

local flags = { farm = false, steal = false, hatch = false, claim = false, speed = false, feedEgg = true, noclip = false }
local speedValue = 50
local farmSpeed = 80 -- studs/s while auto-moving (normal walking, no teleports)
local uiReady = false
local StatusLabel
local ZoneLabel

local function setStatus(text)
	if StatusLabel then pcall(function() StatusLabel:SetText(text) end) end
end

local function setZoneLabel(text)
	if ZoneLabel then pcall(function() ZoneLabel:SetText(text) end) end
end

local function freshHRP()
	local c = lp.Character
	return c and c:FindFirstChild("HumanoidRootPart"), c
end

local function freshHum()
	local c = lp.Character
	return c and c:FindFirstChildOfClass("Humanoid")
end

local rayParams = RaycastParams.new()
rayParams.FilterType = Enum.RaycastFilterType.Exclude
rayParams.FilterDescendantsInstances = { lp.Character or Instance.new("Model") }

local function groundAt(pos, up)
	local hit = Workspace:Raycast(pos + Vector3.new(0, up or 15, 0), Vector3.new(0, -60, 0), rayParams)
	return hit and hit.Position or pos
end

-- ============ ZONE DATA ============

local ZONE_FRUITS = {
	"Apple", "Banana", "Strawberry", "Grapes", "Blackberry", "Pear",
	"Mango", "Pepper", "Pineapple", "Watermelon", "Dragonfruit", "Golden Apple",
	"Golden Pepper", "Starfruit", "Durian", "Crystal Pomegranate", "Spirit Plum",
	"Storm Cherry", "Coral Kiwi", "Ember Fig", "Frost Peach", "Star Coconut",
	"Brass Acorn", "Neon Avocado", "Iron Pinecone",
}

local treeFolder = Workspace:FindFirstChild("Lobby") and Workspace.Lobby:FindFirstChild("TreeZones")

local function zoneFolder(n)
	return treeFolder and treeFolder:FindFirstChild("Zone" .. n)
end

local function zoneFruit(n)
	local f = zoneFolder(n)
	local fr = f and f:GetAttribute("Fruit")
	return typeof(fr) == "string" and fr or ZONE_FRUITS[n] or "?"
end

local function zoneRec(n)
	local zs = Workspace.Lobby:FindFirstChild("ZoneSigns")
	if zs then
		for _, c in zs:GetChildren() do
			if tonumber(c:GetAttribute("Zone")) == n then
				local v = c:GetAttribute("RecommendedForce")
				if v then return tostring(v) end
			end
		end
	end
	local g = Workspace:FindFirstChild("ForceGates") and Workspace.ForceGates:FindFirstChild("ForceGate" .. n)
	local poster = g and g:FindFirstChild("Poster", true)
	local lbl = poster and poster:FindFirstChildWhichIsA("TextLabel", true)
	if lbl then
		local num = lbl.Text:match("%d+%.?%d*[KkMmBbTt]?")
		if num then return num end
	end
	return "?"
end

local zoneOptions = {}
for i = 1, 25 do
	zoneOptions[i] = string.format("Zone %d - %s (rec %s)", i, zoneFruit(i), zoneRec(i))
end

local MUTATIONS = {
	"Gold", "Diamond", "Normal", "Shiny", "Wet", "Electric", "Toxic",
	"Rainbow", "Volcanic", "Dark Matter", "Void", "Divine", "Chocolate",
	"Astral", "Glitched",
}

local chopZone = 1
local fruitFilter = {} -- set of fruit names; empty = any
local mutFilter = {}   -- set of mutation names; empty = any
local feedSlot = 0 -- 0 = any incubator

local function fruitList()
	return ZONE_FRUITS
end

local function zoneLabel()
	local fl = "ANY"
	if next(fruitFilter) then
		local t = {}
		for k in fruitFilter do table.insert(t, k) end
		table.sort(t)
		fl = table.concat(t, ",")
	end
	local ml = "ANY"
	if next(mutFilter) then
		local t = {}
		for k in mutFilter do table.insert(t, k) end
		table.sort(t)
		ml = table.concat(t, ",")
	end
	return string.format("Chop Z%d %s | Loot %s | Mut %s | Egg %s", chopZone, zoneFruit(chopZone), fl, ml,
		feedSlot == 0 and "ANY" or ("#" .. feedSlot))
end

-- ============ MOVEMENT (walk only, no teleports) ============

local function setFarmSpeed(hum, on)
	if not hum then return end
	if on then
		if hum.WalkSpeed ~= farmSpeed then hum.WalkSpeed = farmSpeed end
	else
		if flags.speed then
			if hum.WalkSpeed ~= speedValue then hum.WalkSpeed = speedValue end
		end
	end
end

-- walk to target using Humanoid:MoveTo; returns true when within arriveDist
-- ============ NOCLIP (glitch walk: collisions off, glued to ground) ============

local noclipTarget = nil
local noclipSaved = {}
local lastGroundY = nil
local hoverOffset = 3

local function applyNoclipParts(char, on)
	if not char then return end
	if on then
		for _, p in char:GetDescendants() do
			if p:IsA("BasePart") then
				if noclipSaved[p] == nil then noclipSaved[p] = p.CanCollide end
				p.CanCollide = false
			end
		end
	else
		for p, v in noclipSaved do
			if p.Parent then pcall(function() p.CanCollide = v end) end
		end
		noclipSaved = {}
	end
end

local function enableNoclip()
	local char = lp.Character
	local hrp = char and char:FindFirstChild("HumanoidRootPart")
	if char and hrp then
		local rp = RaycastParams.new()
		rp.FilterType = Enum.RaycastFilterType.Exclude
		rp.FilterDescendantsInstances = { char }
		local hit = Workspace:Raycast(hrp.Position + Vector3.new(0, 2, 0), Vector3.new(0, -80, 0), rp)
		hoverOffset = hit and math.max(1.5, hrp.Position.Y - hit.Position.Y) or 3
		lastGroundY = hit and (hit.Position.Y + hoverOffset) or hrp.Position.Y
	end
end

task.spawn(function()
	local rt = RaycastParams.new()
	rt.FilterType = Enum.RaycastFilterType.Exclude
	while alive() do
		if flags.noclip then
			local char = lp.Character
			local hrp = char and char:FindFirstChild("HumanoidRootPart")
			local hum = char and char:FindFirstChildOfClass("Humanoid")
			if char and hrp and hum and hum.Health > 0 then
				applyNoclipParts(char, true)
				rt.FilterDescendantsInstances = { char }
				local hit = Workspace:Raycast(hrp.Position + Vector3.new(0, 2, 0), Vector3.new(0, -80, 0), rt)
				local speed = (hum.WalkSpeed > 0 and hum.WalkSpeed) or 16
				local moveDir = nil
				if noclipTarget then
					local d = Vector3.new(noclipTarget.X - hrp.Position.X, 0, noclipTarget.Z - hrp.Position.Z)
					if d.Magnitude > 0.5 then
						moveDir = d.Unit
					else
						noclipTarget = nil
					end
				elseif hum.MoveDirection.Magnitude > 0.05 then
					moveDir = hum.MoveDirection.Unit
				end
				local pos = hrp.Position
				if moveDir then
					pos = pos + moveDir * speed * 0.1
				end
				if hit then
					lastGroundY = hit.Position.Y + hoverOffset
					pos = Vector3.new(pos.X, pos.Y + (lastGroundY - pos.Y) * 0.5, pos.Z)
				elseif lastGroundY then
					pos = Vector3.new(pos.X, lastGroundY, pos.Z)
				end
				local look = moveDir or hrp.CFrame.LookVector
				hrp.CFrame = CFrame.lookAt(pos, pos + look)
				hrp.AssemblyLinearVelocity = Vector3.zero
				hrp.AssemblyAngularVelocity = Vector3.zero
			end
			task.wait(0.1)
		else
			if next(noclipSaved) ~= nil then applyNoclipParts(lp.Character, false) end
			noclipTarget = nil
			task.wait(0.3)
		end
	end
end)

local function walkTo(hrp, target, arriveDist, timeout)
	local hum = freshHum()
	if not (hum and hrp) then return false end
	arriveDist = arriveDist or 8
	timeout = timeout or 45
	local t0 = os.clock()
	while alive() do
		local d = Vector3.new(target.X - hrp.Position.X, 0, target.Z - hrp.Position.Z).Magnitude
		if d <= arriveDist then
			noclipTarget = nil
			pcall(function() hum:MoveTo(hrp.Position) end)
			return true
		end
		if os.clock() - t0 > timeout then
			noclipTarget = nil
			pcall(function() hum:MoveTo(hrp.Position) end)
			return false
		end
		setFarmSpeed(hum, true)
		noclipTarget = target
		pcall(function() hum:MoveTo(target) end)
		task.wait(0.3)
	end
	return false
end

-- ============ FARM STATE MACHINE ============
-- idle -> travel -> goto -> chop -> collect -> runhome -> feed -> cooldown

local farm = { phase = "idle", phaseAt = 0, targetTree = nil, mode = "farm", swingAt = 0, lastHp = nil, stallAt = nil, feedTries = 0, treesPos = nil, midSince = nil }

local function isAxeTool(t)
	return t and t:IsA("Tool") and CollectionService:HasTag(t, "EggGameAxe")
end

local function ensureAxe(char)
	if isAxeTool(char:FindFirstChildOfClass("Tool")) then return true end
	local bp = lp:FindFirstChildOfClass("Backpack")
	local hum = char:FindFirstChildOfClass("Humanoid")
	if not (bp and hum and hum.Health > 0) then return false end
	for _, t in bp:GetChildren() do
		if isAxeTool(t) then hum:EquipTool(t) return true end
	end
	for _, t in char:GetChildren() do
		if isAxeTool(t) then hum:EquipTool(t) return true end
	end
	return false
end

local function treePos(model)
	local ok, pivot = pcall(function() return model:GetPivot() end)
	if not ok or not pivot then return nil end
	return groundAt(pivot.Position)
end

local function standingInZone(n)
	local out = {}
	local t = zoneFolder(n) and zoneFolder(n):FindFirstChild("Trees")
	if t then
		for _, m in t:GetChildren() do
			if m:IsA("Model") and m:GetAttribute("State") == "Standing" then
				local pos = treePos(m)
				if pos then table.insert(out, { model = m, pos = pos }) end
			end
		end
	end
	return out
end

local function nearestStanding(hrpPos, n)
	local best, bd = nil, 1e9
	for _, t in standingInZone(n) do
		local d = (Vector3.new(t.pos.X, 0, t.pos.Z) - Vector3.new(hrpPos.X, 0, hrpPos.Z)).Magnitude
		if d < bd then best, bd = t, d end
	end
	return best, bd
end

local function myCarried()
	return lp:GetAttribute("CarriedFruit")
end

local function fruitTool()
	local c = lp.Character
	local t = c and c:FindFirstChildOfClass("Tool")
	if t and typeof(t:GetAttribute("Fruit")) == "string" then return t end
	return nil
end

local function plotPos()
	local plotId = lp:GetAttribute("PlotId")
	local plots = Workspace:FindFirstChild("Plots")
	local plot = plots and plotId and plots:FindFirstChild("Plot" .. tostring(plotId))
	if plot then
		local plate = plot:FindFirstChild("Plate")
		if plate and plate:IsA("BasePart") then return groundAt(plate.Position) end
		local ok, piv = pcall(function() return plot:GetPivot() end)
		if ok and piv then return groundAt(piv.Position) end
	end
	return Vector3.new(-209, 3, -64)
end

local function ownPlot()
	local plotId = lp:GetAttribute("PlotId")
	local plots = Workspace:FindFirstChild("Plots")
	return plots and plotId and plots:FindFirstChild("Plot" .. tostring(plotId))
end

local function fruitWanted(name)
	if not next(fruitFilter) then return true end
	return fruitFilter[name] == true
end

local function mutWanted(mut)
	if not next(mutFilter) then return true end
	return mutFilter[mut] == true
end

-- all ground fruits matching the filter, best price first then nearest
local function lootFruits(hrpPos)
	local gf = Workspace:FindFirstChild("GroundFruits")
	local out = {}
	if not gf then return out end
	for _, m in gf:GetChildren() do
		if m:IsA("Model") then
			local fname = m:GetAttribute("Fruit") or m.Name
			local mut = m:GetAttribute("Mutation") or "Normal"
			if fruitWanted(fname) and mutWanted(mut) then
				local ok, piv = pcall(function() return m:GetPivot() end)
				local prompt = m:FindFirstChild("BuyPrompt", true) or m:FindFirstChildWhichIsA("ProximityPrompt", true)
				if ok and piv and prompt then
					local price = tonumber(m:GetAttribute("Price")) or 0
					local d = (Vector3.new(piv.Position.X, 0, piv.Position.Z) - Vector3.new(hrpPos.X, 0, hrpPos.Z)).Magnitude
					table.insert(out, { m = m, pos = piv.Position, prompt = prompt, d = d, price = price, fname = fname })
				end
			end
		end
	end
	table.sort(out, function(a, b)
		if a.price ~= b.price then return a.price > b.price end
		return a.d < b.d
	end)
	return out
end

local function grabFruit(hrp, c)
	-- walk to the fruit (MoveTo handles pathing), then trigger prompt
	walkTo(hrp, c.pos, 6, math.max(20, c.d / farmSpeed + 15))
	local d = Vector3.new(c.pos.X - hrp.Position.X, 0, c.pos.Z - hrp.Position.Z).Magnitude
	if d > 9 then return false end
	task.wait(0.2)
	if fireproximityprompt then
		pcall(fireproximityprompt, c.prompt)
	else
		pcall(function() c.prompt:InputHoldBegin() end)
		task.wait(0.6)
		pcall(function() c.prompt:InputHoldEnd() end)
	end
	task.wait(0.7)
	return myCarried() ~= nil
end

local function collectPhase(hrp)
	if myCarried() ~= nil then return end
	local cands = lootFruits(hrp.Position)
	for i = 1, math.min(8, #cands) do
		local c = cands[i]
		if not c.m.Parent then continue end
		setStatus(string.format("grabbing %s $%d (%.0f studs)", c.fname, c.price, c.d))
		if grabFruit(hrp, c) then
			print("[SN] picked up", c.m.Name)
			return
		end
	end
end

local function feedTarget()
	local plot = ownPlot()
	local inc = plot and plot:FindFirstChild("Incubators")
	if not inc then return nil end
	for _, i in inc:GetChildren() do
		local slot = tonumber(i.Name:match("%d+")) or tonumber(i:GetAttribute("Slot"))
		if (feedSlot == 0 or slot == feedSlot)
			and i:GetAttribute("EggInside") == true
			and i:GetAttribute("OwnerUserId") == lp.UserId then
			local p = i:FindFirstChild("EggPrompt", true)
			if p then
				local att = p.Parent
				local pos = att and (att:IsA("Attachment") and att.WorldPosition or (att:IsA("BasePart") and att.Position))
				if pos then return { prompt = p, pos = pos, inc = i } end
			end
		end
	end
	return nil
end

local function farmStep()
	local hrp, char = freshHRP()
	local hum = freshHum()
	if not (hrp and char and hum and hum.Health > 0) then return end
	local now = os.clock()
	local active = flags.farm or flags.steal

	if not active then
		farm.phase = "idle"
		farm.treesPos = nil
		farm.midSince = nil
		return
	end

	if farm.phase == "goto" or farm.phase == "chop" then
		if now - farm.swingAt > 4 then
			farm.swingAt = now
			lp:SetAttribute("AutoSwing", true)
		end
		ensureAxe(char)
	end

	if farm.phase == "idle" then
		farm.phase = "travel"
		farm.phaseAt = now
		farm.mode = flags.farm and "farm" or "steal"
		farm.targetTree = nil
		pcall(function() Travel:FireServer("Trees") end)
		setStatus("traveling to trees...")
		return
	elseif farm.phase == "travel" then
		if now - farm.phaseAt > 3 then
			farm.phase = "goto"
			local hrp2 = freshHRP()
			if hrp2 then farm.treesPos = hrp2.Position end
		end
		return
	elseif farm.phase == "goto" then
		if farm.mode == "farm" then
			local t = nearestStanding(hrp.Position, chopZone)
			if not t then farm.phase = "collect" return end
			setStatus(string.format("walking to tree Z%d %s", chopZone, zoneFruit(chopZone)))
			walkTo(hrp, t.pos, 9, 60)
			farm.phase = "chop"
			farm.phaseAt = now
			farm.targetTree = t.model
			farm.lastHp = nil
			farm.stallAt = nil
		else
			local cands = lootFruits(hrp.Position)
			if #cands == 0 then farm.phase = "cooldown" farm.phaseAt = now return end
			setStatus("walking to fruit " .. cands[1].fname)
			walkTo(hrp, cands[1].pos, 7, 60)
			farm.phase = "collect"
		end
		return
	elseif farm.phase == "chop" then
		local t = farm.targetTree
		local aliveTree = t and t.Parent and t:GetAttribute("State") == "Standing"
		if not aliveTree then
			farm.phase = "collect"
			return
		end
		local hp = t:GetAttribute("Health")
		if hp ~= farm.lastHp then
			farm.lastHp = hp
			farm.stallAt = now
		elseif farm.stallAt and now - farm.stallAt > 25 then
			local nxt = nearestStanding(hrp.Position, chopZone)
			if nxt and nxt.model ~= t then
				farm.targetTree = nxt.model
				farm.lastHp = nil
				farm.stallAt = now
				farm.phaseAt = now
			else
				farm.phase = "collect"
				return
			end
		end
		-- stay close to the tree
		local pos = treePos(t)
		if pos then
			local d = Vector3.new(pos.X - hrp.Position.X, 0, pos.Z - hrp.Position.Z).Magnitude
			if d > 12 then walkTo(hrp, pos, 9, 15) end
		end
		setStatus(string.format("chopping Z%d %s hp=%s", chopZone, zoneFruit(chopZone), tostring(hp)))
		if now - farm.phaseAt > 120 then farm.phase = "collect" end
		task.wait(0.6)
		return
	elseif farm.phase == "collect" then
		setStatus("looking for fruit to grab...")
		collectPhase(hrp)
		farm.phase = "runhome"
		farm.phaseAt = now
		farm.midSince = nil
		return
	elseif farm.phase == "runhome" then
		if myCarried() == nil then
			farm.phase = "feed"
			farm.phaseAt = now
			farm.midSince = nil
			pcall(function() Travel:FireServer("Base") end)
			return
		end
		-- head for the trees-middle hub first (short walk, safe strip);
		-- once the fruit secures there we Travel "Base" instead of walking home.
		-- if it still hasn't secured after ~4s at the middle, walk to the plot.
		local mid = farm.treesPos
		local target, ad = plotPos(), 10
		if mid then
			local dm = Vector3.new(mid.X - hrp.Position.X, 0, mid.Z - hrp.Position.Z).Magnitude
			if dm >= 18 then
				target, ad = mid, 15
				farm.midSince = nil
			elseif not farm.midSince then
				farm.midSince = now
			elseif now - farm.midSince <= 4 then
				target, ad = mid, 15
			end
		end
		local d = Vector3.new(target.X - hrp.Position.X, 0, target.Z - hrp.Position.Z).Magnitude
		setStatus(string.format("running to safe zone with %s (%.0f studs)", tostring(myCarried()), d))
		walkTo(hrp, target, ad, 20)
		if now - farm.phaseAt > 180 then
			farm.phase = "cooldown"
			farm.phaseAt = now
			farm.midSince = nil
		end
		return
	elseif farm.phase == "feed" then
		if not flags.feedEgg then
			farm.phase = "cooldown"
			farm.phaseAt = now
			return
		end
		local tool = fruitTool()
		if not tool then
			setStatus("no fruit to feed - cooling down")
			farm.phase = "cooldown"
			farm.phaseAt = now
			return
		end
		local ft = feedTarget()
		if not ft then
			setStatus("no egg in incubator - cooling down")
			farm.phase = "cooldown"
			farm.phaseAt = now
			return
		end
		setStatus(string.format("feeding egg #%s with %s", tostring(feedSlot == 0 and "any" or feedSlot), tool.Name))
		walkTo(hrp, ft.pos, 8, 30)
		local d = Vector3.new(ft.pos.X - hrp.Position.X, ft.pos.Y - hrp.Position.Y, ft.pos.Z - hrp.Position.Z).Magnitude
		if d <= 11 then
			if fireproximityprompt then
				pcall(fireproximityprompt, ft.prompt)
			else
				pcall(function() ft.prompt:InputHoldBegin() end)
				task.wait(2.2)
				pcall(function() ft.prompt:InputHoldEnd() end)
			end
			task.wait(1.2)
			if fruitTool() == nil then
				print("[SN] fed egg with", tool.Name)
				farm.phase = "cooldown"
				farm.phaseAt = now
			else
				farm.feedTries = (farm.feedTries or 0) + 1
				if farm.feedTries >= 3 then
					farm.feedTries = 0
					farm.phase = "cooldown"
					farm.phaseAt = now
				end
			end
		else
			farm.phase = "cooldown"
			farm.phaseAt = now
		end
		if now - farm.phaseAt > 60 then
			farm.phase = "cooldown"
			farm.phaseAt = now
			farm.feedTries = 0
		end
		return
	elseif farm.phase == "cooldown" then
		if now - farm.phaseAt > 8 then farm.phase = "idle" farm.feedTries = 0 end
		setStatus("cooldown")
		task.wait(0.5)
		return
	end
end

-- ============ AUTO HATCH ============

local hatchCooldown = {}
local function hatchStep()
	local hrp, char = freshHRP()
	local hum = freshHum()
	if not (hrp and char and hum and hum.Health > 0) then return end
	if not char:FindFirstChildOfClass("Tool") then return end
	local plotId = lp:GetAttribute("PlotId")
	local plots = Workspace:FindFirstChild("Plots")
	local plot = plots and plotId and plots:FindFirstChild("Plot" .. tostring(plotId))
	local eggs = plot and plot:FindFirstChild("Eggs")
	if not eggs then return end
	for _, egg in eggs:GetChildren() do
		if egg:IsA("Model")
			and egg:GetAttribute("OwnerUserId") == lp.UserId
			and egg:GetAttribute("Ready") == true
			and typeof(egg:GetAttribute("EggId")) == "string" then
			local id = egg:GetAttribute("EggId")
			local last = hatchCooldown[id] or 0
			if os.clock() - last > 5 then
				hatchCooldown[id] = os.clock()
				local ok, pivot = pcall(function() return egg:GetPivot() end)
				if ok and pivot then
					local gp = groundAt(pivot.Position)
					hrp.CFrame = CFrame.new(gp + Vector3.new(5, 3, 0), gp)
					task.wait(0.4)
				end
				pcall(function() HatchEgg:FireServer(id) end)
				print("[SN] hatch fired:", id)
				return
			end
		end
	end
end

-- ============ CLAIM ALL ============

local claimCount = 0
local function claimAll()
	local n = 0
	if lp:GetAttribute("FreeGiftClaimed") ~= true then
		pcall(function() FreeGift:FireServer("claim") n += 1 end)
	end
	pcall(function()
		local r = Daily:InvokeServer("claim")
		if r ~= nil then n += 1 end
	end)
	pcall(function() OfflineEarnings:FireServer("claim") n += 1 end)
	local quests = lp:GetAttribute("Quests")
	if type(quests) == "table" then
		for _, q in quests do
			if type(q) == "table" and q.done == true and typeof(q.id) == "string" then
				pcall(function() ClaimQuest:FireServer(q.id) n += 1 end)
			end
		end
	end
	claimCount += n
	print("[SN] claimAll fired", n, "calls")
	return n
end

-- ============ MAIN LOOPS ============

task.spawn(function()
	while alive() do
		if flags.farm or flags.steal or flags.hatch then
			pcall(function()
				farmStep()
				if flags.hatch then hatchStep() end
			end)
			task.wait(0.3)
		else
			task.wait(0.4)
		end
	end
end)

task.spawn(function()
	while alive() do
		if flags.claim then
			pcall(claimAll)
			task.wait(90)
		else
			task.wait(1)
		end
	end
end)

task.spawn(function()
	while alive() do
		if flags.speed then
			local hum = freshHum()
			if hum and hum.WalkSpeed ~= speedValue then hum.WalkSpeed = speedValue end
		end
		local pe = lp:GetAttribute("PenEggs")
		setStatus(string.format("$%s | hatched %s | eggs %d | claims %d | carried %s | %s",
			tostring(lp:GetAttribute("CashEarned")), tostring(lp:GetAttribute("Hatched")),
			type(pe) == "table" and #pe or 0, claimCount,
			tostring(myCarried() or "-"), farm.phase))
		task.wait(1)
	end
end)

-- ============ UI ============

local function statusLine()
	local pe = lp:GetAttribute("PenEggs")
	return string.format("$%s | Hatched %s | Claims %d | Carried %s",
		tostring(lp:GetAttribute("CashEarned")), tostring(lp:GetAttribute("Hatched")), claimCount, tostring(myCarried() or "-"))
end

local SAKURA = {
	Background = Color3.fromRGB(28, 10, 22),
	Sidebar = Color3.fromRGB(38, 14, 30),
	Element = Color3.fromRGB(52, 20, 40),
	ElementHover = Color3.fromRGB(70, 28, 54),
	Well = Color3.fromRGB(20, 8, 16),
	Text = Color3.fromRGB(255, 232, 240),
	SubText = Color3.fromRGB(240, 170, 195),
	Accent = Color3.fromRGB(255, 135, 175),
	Switch = Color3.fromRGB(255, 135, 175),
	Glass = 0.12,
}

local function fruitOptions()
	local o = { "Any fruit" }
	for i, f in fruitList() do
		o[i + 1] = f
	end
	return o
end

local function eggOptions()
	return { "Any egg", "Incubator 1", "Incubator 2", "Incubator 3", "Incubator 4" }
end

local function mutOptions()
	local o = { "Any mutation" }
	for i, m in MUTATIONS do
		o[i + 1] = m
	end
	return o
end

local function buildSNUI(SN)
	local Window = SN:CreateWindow({
		Title = "SISENG",
		Subtitle = "Chop a Tree",
		Theme = SAKURA,
		ConfigFolder = "SisengEgg",
		AutoSave = true,
	})
	-- ============ FARM PAGE ============
	local Tab = Window:CreateTab({ Name = "Farm", Icon = "tree" })
	local Sec = Tab:CreateSection("Chop Zone")

	Sec:CreateDropdown({
		Name = "Chop Zone",
		Options = zoneOptions,
		Default = zoneOptions[1],
		Multi = false,
		Flag = "ChopZone",
		Callback = function(v)
			for i, o in zoneOptions do
				if o == v then chopZone = i break end
			end
			setZoneLabel(zoneLabel())
		end,
	})
	ZoneLabel = Sec:CreateLabel("Zone: " .. zoneLabel())

	Sec:CreateToggle({
		Name = "Auto Farm (1 tree -> fruit -> feed egg)",
		Default = false,
		Flag = "AutoFarm",
		Callback = function(on)
			flags.farm = on
			if on then farm.phase = "idle" end
		end,
	})

	local SecX = Tab:CreateSection("Extras")
	SecX:CreateToggle({
		Name = "Auto Claim Rewards",
		Default = false,
		Flag = "AutoClaim",
		Callback = function(on) flags.claim = on if on then task.spawn(claimAll) end end,
	})
	SecX:CreateButton({ Name = "Claim All Now", Callback = function() task.spawn(claimAll) end })
	SecX:CreateButton({ Name = "Sell All Pets", Callback = function()
		task.spawn(function() pcall(function() SellPets:FireServer("All") end) print("[SN] SellPets All fired") end)
	end })
	SecX:CreateButton({ Name = "Equip Best Pets", Callback = function()
		task.spawn(function() pcall(function() EquipBestPets:FireServer() end) print("[SN] EquipBestPets fired") end)
	end })

	-- ============ STEAL PAGE ============
	local Tab2 = Window:CreateTab({ Name = "Steal", Icon = "hand" })
	local Sec2 = Tab2:CreateSection("Loot Others' Drops")

	Sec2:CreateDropdown({
		Name = "Fruits to Grab (multi)",
		Options = fruitOptions(),
		Default = {},
		Multi = true,
		Flag = "FruitFilter",
		Callback = function(v)
			fruitFilter = {}
			if type(v) == "table" then
				for _, name in v do
					if name ~= "Any fruit" then fruitFilter[name] = true end
				end
			elseif type(v) == "string" and v ~= "Any fruit" then
				fruitFilter[v] = true
			end
			setZoneLabel(zoneLabel())
		end,
	})
	Sec2:CreateDropdown({
		Name = "Mutations to Grab (multi)",
		Options = mutOptions(),
		Default = {},
		Multi = true,
		Flag = "MutFilter",
		Callback = function(v)
			mutFilter = {}
			if type(v) == "table" then
				for _, name in v do
					if name ~= "Any mutation" then mutFilter[name] = true end
				end
			elseif type(v) == "string" and v ~= "Any mutation" then
				mutFilter[v] = true
			end
			setZoneLabel(zoneLabel())
		end,
	})
	Sec2:CreateToggle({
		Name = "Fruit Steal (grab drops, no chop)",
		Default = false,
		Flag = "FruitSteal",
		Callback = function(on)
			flags.steal = on
			if on then farm.phase = "idle" end
		end,
	})
	Sec2:CreateParagraph({
		Title = "Note",
		Content = "Grabs dropped fruit from ANY player. Highest price fruit first. Pick fruits above to filter - empty = any fruit.",
	})

	-- ============ PLAYER PAGE ============
	local Tab3 = Window:CreateTab({ Name = "Player", Icon = "user" })
	local Sec3 = Tab3:CreateSection("Movement")

	Sec3:CreateToggle({
		Name = "Noclip (walk through walls)",
		Default = false,
		Flag = "Noclip",
		Callback = function(on)
			flags.noclip = on
			if on then enableNoclip() end
		end,
	})
	Sec3:CreateToggle({
		Name = "WalkSpeed",
		Default = false,
		Flag = "Speed",
		Callback = function(on) flags.speed = on end,
	})
	Sec3:CreateSlider({
		Name = "Speed", Min = 16, Max = 200, Default = 50, Step = 1,
		Suffix = "", Flag = "SpeedVal",
		Callback = function(n) speedValue = n end,
	})
	Sec3:CreateParagraph({
		Title = "Noclip",
		Content = "Turns off character collisions and glues you to ground height - walk through fences/walls with WASD or while farming. Speed while noclipping = your WalkSpeed.",
	})

	-- ============ FEED EGG PAGE ============
	local Tab4 = Window:CreateTab({ Name = "Feed Egg", Icon = "egg" })
	local Sec4 = Tab4:CreateSection("Incubator")

	Sec4:CreateDropdown({
		Name = "Feed Egg",
		Options = eggOptions(),
		Default = "Any egg",
		Multi = false,
		Flag = "FeedSlot",
		Callback = function(v)
			for i, o in eggOptions() do
				if o == v then feedSlot = i - 1 break end
			end
			setZoneLabel(zoneLabel())
		end,
	})
	Sec4:CreateToggle({
		Name = "Feed Egg After Pickup",
		Default = true,
		Flag = "FeedEgg",
		Callback = function(on) flags.feedEgg = on end,
	})
	Sec4:CreateToggle({
		Name = "Auto Hatch Ready Eggs",
		Default = false,
		Flag = "AutoHatch",
		Callback = function(on) flags.hatch = on end,
	})
	Sec4:CreateParagraph({
		Title = "How it works",
		Content = "Auto Farm chops ONE tree in the Chop Zone, walks to the best dropped fruit (highest price first, filtered by your fruit picks), runs to the trees-middle safe zone until it secures, teleports to Base via Travel, then feeds your chosen incubator egg. Fruit Steal skips chopping.",
	})

	StatusLabel = Sec4:CreateLabel(statusLine())

	Window:LoadConfig()
	uiReady = true
end

-- ============ FALLBACK UI ============

local ACCENT = Color3.fromRGB(255, 135, 175)
local OFF = Color3.fromRGB(52, 20, 40)
local PANEL_BG = Color3.fromRGB(28, 10, 22)
local TITLE_BG = Color3.fromRGB(38, 14, 30)
local TXT = Color3.fromRGB(255, 232, 240)
local SUB = Color3.fromRGB(240, 170, 195)

local function buildFallbackUI()
	local pg = lp:WaitForChild("PlayerGui")
	local old = pg:FindFirstChild("SisengUI")
	if old then old:Destroy() end
	local gui = Instance.new("ScreenGui")
	gui.Name = "SisengUI"
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 999
	gui.Parent = pg
	local frame = Instance.new("Frame")
	frame.Name = "Panel"
	frame.Size = UDim2.new(0, 290, 0, 532)
	frame.Position = UDim2.new(0.5, -145, 0.5, -266)
	frame.BackgroundColor3 = PANEL_BG
	frame.BorderSizePixel = 0
	frame.Active = true
	frame.Parent = gui
	Instance.new("UICorner", frame).CornerRadius = UDim.new(0, 10)
	local title = Instance.new("TextLabel")
	title.Size = UDim2.new(1, 0, 0, 34)
	title.BackgroundColor3 = TITLE_BG
	title.Text = "SISENG"
	title.TextColor3 = ACCENT
	title.Font = Enum.Font.GothamBold
	title.TextSize = 16
	title.Parent = frame
	Instance.new("UICorner", title).CornerRadius = UDim.new(0, 10)
	local dragging, dragStart, startPos = false, nil, nil
	title.InputBegan:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			dragging = true
			dragStart = input.Position
			startPos = frame.Position
		end
	end)
	UserInputService.InputChanged:Connect(function(input)
		if dragging and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
			local d = input.Position - dragStart
			frame.Position = UDim2.new(startPos.X.Scale, startPos.X.Offset + d.X, startPos.Y.Scale, startPos.Y.Offset + d.Y)
		end
	end)
	UserInputService.InputEnded:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			dragging = false
		end
	end)
	local y = 42
	local function mkBtn(text, cb, w)
		local b = Instance.new("TextButton")
		b.Size = UDim2.new(w or 0.86, 0, 0, 28)
		b.Position = UDim2.new((1 - (w or 0.86)) / 2, 0, 0, y)
		b.BackgroundColor3 = OFF
		b.Text = text
		b.TextColor3 = TXT
		b.Font = Enum.Font.GothamBold
		b.TextSize = 11
		b.Parent = frame
		Instance.new("UICorner", b).CornerRadius = UDim.new(0, 8)
		b.MouseButton1Click:Connect(cb)
		y += 32
		return b
	end
	local function toggleBtn(text, get, set)
		local b = mkBtn(text .. ": OFF", function()
			set(not get())
			b.Text = text .. (get() and ": ON" or ": OFF")
			b.BackgroundColor3 = get() and ACCENT or OFF
		end)
		return b
	end

	local function cycleRow(title, getLabel, onClick)
		local zl = Instance.new("TextLabel")
		zl.Size = UDim2.new(0.66, 0, 0, 28)
		zl.Position = UDim2.new(0.03, 0, 0, y)
		zl.BackgroundColor3 = OFF
		zl.TextColor3 = TXT
		zl.Font = Enum.Font.GothamBold
		zl.TextSize = 10
		zl.Text = title .. " " .. getLabel()
		zl.Parent = frame
		Instance.new("UICorner", zl).CornerRadius = UDim.new(0, 8)
		local b = Instance.new("TextButton")
		b.Size = UDim2.new(0.24, 0, 0, 28)
		b.Position = UDim2.new(0.72, 0, 0, y)
		b.BackgroundColor3 = OFF
		b.Text = "CHANGE"
		b.TextColor3 = TXT
		b.Font = Enum.Font.GothamBold
		b.TextSize = 10
		b.Parent = frame
		Instance.new("UICorner", b).CornerRadius = UDim.new(0, 8)
		b.MouseButton1Click:Connect(function()
			onClick()
			zl.Text = title .. " " .. getLabel()
			setZoneLabel(zoneLabel())
		end)
		y += 32
	end

	cycleRow("CHOP:", function() return "Z" .. chopZone .. " " .. zoneFruit(chopZone) end, function()
		chopZone = chopZone % 25 + 1
	end)
	local fruitCycle = 0 -- 0 = any, 1..25 = fruit
	local mutCycle = 0   -- 0 = any, 1..15 = mutation
	cycleRow("FRUIT:", function()
		if fruitCycle == 0 then return "ANY" end
		return fruitList()[fruitCycle]
	end, function()
		fruitCycle = (fruitCycle + 1) % 26
		fruitFilter = {}
		if fruitCycle > 0 then fruitFilter[fruitList()[fruitCycle]] = true end
	end)
	cycleRow("MUT:", function()
		if mutCycle == 0 then return "ANY" end
		return MUTATIONS[mutCycle]
	end, function()
		mutCycle = (mutCycle + 1) % 16
		mutFilter = {}
		if mutCycle > 0 then mutFilter[MUTATIONS[mutCycle]] = true end
	end)
	cycleRow("EGG:", function() return feedSlot == 0 and "ANY" or ("INC " .. feedSlot) end, function()
		feedSlot = (feedSlot + 1) % 5
	end)

	toggleBtn("Auto Farm", function() return flags.farm end, function(v)
		flags.farm = v
		if v then farm.phase = "idle" end
	end)
	toggleBtn("Fruit Steal", function() return flags.steal end, function(v)
		flags.steal = v
		if v then farm.phase = "idle" end
	end)
	toggleBtn("Feed Egg", function() return flags.feedEgg end, function(v) flags.feedEgg = v end)
	toggleBtn("Auto Hatch", function() return flags.hatch end, function(v) flags.hatch = v end)
	toggleBtn("Auto Claim", function() return flags.claim end, function(v) flags.claim = v if v then task.spawn(claimAll) end end)
	toggleBtn("Noclip", function() return flags.noclip end, function(v)
		flags.noclip = v
		if v then enableNoclip() end
	end)
	toggleBtn("WalkSpeed", function() return flags.speed end, function(v) flags.speed = v end)
	mkBtn("Claim All Now", function() task.spawn(claimAll) end)
	mkBtn("Sell All Pets", function() task.spawn(function() pcall(function() SellPets:FireServer("All") end) end) end)
	mkBtn("Equip Best Pets", function() task.spawn(function() pcall(function() EquipBestPets:FireServer() end) end) end)

	local stat = Instance.new("TextLabel")
	stat.Size = UDim2.new(0.9, 0, 0, 44)
	stat.Position = UDim2.new(0.05, 0, 0, y + 4)
	stat.BackgroundTransparency = 1
	stat.TextColor3 = SUB
	stat.Font = Enum.Font.Gotham
	stat.TextSize = 11
	stat.TextWrapped = true
	stat.Text = "loading..."
	stat.Parent = frame
	StatusLabel = { SetText = function(_, t) stat.Text = t end }
	uiReady = true
end

UserInputService.InputBegan:Connect(function(input, gpe)
	if gpe then return end
	if input.KeyCode == Enum.KeyCode.RightShift then
		local gui = lp.PlayerGui:FindFirstChild("SisengUI")
		local panel = gui and gui:FindFirstChild("Panel")
		if panel then panel.Visible = not panel.Visible end
	end
end)

-- UI loads async so a slow HttpGet can never freeze the executor queue
task.spawn(function()
	local ok, src = pcall(function()
		return game:HttpGet("https://scriptnow.net/ui/v1.luau")
	end)
	if ok and type(src) == "string" and #src > 100 then
		local f = loadstring(src)
		if f then
			local sn = f()
			if sn and alive() and not uiReady then
				pcall(buildSNUI, sn)
			end
		end
	end
end)

task.delay(15, function()
	if alive() and not uiReady then
		pcall(buildFallbackUI)
	end
end)
