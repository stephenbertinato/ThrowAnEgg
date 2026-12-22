--[[
	Throw An Egg Into Space! — automation script
	UI: Fluent Revamped (https://github.com/ActualMasterOogway/Fluent-Renewed)
--]]

local VERSION = "1.2.0"
local RAW_URL = "https://raw.githubusercontent.com/stephenbertinato/ThrowAnEgg/main/ThrowAnEgg.luau"

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local HttpService = game:GetService("HttpService")
local UserInputService = game:GetService("UserInputService")

local LP = Players.LocalPlayer
local RS = game:GetService("ReplicatedStorage")
local TC = LP.PlayerScripts:WaitForChild("TossClient")

local State = require(TC.State)
local Toss = require(TC.Toss)
local ThrowMeter = require(TC.ThrowMeter)
local Config = require(RS.Shared.Config)
local Net = require(RS.Shared.Net)
local Trails = require(RS.Shared.Trails)
local Presents = require(RS.Shared.Presents)
local Advent = require(RS.Shared.Advent)
local Quests = require(RS.Shared.Quests)
local FreeEgg = require(RS.Shared.FreeEgg)
local PlayGifts = require(RS.Shared.PlayGifts)
local WeekPass = require(RS.Shared.WeekPass)
local Passes = require(RS.Shared.Passes)

-- remove stale screens from earlier loads of this script
pcall(function()
	local hui = gethui()
	for _, c in ipairs(hui:GetChildren()) do
		if c.Name == "FluentRenewed_Throw An Egg Into Space!" or c.Name == "Fluent Renewed Base GUI" then
			c:Destroy()
		end
	end
end)

local Fluent = loadstring(game:HttpGetAsync("https://github.com/ActualMasterOogway/Fluent-Renewed/releases/latest/download/Fluent.luau", true))()
if not Fluent then
	error("Failed to load Fluent Revamped")
end

-- ============================================================================
-- Settings
-- ============================================================================

local S = {
	autoThrow = false,
	clickPetLuck = false,
	autoTrain = false,
	clickTrainSpeed = false,
	equipBest = false,
	sellPets = false,
	indexCollector = false,
	buySlots = false,
	freeRewards = false,
	skipHatch = true,
	antiAfk = false,
	autoDismiss = true,
	speedOn = false,
	speedValue = 32,
	flyOn = false,
	flySpeed = 60,
	noclip = false,
	infJump = false,
	claimIndex = false,
	claimQuests = false,
	claimAdvent = false,
	claimPresents = false,
	upgradeBar = false,
	upgradeTrails = false,
	trailTeleport = true,
	useSuperLucky = false,
	luckyEvents = { "Meteor" },
	webhookUrl = "",
	webhookOdds = 1e9,
	schedulerOn = false,
	blocks = {},
}

-- reload helper: running the script again keeps the toggles and the scheduler blocks of the copy that
-- is already running (a loader can also pass them in __ThrowAnEggKeep)
-- (must run before the UI is built: every toggle takes Default = S.<name>)
do
	local old = getgenv().__ThrowAnEgg
	local keep = getgenv().__ThrowAnEggKeep
	if type(keep) ~= "table" and type(old) == "table" and type(old.S) == "table" then
		keep = {}
		for k, v in pairs(old.S) do
			if type(v) == "boolean" then
				keep[k] = v
			end
		end
		if type(old.S.blocks) == "table" then
			local blocks = {}
			for i, b in ipairs(old.S.blocks) do
				if type(b) == "table" then
					blocks[i] = { mode = b.mode, minutes = b.minutes }
				end
			end
			keep.blocks = blocks
		end
	end
	getgenv().__ThrowAnEggKeep = nil
	if type(keep) == "table" then
		for k, v in pairs(keep) do
			if type(S[k]) == "boolean" and type(v) == "boolean" then
				S[k] = v
			elseif k == "blocks" and type(v) == "table" then
				local blocks = {}
				for i, b in ipairs(v) do
					if type(b) == "table" and (b.mode == "Throw" or b.mode == "Train") then
						blocks[i] = { mode = b.mode, minutes = math.max(1, math.min(120, math.floor(tonumber(b.minutes) or 1))) }
					end
				end
				S.blocks = blocks
			end
		end
	end
	if type(old) == "table" and type(old.unload) == "function" then
		pcall(old.unload)
	end
end

local SCHED = { index = nil, endsAt = 0, mode = nil }

local function schedMode()
	if S.schedulerOn and #S.blocks > 0 then
		return SCHED.mode
	end
	return nil
end

local function allowThrow()
	local m = schedMode()
	return m == nil or m == "Throw"
end

local function allowTrain()
	local m = schedMode()
	return m == nil or m == "Train"
end

local function wantsThrow()
	local m = schedMode()
	if m == "Train" then
		return false
	end
	if m == "Throw" then
		return true
	end
	return S.autoThrow or S.indexCollector
end

local function wantsTrain()
	local m = schedMode()
	if m == "Train" then
		return true
	end
	if m == "Throw" then
		return false
	end
	return S.autoTrain
end

local function wantsTrainSpeed()
	return S.clickTrainSpeed or schedMode() == "Train"
end

-- ============================================================================
-- Small helpers
-- ============================================================================

local function data()
	return State.data
end

local SUFFIX = { "K", "M", "B", "T", "Qa", "Qi", "Sx", "Sp", "Oc", "No", "Dc", "Ud", "Dd", "Td", "Qad", "Qid", "Sxd", "Spd", "Ocd", "Nod", "Vg" }

local function bigText(n)
	n = tonumber(n) or 0
	if n < 1000 then
		return tostring(math.floor(n))
	end
	local i = 0
	while n >= 1000 and i < #SUFFIX do
		n = n / 1000
		i = i + 1
	end
	if n >= 1000 then
		return string.format("%.2e", n)
	end
	return string.format("%.2f%s", n, SUFFIX[i] or "")
end

local function now()
	return workspace:GetServerTimeNow()
end

local function notify(title, content)
	pcall(function()
		Fluent:Notify({ Title = title, Content = content, Duration = 4 })
	end)
end

local statusLabel = nil
local statusText = "Idle"
local function setStatus(text)
	statusText = text
end

-- ============================================================================
-- Net.Act hook: super lucky flag for our own throws
-- ============================================================================

local HOOK = { lucky = false }
local hookCleanup = nil

local function installHook()
	pcall(function()
		local mt = getrawmetatable(game)
		local old = mt.__namecall
		setreadonly(mt, false)
		mt.__namecall = newcclosure(function(self, ...)
			local method = getnamecallmethod()
			if method == "FireServer" and self == Net.Act then
				local args = table.pack(...)
				if args[1] == "throw" and type(args[2]) == "table" then
					if HOOK.lucky then
						args[2].lucky = true
					end
					HOOK.lucky = false
				end
				return old(self, table.unpack(args, 1, args.n))
			end
			return old(self, ...)
		end)
		setreadonly(mt, true)
		hookCleanup = function()
			pcall(function()
				setreadonly(mt, false)
				mt.__namecall = old
				setreadonly(mt, true)
			end)
		end
		getgenv().__TossHookCleanup = hookCleanup
	end)
end

installHook()

local stopFlag = {}
-- This instance becomes the active one; every older instance sees a different token and stops its loops
getgenv().__ThrowAnEggStop = stopFlag
local function shouldStop()
	return getgenv().__ThrowAnEggStop ~= stopFlag
end

-- ============================================================================
-- Events: Super Lucky (Meteor / Frozen) + Presents (2x Pet Luck popups)
-- ============================================================================

local function eventActive()
	local kind, active = Config.weatherNow(now())
	if not active then
		return nil
	end
	if kind == "meteor" then
		return "Meteor"
	elseif kind == "blizzard" then
		return "Frozen"
	end
	return nil
end

local function selected(kind)
	for _, v in ipairs(S.luckyEvents) do
		if v == kind then
			return true
		end
	end
	return false
end

local function shouldUseLucky()
	if not S.useSuperLucky then
		return false
	end
	local d = data()
	if not d or (tonumber(d.LuckyThrows) or 0) <= 0 then
		return false
	end
	local ev = eventActive()
	return ev ~= nil and selected(ev)
end

-- Presents: claim every "2x Pet Luck" gift from the current toss
local lastTossNote = nil
local pendingPetLuck = nil
local clickedPresents = setmetatable({}, { __mode = "k" })

local function wantsPetLuck()
	return S.clickPetLuck or schedMode() == "Throw"
end

-- clicks the live present buttons, so the game's own click code runs: it fires the "present" remote,
-- plays the catch effect and raises the luck label like a manual click
local function clickPresentButtons()
	local pg = LP:FindFirstChildOfClass("PlayerGui")
	local gui = pg and pg:FindFirstChild("TossPresents")
	if not gui then
		return
	end
	for _, frame in ipairs(gui:GetChildren()) do
		local btn = frame:FindFirstChild("Button")
		if btn and btn:IsA("TextButton") and not clickedPresents[btn] then
			local conns = getconnections(btn.MouseButton1Down)
			if conns and #conns > 0 then
				clickedPresents[btn] = true
				for _, c in ipairs(conns) do
					local ok = pcall(function()
						c:Fire()
					end)
					if not ok then
						pcall(function()
							c.Function()
						end)
					end
				end
			end
		end
	end
end

-- runs from the automation loop: clicks each present as soon as the game shows it
local function petLuckStep()
	if not wantsPetLuck() then
		return
	end
	if type(getconnections) == "function" then
		pcall(clickPresentButtons)
		return
	end
	-- fallback for executors without getconnections: fire the present remote directly
	local p = pendingPetLuck
	if not p then
		return
	end
	local st = now()
	for k, off in ipairs(p.plan) do
		local due = p.at + (tonumber(off) or 0) + 0.2
		if not p.first[k] and st >= due then
			p.first[k] = true
			pcall(function()
				Net.Act:FireServer("present", p.id, k)
			end)
		end
	end
	if st >= p.endAt then
		pendingPetLuck = nil
	end
end

local function handleTossed(payload)
	lastTossNote = payload
	if S.autoThrow or S.indexCollector then
		local m = tonumber(payload.m) or 0
		if payload.top == true then
			setStatus(string.format("Auto Throw: FRAME PERFECT m=%.3f", m))
		elseif payload.rating == 1 then
			setStatus(string.format("Auto Throw: close, not top (m=%.3f)", m))
		else
			setStatus(string.format("Auto Throw: missed (m=%.3f)", m))
		end
	end
	local p = payload.presents
	if type(p) ~= "table" or type(p.plan) ~= "table" or not tonumber(payload.at) then
		return
	end
	local at = tonumber(payload.at)
	local maxOff = 0
	for _, off in ipairs(p.plan) do
		maxOff = math.max(maxOff, tonumber(off) or 0)
	end
	pendingPetLuck = { id = payload.id, at = at, plan = p.plan, first = {}, endAt = at + maxOff + 1.6 }
end

-- ============================================================================
-- Frame-perfect throw
-- ============================================================================

local throwBusy = false
local lastThrowAt = 0

local function doPerfectThrow()
	if throwBusy then
		return false
	end
	if not Toss.canStart() then
		return false
	end
	if LP:GetAttribute("Benching") == true or LP:GetAttribute("Tossing") == true then
		return false
	end
	throwBusy = true
	lastThrowAt = os.clock()

	local half = Config.meterHalf()
	HOOK.lucky = shouldUseLucky()
	local prevNote = lastTossNote

	local ok = pcall(Toss.begin)
	if not ok then
		HOOK.lucky = false
		throwBusy = false
		return false
	end

	local t0 = os.clock()
	while not ThrowMeter.isOpen() and os.clock() - t0 < 2 do
		RunService.RenderStepped:Wait()
	end
	if not ThrowMeter.isOpen() then
		HOOK.lucky = false
		throwBusy = false
		return false
	end

	-- let the bar climb, then stop it exactly at its highest point (t = meterHalf).
	-- replayStop calls the meter's stopAt(t): the bar, the FRAME PERFECT label and the server all get this exact time.
	while os.clock() - t0 < 1.07 do
		RunService.RenderStepped:Wait()
	end
	if not pcall(ThrowMeter.replayStop, half - 0.0005) then
		pcall(ThrowMeter.stopNow)
	end

	task.delay(1.2, function()
		HOOK.lucky = false
		throwBusy = false
	end)

	-- wait for the server to accept the toss before the next one
	local tw = os.clock()
	while os.clock() - tw < 2.5 do
		if lastTossNote ~= prevNote then
			break
		end
		task.wait(0.05)
	end
	throwBusy = false
	return true
end

-- ============================================================================
-- Auto Train
-- ============================================================================

local startedBench = false
local lastTeleportAt = 0

local function ownPad()
	local fx = workspace:FindFirstChild("CurlFx")
	if not fx then
		return nil
	end
	local plot = LP:GetAttribute("Plot")
	local cur = plot and fx:FindFirstChild("Curl" .. tostring(plot))
	local pad = cur and cur:FindFirstChild("PadRing")
	if pad then
		return pad
	end
	-- fallback: nearest PadRing to our plot
	local plots = workspace:FindFirstChild("Map") and workspace.Map:FindFirstChild("Plots")
	local mine = plot and plots and plots:FindFirstChild("Plot" .. tostring(plot))
	if not mine then
		return nil
	end
	local pp = mine:GetPivot().Position
	local best, bestD = nil, math.huge
	for _, c in ipairs(fx:GetChildren()) do
		local p = c:FindFirstChild("PadRing")
		if p then
			local dist = (p.Position - pp).Magnitude
			if dist < bestD then
				bestD = dist
				best = p
			end
		end
	end
	return best
end

local function stopBench()
	if startedBench or LP:GetAttribute("Benching") == true then
		pcall(function()
			Net.Act:FireServer("bench", false)
		end)
		startedBench = false
	end
end

local function trainStep()
	if not wantsTrain() then
		if startedBench or LP:GetAttribute("Benching") == true then
			stopBench()
		end
		return
	end
	if LP:GetAttribute("Benching") == true then
		startedBench = true
		return
	end
	if LP:GetAttribute("Tossing") == true or ThrowMeter.isOpen() then
		return
	end
	local pad = ownPad()
	local char = LP.Character
	local hrp = char and char:FindFirstChild("HumanoidRootPart")
	if not pad or not hrp then
		return
	end
	-- already on the pad: stay there and let the game start the bench
	local flatDist = (Vector3.new(hrp.Position.X, 0, hrp.Position.Z) - Vector3.new(pad.Position.X, 0, pad.Position.Z)).Magnitude
	if flatDist < 1.5 and math.abs(hrp.Position.Y - pad.Position.Y - 3) < 1.5 then
		return
	end
	if os.clock() - lastTeleportAt < 1.2 then
		return
	end
	lastTeleportAt = os.clock()
	local hum = char:FindFirstChildOfClass("Humanoid")
	if hum then
		pcall(function()
			hum:Move(Vector3.zero, false)
		end)
	end
	hrp.CFrame = CFrame.new(pad.Position + Vector3.new(0, 3.1, 0))
	startedBench = true
end

-- ============================================================================
-- Auto Click 2x Train Speed (bubble)
-- ============================================================================

local lastBoostId = nil

local function handleBubble(id)
	id = tonumber(id) or 0
	if id <= 0 then
		lastBoostId = nil
		return
	end
	if id == lastBoostId then
		return
	end
	if not wantsTrainSpeed() then
		return
	end
	if LP:GetAttribute("Benching") ~= true then
		return
	end
	lastBoostId = id
	pcall(function()
		Net.Act:FireServer("curlBoost", id)
	end)
end

-- ============================================================================
-- Auto Equip Best
-- ============================================================================

local lastEquipAt = 0
local function equipStep()
	if not S.equipBest then
		return
	end
	local d = data()
	if not d or type(d.Bag) ~= "table" or #d.Bag == 0 then
		return
	end
	if os.clock() - lastEquipAt < 12 then
		return
	end
	lastEquipAt = os.clock()
	pcall(function()
		Net.Act:FireServer("equipBest")
	end)
end

-- ============================================================================
-- Auto Sell Extra Pets
-- ============================================================================

local lastSellAt = 0

-- the pen holds d.Slots pets: keep the best d.Slots pets of the pen + bag and sell the rest of the bag
local function sellStep()
	if not S.sellPets or os.clock() - lastSellAt < 4 then
		return
	end
	local d = data()
	if not d or type(d.Bag) ~= "table" then
		return
	end
	local bag = d.Bag
	if #bag == 0 then
		return
	end
	lastSellAt = os.clock()
	local cap = tonumber(d.Slots) or Config.START_SLOTS
	local scored = {}
	for line = 1, Config.LINES do
		local e = type(d.Eggs) == "table" and tonumber(d.Eggs[line]) or 0
		local hatch = type(d.Hatch) == "table" and d.Hatch[line] or 1
		if e > 0 and hatch == 0 then
			local okItem, item = pcall(Config.lineItem, d, line)
			if okItem and type(item) == "table" then
				local okInc, income = pcall(Config.itemIncome, d, item)
				scored[#scored + 1] = { income = (okInc and tonumber(income)) or 0 }
			end
		end
	end
	for _, pet in ipairs(bag) do
		if type(pet) == "table" and pet.t == "pet" and type(pet.id) == "number" then
			local okInc, income = pcall(Config.itemIncome, d, pet)
			scored[#scored + 1] = { income = (okInc and tonumber(income)) or 0, pet = pet }
		end
	end
	table.sort(scored, function(a, b)
		return a.income > b.income
	end)
	local keep = {}
	for i = 1, math.min(cap, #scored) do
		local pet = scored[i].pet
		if pet then
			keep[pet.id] = true
		end
	end
	local ids = {}
	local total = 0
	for _, pet in ipairs(bag) do
		if type(pet) == "table" and type(pet.id) == "number" and not keep[pet.id] and pet.f ~= 1 then
			local okBought, bought = pcall(Config.boughtPet, pet)
			if not (okBought and bought) then
				ids[#ids + 1] = pet.id
				local okInc, income = pcall(Config.itemIncome, d, pet)
				total = total + ((okInc and tonumber(income)) or 0)
			end
		end
	end
	if #ids > 0 then
		pcall(function()
			Net.Act:FireServer("sellMany", { ids = ids, lines = {} })
		end)
		setStatus(string.format("Sold %d extra pet(s) for $%s", #ids, bigText(total)))
	end
end

-- ============================================================================
-- Auto Index Collector
-- ============================================================================

local collector = { tp = nil, targetEgg = nil, needSub = nil, lastPowerAt = 0, lastKey = nil, restored = true }

local function eggPetMissing(d, pet)
	return pet.id and not pet.retired and not rawget(pet, "gone") and pet.rarity ~= "Celestial" and not (type(d.Index) == "table" and d.Index[pet.id])
end

-- one egg per zone: egg k holds the pets of zone k. Skip eggs a throw can never give (paid/sky/empty)
-- and pets that do not count for their zone collection (retired, gone, Celestial)
local function eggHasMissing(d)
	for k = 1, #Config.Eggs do
		local egg = Config.Eggs[k]
		local okOpen, isOpen = pcall(Config.eggOpen, k, d)
		if okOpen and isOpen and type(egg) == "table" and not egg.paid and not egg.sky then
			local okEmpty, empty = pcall(Config.eggIsEmpty, k)
			if not (okEmpty and empty) and type(egg.pets) == "table" then
				for _, pet in ipairs(egg.pets) do
					if eggPetMissing(d, pet) then
						return k
					end
				end
			end
		end
	end
	return nil
end

-- each zone has 3 sub-levels (I, II, III). Sub I drops only half of the egg's pets, sub II three quarters,
-- sub III all of them: the missing pets of this egg need the highest sub among them
local function eggMissingSub(d, target)
	local egg = Config.Eggs[target]
	if type(egg) ~= "table" or type(egg.pets) ~= "table" then
		return nil
	end
	local need = nil
	for i, pet in ipairs(egg.pets) do
		if eggPetMissing(d, pet) then
			local ok, sub = pcall(Config.petSub, target, i)
			sub = math.clamp(math.floor((ok and tonumber(sub)) or 3), 1, 3)
			if not need or sub > need then
				need = sub
			end
		end
	end
	return need
end

local function eggZoneName(k)
	local ok, name = pcall(function()
		local egg = Config.Eggs[k]
		local zone = egg and Config.Zones[egg.zone or k]
		return zone and zone.name or nil
	end)
	if ok and type(name) == "string" then
		return name
	end
	return "zone " .. tostring(k)
end

local function eggSubName(k, sub)
	local ok, name = pcall(function()
		local egg = Config.Eggs[k]
		return Config.subName(egg and egg.zone or k, sub or 1)
	end)
	if ok and type(name) == "string" then
		return name
	end
	return eggZoneName(k)
end

-- egg and sub-level reached by a perfect throw at this power
local function stateAtTP(d, tp)
	local c = {}
	for k, v in pairs(d) do
		c[k] = v
	end
	c.ThrowPower = tp
	local ok, powered = pcall(Config.powered, c)
	if not ok then
		return nil
	end
	local ok2, h = pcall(Config.tossHeight, powered, 1)
	if not ok2 then
		return nil
	end
	local ok3, idx = pcall(Config.eggIndexForHeight, h)
	if not ok3 then
		return nil
	end
	local ok4, sub = pcall(Config.tossSub, idx, h)
	return tonumber(idx), (ok4 and tonumber(sub)) or nil
end

-- power for an egg at the sub-level that allows its missing pets (default: sub III, all pets)
local function tpForEgg(d, target, needSub)
	local need = math.clamp(math.floor(tonumber(needSub) or 3), 1, 3)
	-- the power slider only accepts levels 1..maxLevel (level 0 strength is not a valid setting)
	local maxLvl = Config.levelOf(d)
	if type(maxLvl) ~= "number" or maxLvl < 1 then
		return nil
	end
	local function stateOfLvl(lvl)
		return stateAtTP(d, Config.levelStrength(lvl))
	end
	local e1, s1 = stateOfLvl(1)
	if not e1 or e1 > target then
		return nil
	end
	local lo
	if e1 == target then
		if s1 and s1 >= need then
			return Config.levelStrength(1)
		end
		lo = 1
	else
		local eMax = stateOfLvl(maxLvl)
		if not eMax or eMax < target then
			return nil
		end
		local a, b = 1, maxLvl
		while a < b do
			local mid = math.floor((a + b) / 2)
			local em = stateOfLvl(mid)
			if em and em >= target then
				b = mid
			else
				a = mid + 1
			end
		end
		lo = a
	end
	local eLo, sLo = stateOfLvl(lo)
	if eLo ~= target then
		return nil
	end
	if sLo and sLo >= need then
		return Config.levelStrength(lo)
	end
	local topLvl = maxLvl
	local eMax = stateOfLvl(maxLvl)
	if eMax and eMax > target then
		local a, b = lo, maxLvl
		while a < b do
			local mid = math.floor((a + b) / 2)
			local em = stateOfLvl(mid)
			if em and em > target then
				b = mid
			else
				a = mid + 1
			end
		end
		topLvl = a - 1
	end
	local _, sTop = stateOfLvl(topLvl)
	if not sTop or sTop < need then
		return nil
	end
	local a, b = lo, topLvl
	while a < b do
		local mid = math.floor((a + b) / 2)
		local em, sm = stateOfLvl(mid)
		if em == target and sm and sm >= need then
			b = mid
		else
			a = mid + 1
		end
	end
	return Config.levelStrength(a)
end

-- ============================================================================
-- Strength gate: the first missing sub-zone the current Strength cannot reach yet
-- ============================================================================

-- XP per lift is the game's own number: bench row gain x lift boost (shown as "XP / lift")
-- Lifts per second measured in game at max bench speed: ~4.11; with the 2x bubble clicks: ~4.91
local LIFTS_PER_SEC = 4.109
local LIFTS_PER_SEC_CLICKS = 4.911

local function fmtEta(sec)
	sec = tonumber(sec) or 0
	if sec ~= sec or sec < 0 then
		return "?"
	end
	sec = math.floor(sec + 0.5)
	if sec < 60 then
		return string.format("%ds", sec)
	end
	local m = math.floor(sec / 60)
	if m < 60 then
		return string.format("%dm %02ds", m, sec % 60)
	end
	local hr = math.floor(m / 60)
	if hr < 24 then
		return string.format("%dh %02dm", hr, m % 60)
	end
	local days = math.floor(hr / 24)
	if days < 3650 then
		return string.format("%dd %02dh", days, hr % 24)
	end
	return string.format("%.1fy", days / 365)
end

local function strengthNum(n)
	n = tonumber(n) or 0
	if n >= 1e66 then
		return (string.format("%.2e", n):gsub("e%+", "e"))
	end
	return bigText(n)
end

local function strengthGate(d)
	if type(Config.subLevel) ~= "function" or type(Config.levelXp) ~= "function" or type(Config.strengthKgOf) ~= "function" then
		return nil
	end
	local lvl = Config.levelOf(d)
	if type(lvl) ~= "number" then
		return nil
	end
	for k = 1, #Config.Eggs do
		local egg = Config.Eggs[k]
		local okOpen, isOpen = pcall(Config.eggOpen, k, d)
		if okOpen and isOpen and type(egg) == "table" and not egg.paid and not egg.sky then
			local okEmpty, empty = pcall(Config.eggIsEmpty, k)
			local need = (not (okEmpty and empty)) and eggMissingSub(d, k) or nil
			if need then
				local okL, L = pcall(Config.subLevel, egg.zone or k, need)
				L = okL and tonumber(L) or nil
				if L and L > lvl then
					local okX, xp = pcall(Config.levelXp, L)
					local okK, kg = pcall(Config.strengthKgOf, xp)
					local okS, shown = pcall(Config.strengthShown, Config.strengthKg(d))
					local okR, row = pcall(Config.benchOf, d)
					local okB, boost = pcall(Config.liftBoost, d)
					if okX and okK and okS and okR and okB and type(xp) == "number" and type(kg) == "number" and type(shown) == "number" and type(row) == "table" and type(boost) == "number" then
						local xpLift = (tonumber(row.gain) or 0) * boost
						local rate = xpLift * (S.clickTrainSpeed and LIFTS_PER_SEC_CLICKS or LIFTS_PER_SEC)
						return {
							egg = k,
							sub = need,
							level = L,
							kg = kg,
							eta = math.max(xp - shown, 0) / math.max(rate, 1e-9),
							name = eggSubName(k, need),
						}
					end
					return nil
				end
			end
		end
	end
	return nil
end

local function gateLine(gate)
	if not gate then
		return nil
	end
	local how = S.clickTrainSpeed and "Auto Train + 2x clicks" or "Auto Train"
	return string.format("Next strength: %s (egg %d) — needs %s Strength — ETA %s with %s", gate.name, gate.egg, strengthNum(gate.kg), fmtEta(gate.eta), how)
end

local function powerMatches(d, tp)
	local cur = tonumber(d.ThrowPower) or 0
	if tp == nil then
		return cur == 0
	end
	return math.abs(cur - tp) <= 4
end

local function setPower(tp, reason)
	if os.clock() - collector.lastPowerAt < 1.5 then
		return false
	end
	collector.lastPowerAt = os.clock()
	pcall(function()
		Net.Act:FireServer("power", tp or 0)
	end)
	if reason then
		setStatus(reason)
	end
	return true
end

-- ============================================================================
-- Auto claims & upgrades
-- ============================================================================

local claimIndexAt = 0
local function claimIndexStep()
	if not S.claimIndex or os.clock() - claimIndexAt < 5 then
		return
	end
	claimIndexAt = os.clock()
	local d = data()
	if not d or type(d.Index) ~= "table" then
		return
	end
	-- the game's own check: unclaimed pets, finished zone collections and the king reward
	local due = 0
	local okWait, waiting = pcall(Config.indexWaiting, d)
	if okWait and type(waiting) == "number" then
		due = waiting
	else
		for k in pairs(d.Index) do
			if not (type(d.IndexPaid) == "table" and d.IndexPaid[k]) then
				due = due + 1
			end
		end
	end
	if due > 0 then
		pcall(function()
			Net.Act:FireServer("indexClaim", "all")
		end)
		setStatus("Claimed Index rewards")
	end
end

local questsAt = 0
local function questsStep()
	if not S.claimQuests or os.clock() - questsAt < 12 then
		return
	end
	questsAt = os.clock()
	local d = data()
	if not d or type(d.DailyQuest) ~= "table" then
		return
	end
	local dq = d.DailyQuest
	if type(dq.Ids) ~= "table" then
		return
	end
	local t = now()
	local okEnd, endsAt = pcall(Quests.endsAt, dq)
	if okEnd and type(endsAt) == "number" and endsAt > 0 and endsAt < t then
		return
	end
	for i = 1, #dq.Ids do
		local ok, can = pcall(Quests.canClaim, dq, i)
		if ok and can then
			local payload = { cmd = "claim", i = i, on = dq.On, id = dq.Ids[i] }
			pcall(function()
				Net.Act:FireServer("dailyQuest", payload)
			end)
			setStatus("Claimed daily quest " .. tostring(i))
			task.wait(0.25)
		end
	end
end

local adventAt = 0
local function adventStep()
	if not S.claimAdvent or os.clock() - adventAt < 8 then
		return
	end
	adventAt = os.clock()
	local d = data()
	if not d then
		return
	end
	local ok, today = pcall(Advent.today, now())
	if not ok or type(today) ~= "number" then
		return
	end
	local ok2, opened = pcall(Advent.isOpened, d, today)
	if ok2 and opened == false then
		pcall(function()
			Net.Act:FireServer("advent")
		end)
		setStatus("Claimed Advent door " .. tostring(today))
		task.wait(0.2)
	end
	local ok3, missed = pcall(Advent.missedFor, d)
	if ok3 and type(missed) == "table" then
		for _, i in ipairs(missed) do
			pcall(function()
				Net.Act:FireServer("adventMissed", i)
			end)
			task.wait(0.2)
		end
	end
end

local presentsAt = 0
local function presentsStep()
	if not S.claimPresents or os.clock() - presentsAt < 8 then
		return
	end
	presentsAt = os.clock()
	local d = data()
	if not d or type(Presents.TRACK) ~= "table" then
		return
	end
	local t = now()
	local claimed = 0
	for i = 1, #Presents.TRACK do
		local ok, can = pcall(Presents.claimable, d, i, t)
		if ok and can then
			pcall(function()
				Net.Act:FireServer("xmasClaim", i)
			end)
			claimed = claimed + 1
			task.wait(0.3)
			if claimed >= 6 then
				break
			end
		end
	end
	if claimed > 0 then
		setStatus(string.format("Claimed %d Prize Track reward(s)", claimed))
	end
end

local barAt = 0
local function barStep()
	if not S.upgradeBar or os.clock() - barAt < 6 then
		return
	end
	barAt = os.clock()
	local d = data()
	if not d then
		return
	end
	local ok, nb = pcall(Config.nextBar, tonumber(d.Bench) or 0)
	if not ok or type(nb) ~= "table" then
		return
	end
	local cost = tonumber(nb.cost) or math.huge
	if (tonumber(d.Cash) or 0) >= cost then
		pcall(function()
			Net.Act:FireServer("upgrade", "Bench")
		end)
		setStatus("Upgrading bar (" .. tostring(nb.name) .. ")")
	end
end

local trailAt = 0
local trailEquipAt = 0
local trailTried = {}

local function trailTier(tr)
	return tonumber(tr.index) or 0
end

local function trailOwned(d, tr)
	local ok, owns = pcall(Trails.owns, d, tr.id)
	return ok and owns == true
end

local function trailStep()
	if not S.upgradeTrails then
		return
	end
	local d = data()
	if not d or type(Trails.List) ~= "table" then
		return
	end

	-- always wear the best trail we own
	local bestOwned = nil
	for _, tr in ipairs(Trails.List) do
		if trailOwned(d, tr) and (not bestOwned or trailTier(tr) > trailTier(bestOwned)) then
			bestOwned = tr
		end
	end
	if bestOwned and d.Trail ~= bestOwned.id and os.clock() - trailEquipAt >= 4 then
		trailEquipAt = os.clock()
		pcall(function()
			Net.Act:FireServer("trail", { id = bestOwned.id })
		end)
		setStatus("Equipped best trail " .. tostring(bestOwned.name))
	end

	if os.clock() - trailAt < 8 then
		return
	end
	trailAt = os.clock()

	-- only buy the best trail we can afford right now
	local cash = tonumber(d.Cash) or 0
	local target = nil
	local nextLocked = nil
	for _, tr in ipairs(Trails.List) do
		if not trailOwned(d, tr) and type(tr.cost) == "number" and tr.cost > 0 then
			local okOpen, isOpen = pcall(Trails.isOpen, d, tr)
			if (not okOpen) or isOpen then
				if tr.cost <= cash then
					if not target or trailTier(tr) > trailTier(target) then
						target = tr
					end
				elseif not nextLocked or tr.cost < nextLocked.cost then
					nextLocked = tr
				end
			end
		end
	end
	if not target then
		if nextLocked then
			setStatus(string.format("Next trail %s costs $%s", tostring(nextLocked.name), bigText(nextLocked.cost)))
		end
		return
	end
	local lastTry = trailTried[target.id] or 0
	if os.clock() - lastTry < 15 then
		return
	end
	trailTried[target.id] = os.clock()

	local char = LP.Character
	local hrp = char and char:FindFirstChild("HumanoidRootPart")
	local saved = hrp and hrp.CFrame or nil
	local stall = workspace:FindFirstChild("TrailStall")
	local spot = stall and stall:GetAttribute("CustomerSpot")
	if S.trailTeleport and hrp and typeof(spot) == "Vector3" then
		hrp.CFrame = CFrame.new(spot + Vector3.new(0, 3, 0))
		task.wait(0.45)
	end
	pcall(function()
		Net.Act:FireServer("trail", { id = target.id })
	end)
	setStatus("Buying trail " .. tostring(target.name))
	task.wait(0.6)
	if S.trailTeleport and hrp and saved then
		pcall(function()
			hrp.CFrame = saved
		end)
	end
end

-- ============================================================================
-- Auto Buy Pen Slots
-- ============================================================================

local unlockAt = 0
local function unlockStep()
	if not S.buySlots or os.clock() - unlockAt < 3 then
		return
	end
	unlockAt = os.clock()
	local d = data()
	if not d then
		return
	end
	local slots = tonumber(d.Slots) or Config.START_SLOTS
	-- above CASH_SLOTS the next slot costs Robux: never buy it automatically
	if (Config.penMaxed and Config.penMaxed(slots)) or slots >= Config.CASH_SLOTS then
		return
	end
	local cost = tonumber(Config.slotCost(slots + 1)) or math.huge
	if (tonumber(d.Cash) or 0) >= cost then
		pcall(function()
			Net.Act:FireServer("unlock")
		end)
		setStatus(string.format("Buying pen slot %d", slots + 1))
	end
end

-- ============================================================================
-- Auto Claim Free Rewards
-- ============================================================================

local rewardsAt = 0
local function freeRewardsStep()
	if not S.freeRewards or os.clock() - rewardsAt < 8 then
		return
	end
	rewardsAt = os.clock()
	local d = data()
	if not d then
		return
	end
	local t = workspace:GetServerTimeNow()
	if FreeEgg.live() then
		local ok, state = pcall(FreeEgg.state, d.FreeEgg, t)
		if ok and state == "ready" then
			pcall(function()
				Net.Act:FireServer("freeEgg")
			end)
			setStatus("Claimed free egg")
			task.wait(0.15)
		end
	end
	local t0 = LP:GetAttribute("GiftT0")
	if type(t0) == "number" then
		local ok, ready = pcall(PlayGifts.ready, math.max(0, t - t0), tonumber(LP:GetAttribute("GiftGot")) or 0)
		if ok and type(ready) == "table" and #ready > 0 then
			pcall(function()
				Net.Act:FireServer("playGift", "all")
			end)
			setStatus("Claimed playtime gifts")
			task.wait(0.15)
		end
	end
	local mine = { S = LP:GetAttribute("WeekPassS"), N = LP:GetAttribute("WeekPassN"), At = LP:GetAttribute("WeekPassAt") }
	local okW, open, left = pcall(WeekPass.next, mine, math.floor(t))
	if okW and open and (tonumber(left) or 1) <= 0 then
		pcall(function()
			Net.Act:FireServer("weekPass", "claim")
		end)
		setStatus("Claimed week pass reward")
		task.wait(0.15)
	end
	-- daily chest needs the VIP pass: vipReady is false without it
	local okV, ready = pcall(Passes.vipReady, d, math.floor(t))
	if okV and ready then
		pcall(function()
			Net.Act:FireServer("vipClaim")
		end)
		setStatus("Opened daily chest")
		task.wait(0.15)
	end
	if (tonumber(d.Offline) or 0) > 0 then
		pcall(function()
			Net.Act:FireServer("offline", "claim")
		end)
		setStatus("Claimed offline cash")
	end
end

-- ============================================================================
-- Skip Hatch Animation + Anti AFK
-- ============================================================================

local skipToken = 0
local function skipHatchLanded()
	skipToken = skipToken + 1
	if not S.skipHatch then
		return
	end
	local token = skipToken
	task.delay(0.65, function()
		if shouldStop() or not S.skipHatch or token ~= skipToken then
			return
		end
		local run = State.run
		local st = type(run) == "table" and run.state or nil
		if st == "stow" or st == "cashout" or st == "end" or st == "start" then
			return
		end
		pcall(function()
			Net.Act:FireServer("skipShow")
		end)
	end)
end

local afkAt = 0
local afkSent = false
local function antiAfkStep()
	if S.antiAfk then
		if not afkSent or os.clock() - afkAt >= 15 then
			afkAt = os.clock()
			afkSent = true
			pcall(function()
				Net.Act:FireServer("afk", true)
			end)
		end
	elseif afkSent then
		afkSent = false
		pcall(function()
			Net.Act:FireServer("afk", false)
		end)
	end
end

-- ============================================================================
-- Auto Dismiss AFK Popups (While You Were Away, Auto Throw recap, Welcome Back)
-- ============================================================================

local POPUPS = {
	{ key = "away", gui = "TossAutoAway", card = "AutoAway", button = "Close", label = "AFK popup" },
	{ key = "recap", gui = "TossAutoRecap", card = "AutoRecap", button = "Nice", label = "AFK recap", recap = true },
	{ key = "welcome", gui = "TossWelcome", card = "Welcome", button = "Claim", label = "Welcome Back popup", claim = true },
}
local popupState = {}

-- press a game button through the same Activated signal a real click uses
local function pressButton(btn)
	if not btn or not btn:IsA("GuiButton") then
		return false
	end
	if type(getconnections) == "function" then
		local ok, conns = pcall(getconnections, btn.Activated)
		if ok and type(conns) == "table" and #conns > 0 then
			for _, c in ipairs(conns) do
				if not pcall(function()
					c:Fire()
				end) then
					pcall(function()
						c.Function()
					end)
				end
			end
			return true
		end
	end
	if type(firesignal) == "function" and pcall(firesignal, btn.Activated) then
		return true
	end
	return false
end

local function popupStep()
	if not S.autoDismiss or shouldStop() then
		return
	end
	local pg = LP:FindFirstChildOfClass("PlayerGui")
	if not pg then
		return
	end
	local t = os.clock()
	for _, p in ipairs(POPUPS) do
		pcall(function()
			local st = popupState[p.key]
			if not st then
				st = { open = false, since = 0, lastClick = 0, clicks = 0, acked = false }
				popupState[p.key] = st
			end
			local gui = pg:FindFirstChild(p.gui)
			local guiOn = gui ~= nil and (not gui:IsA("ScreenGui") or gui.Enabled)
			local card = guiOn and gui:FindFirstChild(p.card) or nil
			local dim = guiOn and gui:FindFirstChild("Dim") or nil
			local cardUp = card ~= nil and card:IsA("GuiObject") and card.Visible
			local dimUp = dim ~= nil and dim:IsA("GuiObject") and dim.Visible

			if (cardUp or dimUp) and not st.open then
				st.open = true
				st.since = t
				st.lastClick = 0
				st.clicks = 0
				st.acked = false
			end
			if not st.open then
				return
			end

			-- unblock at once: Toss.canStart() checks State.menuOpen, the recap also waits on State.recapDue
			-- hide the card in the same frame, so it is gone even if the game ignores the click
			if cardUp or dimUp then
				pcall(function()
					State.menuOpen = false
				end)
				if p.recap then
					pcall(function()
						State.recapDue = false
					end)
				end
				if cardUp then
					card.Visible = false
				end
				if dimUp then
					dim.Visible = false
				end
			end

			local btn = card and card:FindFirstChild(p.button)
			local hasBtn = btn ~= nil and btn:IsA("GuiButton")
			local done = false

			if p.claim then
				-- Welcome Back: Claim pays the offline cash and the server then closes the card
				local d = data()
				local unpaid = type(d) == "table" and (tonumber(d.Offline) or 0) > 0
				if st.clicks == 0 then
					st.clicks = 1
					if not pressButton(btn) and unpaid then
						pcall(function()
							Net.Act:FireServer("offline", "claim")
						end)
					end
				elseif unpaid and st.clicks == 1 and t - st.since >= 1 then
					-- the click went nowhere or the server missed it: ask once more directly
					st.clicks = 2
					pcall(function()
						Net.Act:FireServer("offline", "claim")
					end)
				end
				if not cardUp and not dimUp and (t - st.since >= 1.5 or (not unpaid and t - st.since >= 0.3)) then
					done = true
				end
			else
				-- the game ignores clicks for 0.45 s after the card opens; its close tween shrinks the Pop scale
				local pop = card and card:FindFirstChild("Pop")
				local closing = t >= st.since + 0.45 and pop ~= nil and pop:IsA("UIScale") and pop.Scale < 0.8
				if closing or t - st.since >= 2.5 or st.clicks >= 10 then
					done = true
				elseif hasBtn then
					if t >= st.since + 0.5 and t - st.lastClick >= 0.15 then
						st.lastClick = t
						st.clicks = st.clicks + 1
						pressButton(btn)
					end
					if p.recap and st.clicks > 0 and not st.acked then
						local d = data()
						local aa = type(d) == "table" and d.AutoAway or nil
						if type(aa) == "table" and aa.id ~= nil then
							st.acked = true
							pcall(function()
								Net.Act:FireServer("autoAway", "seen", aa.id)
							end)
						end
					end
				elseif t - st.since >= 0.5 then
					-- a game update removed the button: the direct hide above is all that is needed
					done = true
				end
			end

			if done and not cardUp and not dimUp then
				st.open = false
				setStatus("Closed " .. p.label)
			end
		end)
	end
end

-- ============================================================================
-- Movement: Speed, Fly, Noclip, Infinite Jump, Teleports
-- ============================================================================

local BASE_WALKSPEED = 16
local speedApplied = false
local speedPrev = nil

local function currentHumanoid()
	local char = LP.Character
	return char and char:FindFirstChildOfClass("Humanoid"), char
end

local function characterRoot()
	local char = LP.Character
	return char and char:FindFirstChild("HumanoidRootPart"), char
end

local function speedStep()
	local hum = currentHumanoid()
	if not S.speedOn then
		if speedApplied then
			speedApplied = false
			if hum then
				hum.WalkSpeed = speedPrev or BASE_WALKSPEED
			end
			speedPrev = nil
		end
		return
	end
	if not hum then
		return
	end
	if not speedApplied then
		speedApplied = true
		speedPrev = hum.WalkSpeed
	end
	local want = math.max(BASE_WALKSPEED, tonumber(S.speedValue) or BASE_WALKSPEED)
	if math.abs(hum.WalkSpeed - want) > 0.01 then
		hum.WalkSpeed = want
	end
end

local flyConn = nil
local function stopFly()
	if flyConn then
		flyConn:Disconnect()
		flyConn = nil
	end
	local hrp = characterRoot()
	if hrp then
		pcall(function()
			hrp.Anchored = false
		end)
	end
end

local function startFly()
	stopFly()
	local hrp = characterRoot()
	if not hrp then
		return
	end
	hrp.Anchored = true
	flyConn = RunService.RenderStepped:Connect(function(dt)
		if shouldStop() or not S.flyOn then
			stopFly()
			return
		end
		local root = characterRoot()
		if not root then
			return
		end
		if not root.Anchored then
			root.Anchored = true
		end
		local cam = workspace.CurrentCamera
		local dir = Vector3.zero
		if cam and not UserInputService:GetFocusedTextBox() then
			local cf = cam.CFrame
			if UserInputService:IsKeyDown(Enum.KeyCode.W) then
				dir = dir + cf.LookVector
			end
			if UserInputService:IsKeyDown(Enum.KeyCode.S) then
				dir = dir - cf.LookVector
			end
			if UserInputService:IsKeyDown(Enum.KeyCode.D) then
				dir = dir + cf.RightVector
			end
			if UserInputService:IsKeyDown(Enum.KeyCode.A) then
				dir = dir - cf.RightVector
			end
			if UserInputService:IsKeyDown(Enum.KeyCode.Space) then
				dir = dir + Vector3.yAxis
			end
			if UserInputService:IsKeyDown(Enum.KeyCode.LeftControl) or UserInputService:IsKeyDown(Enum.KeyCode.LeftAlt) then
				dir = dir - Vector3.yAxis
			end
		end
		if dir.Magnitude > 0 then
			local speed = tonumber(S.flySpeed) or 60
			root.CFrame = root.CFrame + dir.Unit * speed * dt
		end
	end)
end

local noclipParts = setmetatable({}, { __mode = "k" })
local function noclipStep()
	if not S.noclip then
		for part in pairs(noclipParts) do
			pcall(function()
				if part.Parent then
					part.CanCollide = true
				end
			end)
			noclipParts[part] = nil
		end
		return
	end
	local char = LP.Character
	if not char then
		return
	end
	for _, d in ipairs(char:GetDescendants()) do
		if d:IsA("BasePart") and d.CanCollide then
			noclipParts[d] = true
			d.CanCollide = false
		end
	end
end

local function infiniteJump()
	if not S.infJump or shouldStop() then
		return
	end
	local hum, char = currentHumanoid()
	local hrp = char and char:FindFirstChild("HumanoidRootPart")
	if not hum or not hrp or hum.Health <= 0 then
		return
	end
	local jump = math.max(50, tonumber(hum.JumpPower) or 0)
	local v = hrp.AssemblyLinearVelocity
	hrp.AssemblyLinearVelocity = Vector3.new(v.X, jump, v.Z)
end

local function teleportTo(pos)
	local hrp, char = characterRoot()
	if not hrp or typeof(pos) ~= "Vector3" then
		return false
	end
	local hum = char:FindFirstChildOfClass("Humanoid")
	if hum then
		pcall(function()
			hum:Move(Vector3.zero, false)
		end)
	end
	hrp.CFrame = CFrame.new(pos)
	return true
end

local function tpToBar()
	local pad = ownPad()
	if pad and teleportTo(pad.Position + Vector3.new(0, 3.1, 0)) then
		setStatus("Teleported to your bar")
		return true
	end
	setStatus("Bar pad not found")
	return false
end

local function myPlot()
	local plot = LP:GetAttribute("Plot")
	local map = workspace:FindFirstChild("Map")
	local plots = map and map:FindFirstChild("Plots")
	return plot and plots and plots:FindFirstChild("Plot" .. tostring(plot))
end

local function tpToPen()
	local mine = myPlot()
	local floor = mine and mine:FindFirstChild("Floor")
	if floor and floor:IsA("BasePart") and teleportTo(floor.Position + Vector3.new(0, 4, 0)) then
		setStatus("Teleported to your pen")
		return true
	end
	setStatus("Pen not found")
	return false
end

-- ============================================================================
-- Discord webhook on rare pets
-- ============================================================================

local knownPets = {}
local webhookQueue = {}

local function mutationInfo(m)
	m = tonumber(m) or 0
	local mult = 1
	pcall(function()
		mult = Config.mutationMult(m) or 1
	end)
	if mult <= 1 then
		return "", 1
	end
	local name = nil
	for _, mut in ipairs(Config.Mutations) do
		if mut.mult == mult then
			name = mut.name
			break
		end
	end
	return name or string.format("Variant x%s", tostring(mult)), mult
end

local function petOddsIn(eggIdx, petIdx, m, weight)
	local variant = 0
	local _, mult = mutationInfo(m)
	for i, mut in ipairs(Config.Mutations) do
		if mut.mult == mult then
			variant = i
			break
		end
	end
	local ok, odds = pcall(Config.petOdds, eggIdx, petIdx, variant, weight)
	if ok and type(odds) == "number" then
		return odds
	end
	return nil
end

local RARITY_COLORS = {
	Common = 0x9AA0B4,
	Uncommon = 0x4CD964,
	Rare = 0x3A9BFF,
	Epic = 0xA55BFF,
	Legendary = 0xFFB020,
	Mythic = 0xFF5A5A,
	Cosmic = 0x47E0FF,
	Secret = 0xFF4FD8,
	Eternal = 0xFFE066,
	Divine = 0xFFFFFF,
	Celestial = 0x8FE3FF,
}

local function sendWebhook(pet)
	local d = data()
	if not d then
		return
	end
	local eggIdx, petIdx = tonumber(pet.e), tonumber(pet.k)
	local def = nil
	pcall(function()
		def = Config.petDef(eggIdx, petIdx)
	end)
	local petName = (def and (def.petName or def.name)) or ("Pet " .. tostring(petIdx))
	local rarity = (def and def.rarity) or "?"
	local eggName = "?"
	pcall(function()
		eggName = Config.Eggs[eggIdx].name or "?"
	end)
	local variant, mult = mutationInfo(pet.m)
	local weightName = ""
	pcall(function()
		local wc = Config.weightClass(pet.w)
		weightName = wc and wc.name or ""
	end)
	local odds = petOddsIn(eggIdx, petIdx, pet.m, pet.w)
	local fields = {
		{ name = "Rarity", value = tostring(rarity), inline = true },
		{ name = "Egg", value = tostring(eggName), inline = true },
		{ name = "Odds", value = odds and ("1 in " .. bigText(odds)) or "?", inline = true },
		{ name = "Weight", value = (weightName ~= "" and (weightName .. " ") or "") .. tostring(pet.w or "?"), inline = true },
		{ name = "Variant", value = variant ~= "" and variant or "None", inline = true },
		{ name = "Tosses", value = tostring(d.Tosses or "?"), inline = true },
	}
	local embed = {
		title = "Rare Pet Hatched!",
		description = string.format("**%s**%s", petName, variant ~= "" and (" — " .. variant) or ""),
		color = RARITY_COLORS[rarity] or 0xF5A623,
		fields = fields,
		footer = { text = "Throw An Egg Into Space!" },
		timestamp = os.date("!%Y-%m-%dT%H:%M:%SZ"),
	}
	local body = HttpService:JSONEncode({ username = "Throw An Egg Logger", embeds = { embed } })
	local req = request or http_request
	if not req then
		return
	end
	pcall(function()
		req({
			Url = S.webhookUrl,
			Method = "POST",
			Headers = { ["Content-Type"] = "application/json" },
			Body = body,
		})
	end)
end

local function flushWebhook()
	if #webhookQueue == 0 or S.webhookUrl == "" then
		webhookQueue = {}
		return
	end
	local q = webhookQueue
	webhookQueue = {}
	for _, pet in ipairs(q) do
		task.spawn(function()
			sendWebhook(pet)
		end)
	end
end

local function scanBag()
	local d = data()
	if not d or type(d.Bag) ~= "table" then
		return
	end
	for _, pet in ipairs(d.Bag) do
		local id = pet.id
		if id ~= nil and not knownPets[id] then
			knownPets[id] = true
			if S.webhookUrl ~= "" then
				local odds = petOddsIn(tonumber(pet.e) or 0, tonumber(pet.k) or 0, pet.m, pet.w)
				if odds and odds >= S.webhookOdds then
					webhookQueue[#webhookQueue + 1] = pet
				end
			end
		end
	end
	flushWebhook()
end

-- ============================================================================
-- Scheduler tick
-- ============================================================================

local function fmtClock(sec)
	sec = math.max(0, math.floor(sec + 0.5))
	local h = math.floor(sec / 3600)
	local m = math.floor((sec % 3600) / 60)
	local s = sec % 60
	if h > 0 then
		return string.format("%d:%02d:%02d", h, m, s)
	end
	return string.format("%02d:%02d", m, s)
end

-- seconds until the loop wraps back to block 1
local function schedLoopLeft()
	if not schedMode() then
		return 0
	end
	local left = math.max(0, SCHED.endsAt - os.clock())
	for i = (SCHED.index or 1) + 1, #S.blocks do
		left += (tonumber(S.blocks[i].minutes) or 1) * 60
	end
	return left
end

local function schedLoopTotal()
	local total = 0
	for _, b in ipairs(S.blocks) do
		total += (tonumber(b.minutes) or 1) * 60
	end
	return total
end

local function schedulerTick()
	if S.schedulerOn and #S.blocks > 0 then
		if SCHED.index == nil or SCHED.index > #S.blocks then
			SCHED.index = 1
			SCHED.mode = S.blocks[1].mode
			SCHED.endsAt = os.clock() + (tonumber(S.blocks[1].minutes) or 1) * 60
		end
		if os.clock() >= SCHED.endsAt then
			SCHED.index = SCHED.index % #S.blocks + 1
			SCHED.mode = S.blocks[SCHED.index].mode
			SCHED.endsAt = os.clock() + (tonumber(S.blocks[SCHED.index].minutes) or 1) * 60
		end
	else
		SCHED.index = nil
		SCHED.mode = nil
		SCHED.endsAt = 0
	end
end

-- ============================================================================
-- Main loops
-- ============================================================================

local conns = {}
local unload = nil
table.insert(conns, Net.Note.OnClientEvent:Connect(function(action, payload)
	if shouldStop() then
		return
	end
	if action == "tossed" and type(payload) == "table" then
		handleTossed(payload)
	end
end))
table.insert(conns, LP:GetAttributeChangedSignal("CurlBubble"):Connect(function()
	if not shouldStop() then
		handleBubble(LP:GetAttribute("CurlBubble"))
	end
end))
-- State signals are custom: Connect returns a disconnect function, not an RBXScriptConnection
local okRun, runConn = pcall(function()
	return State.runChanged:Connect(function(state)
		if not shouldStop() and state == "landed" then
			skipHatchLanded()
		end
	end)
end)
if okRun and runConn then
	if type(runConn) == "function" then
		table.insert(conns, {
			Disconnect = function()
				runConn()
			end,
		})
	else
		table.insert(conns, runConn)
	end
end
table.insert(conns, UserInputService.JumpRequest:Connect(function()
	if not shouldStop() then
		infiniteJump()
	end
end))

-- throw worker
task.spawn(function()
	while not shouldStop() do
		local ok, err = pcall(function()
			popupStep()
			if not wantsThrow() or not allowThrow() then
				return
			end
			if S.indexCollector then
				local d = data()
				if not d or type(d.Bag) == nil then
					return
				end
				if LP:GetAttribute("Tossing") == true or ThrowMeter.isOpen() then
					return
				end
				if not Toss.canStart() then
					return
				end
				local targetEgg = eggHasMissing(d)
				if not targetEgg then
					if not collector.restored then
						if powerMatches(d, nil) or setPower(0, "Index complete — power restored") then
							collector.restored = true
							collector.tp = nil
							collector.targetEgg = nil
							collector.needSub = nil
						end
					end
					setStatus("Index Collector: all open zone collections complete")
					return
				end
				local needSub = eggMissingSub(d, targetEgg) or 3
				if collector.targetEgg ~= targetEgg or collector.needSub ~= needSub then
					collector.targetEgg = targetEgg
					collector.needSub = needSub
					collector.tp = tpForEgg(d, targetEgg, needSub)
				end
				local tp = collector.tp
				if not tp then
					setStatus(string.format("Index Collector: need more strength for %s (egg %d)", eggSubName(targetEgg, needSub), targetEgg))
					return
				end
				collector.restored = false
				if not powerMatches(d, tp) then
					setPower(tp, string.format("Index Collector: setting power %d for %s (egg %d)", tp, eggSubName(targetEgg, needSub), targetEgg))
					return
				end
				setStatus(string.format("Index Collector: %s (egg %d, power %d)", eggSubName(targetEgg, needSub), targetEgg, tp))
				doPerfectThrow()
				return
			end
			if throwBusy or os.clock() - lastThrowAt < 0.5 then
				return
			end
			if LP:GetAttribute("Tossing") == true or LP:GetAttribute("Benching") == true then
				return
			end
			if ThrowMeter.isOpen() then
				return
			end
			if Toss.canStart() then
				if doPerfectThrow() then
					setStatus(shouldUseLucky() and "Auto Throw: throwing (Super Lucky)" or "Auto Throw: throwing")
				end
			end
		end)
		if not ok then
			-- keep the loop alive
		end
		task.wait(0.08)
	end
end)

-- automation loop
task.spawn(function()
	local lastBagScan = 0
	while not shouldStop() do
		pcall(function()
			popupStep()
			schedulerTick()
			petLuckStep()
			trainStep()
			handleBubble(LP:GetAttribute("CurlBubble"))
			equipStep()
			sellStep()
			unlockStep()
			freeRewardsStep()
			antiAfkStep()
			speedStep()
			noclipStep()
			if S.flyOn and not flyConn then
				startFly()
			end
			claimIndexStep()
			questsStep()
			adventStep()
			presentsStep()
			barStep()
			trailStep()
			if os.clock() - lastBagScan >= 0.5 then
				lastBagScan = os.clock()
				scanBag()
			end
		end)
		task.wait(0.1)
	end
end)

-- ============================================================================
-- UI
-- ============================================================================

local Window = Fluent:CreateWindow({
	Title = "Throw An Egg Into Space!",
	SubTitle = "Automation",
	TabWidth = 160,
	Size = UDim2.fromOffset(580, 470),
	Acrylic = false,
	Theme = "Dark",
	MinimizeKey = Enum.KeyCode.RightControl,
})

local Tabs = {
	Main = Window:AddTab({ Title = "Main", Icon = "home" }),
	Auto = Window:AddTab({ Title = "Automation", Icon = "zap" }),
	Extras = Window:AddTab({ Title = "Extras", Icon = "sparkles" }),
	Events = Window:AddTab({ Title = "Events & Webhook", Icon = "gift" }),
	Sched = Window:AddTab({ Title = "Scheduler", Icon = "clock" }),
}


Tabs.Config = Window:AddTab({ Title = "Configs", Icon = "save" })

-- remembers every toggle/slider/dropdown/input by its title, so configs can update the UI
local CFG = { controls = {} }
for _, tab in pairs(Tabs) do
	for _, method in ipairs({ "AddToggle", "AddSlider", "AddDropdown", "AddInput" }) do
		local original = tab[method]
		tab[method] = function(self, ...)
			local control = original(self, ...)
			local args = table.pack(...)
			local opts = args[args.n]
			if type(opts) == "table" and opts.Title then
				CFG.controls[opts.Title] = control
			end
			return control
		end
	end
end

local function setParagraph(para, text)
	-- write the content label directly: the Fluent SetContent/SetValue methods do not always refresh it
	local inst = type(para) == "table" and para.Instance or nil
	local label = type(inst) == "table" and inst.DescLabel or nil
	if label then
		label.Text = text
		label.Visible = text ~= ""
	end
end

Window:SelectTab(1)

-- Main -----------------------------------------------------------------------

local statusPara = Tabs.Main:AddParagraph(Tabs.Main, {
	Title = "Waiting for automation...",
	Content = "",
})

-- the refresh loop runs in a thread that cannot write to CoreGui labels, so a connection made at load
-- takes the pending text and puts it on the paragraph
local pendingStatusText = nil
local pendingSchedText = nil
local schedPara = nil
RunService.Heartbeat:Connect(function()
	if pendingStatusText then
		local text = pendingStatusText
		pendingStatusText = nil
		setParagraph(statusPara, text)
	end
	if pendingSchedText and schedPara then
		local text = pendingSchedText
		pendingSchedText = nil
		setParagraph(schedPara, text)
	end
end)

-- the game does not let you throw and train at the same time, so the modes switch each other off
local toggleThrow, toggleIndex, toggleTrain = nil, nil, nil
local function setToggle(t, v)
	if t then
		pcall(function()
			t:SetValue(v)
		end)
	end
end

toggleThrow = Tabs.Main:AddToggle(Tabs.Main, {
	Title = "Auto Throw Egg (Frame Perfect)",
	Description = "Throws with the meter always hitting the top frame. Turns Auto Train off",
	Default = S.autoThrow,
	Callback = function(v)
		S.autoThrow = v
		if v then
			S.autoTrain = false
			setToggle(toggleTrain, false)
			stopBench()
		end
	end,
})

Tabs.Main:AddToggle(Tabs.Main, {
	Title = "Auto Click 2x Pet Luck",
	Description = "Instantly claims every 2x Pet Luck present popup during a throw",
	Default = S.clickPetLuck,
	Callback = function(v)
		S.clickPetLuck = v
	end,
})

local function indexOff()
	local d = data()
	if d and not powerMatches(d, nil) then
		setPower(0, "Index Collector off — power restored")
	end
	collector.restored = true
	collector.tp = nil
	collector.targetEgg = nil
	collector.needSub = nil
end

toggleIndex = Tabs.Main:AddToggle(Tabs.Main, {
	Title = "Auto Index Collector",
	Description = "Farms missing Index pets egg by egg, bottom up, setting throw power for the egg and its sub-level (I, II, III). Turns Auto Train off",
	Default = S.indexCollector,
	Callback = function(v)
		S.indexCollector = v
		if v then
			S.autoTrain = false
			setToggle(toggleTrain, false)
			stopBench()
		else
			indexOff()
		end
	end,
})

toggleTrain = Tabs.Main:AddToggle(Tabs.Main, {
	Title = "Auto Train",
	Description = "Teleports onto your bar and stays there. Turns Auto Throw and Index Collector off",
	Default = S.autoTrain,
	Callback = function(v)
		S.autoTrain = v
		if v then
			S.autoThrow = false
			setToggle(toggleThrow, false)
			if S.indexCollector then
				S.indexCollector = false
				setToggle(toggleIndex, false)
				indexOff()
			end
		elseif schedMode() ~= "Train" then
			stopBench()
		end
	end,
})

Tabs.Main:AddToggle(Tabs.Main, {
	Title = "Auto Click 2x Train Speed",
	Description = "Clicks every 2x Train Speed bubble the moment it appears",
	Default = S.clickTrainSpeed,
	Callback = function(v)
		S.clickTrainSpeed = v
		handleBubble(LP:GetAttribute("CurlBubble"))
	end,
})

Tabs.Main:AddToggle(Tabs.Main, {
	Title = "Auto Equip Best Pets",
	Default = S.equipBest,
	Callback = function(v)
		S.equipBest = v
	end,
})

Tabs.Main:AddToggle(Tabs.Main, {
	Title = "Auto Sell Extra Pets",
	Description = "Every 4s: sells bag pets that are not among your best pen-slot pets. Keeps favorites and Robux pets",
	Default = S.sellPets,
	Callback = function(v)
		S.sellPets = v
	end,
})

Tabs.Main:AddButton({
	Title = "Unload Script",
	Description = "Turns off everything, removes the hook and closes the window",
	Callback = function()
		unload()
	end,
})

-- Automation -----------------------------------------------------------------

Tabs.Auto:AddToggle(Tabs.Auto, {
	Title = "Auto Claim Index",
	Description = "Claims all ready Index rewards",
	Default = S.claimIndex,
	Callback = function(v)
		S.claimIndex = v
	end,
})

Tabs.Auto:AddToggle(Tabs.Auto, {
	Title = "Auto Claim Daily Quests",
	Default = S.claimQuests,
	Callback = function(v)
		S.claimQuests = v
	end,
})

Tabs.Auto:AddToggle(Tabs.Auto, {
	Title = "Auto Claim Advent Calendar",
	Description = "Opens today's door and claims any missed days",
	Default = S.claimAdvent,
	Callback = function(v)
		S.claimAdvent = v
	end,
})

Tabs.Auto:AddToggle(Tabs.Auto, {
	Title = "Auto Claim Prize Track",
	Default = S.claimPresents,
	Callback = function(v)
		S.claimPresents = v
	end,
})

Tabs.Auto:AddToggle(Tabs.Auto, {
	Title = "Auto Upgrade Bar",
	Description = "Upgrades your bar only when you can afford it",
	Default = S.upgradeBar,
	Callback = function(v)
		S.upgradeBar = v
	end,
})

Tabs.Auto:AddToggle(Tabs.Auto, {
	Title = "Auto Upgrade Trails",
	Description = "Buys the next trail when you can afford it",
	Default = S.upgradeTrails,
	Callback = function(v)
		S.upgradeTrails = v
	end,
})

Tabs.Auto:AddToggle(Tabs.Auto, {
	Title = "Teleport To Trail Shop When Buying",
	Description = "Walks you to the trail stall for the purchase, then puts you back",
	Default = S.trailTeleport,
	Callback = function(v)
		S.trailTeleport = v
	end,
})

-- Extras ---------------------------------------------------------------------

Tabs.Extras:AddToggle(Tabs.Extras, {
	Title = "Auto Claim Free Rewards",
	Description = "Claims the free egg, playtime gifts, daily chest, week pass and offline cash when ready",
	Default = S.freeRewards,
	Callback = function(v)
		S.freeRewards = v
	end,
})

Tabs.Extras:AddToggle(Tabs.Extras, {
	Title = "Auto Buy Pen Slots",
	Description = "Buys the next pen slot with cash when you can afford it. Never spends Robux",
	Default = S.buySlots,
	Callback = function(v)
		S.buySlots = v
	end,
})

Tabs.Extras:AddToggle(Tabs.Extras, {
	Title = "Skip Hatch Animation",
	Description = "Skips the hatch reveal animation after the egg lands",
	Default = S.skipHatch,
	Callback = function(v)
		S.skipHatch = v
	end,
})

Tabs.Extras:AddToggle(Tabs.Extras, {
	Title = "Anti AFK",
	Description = "Keeps sending the game's AFK signal, so you can leave it running overnight",
	Default = S.antiAfk,
	Callback = function(v)
		S.antiAfk = v
	end,
})

Tabs.Extras:AddToggle(Tabs.Extras, {
	Title = "Auto Dismiss AFK Popups",
	Description = "Closes the while-you-were-away, Auto Throw recap and Welcome Back popups at once so tasks keep running",
	Default = S.autoDismiss,
	Callback = function(v)
		S.autoDismiss = v
	end,
})

Tabs.Extras:AddToggle(Tabs.Extras, {
	Title = "Speed",
	Description = "Sets your walk speed",
	Default = S.speedOn,
	Callback = function(v)
		S.speedOn = v
		if not v then
			speedStep()
		end
	end,
})

Tabs.Extras:AddSlider(Tabs.Extras, {
	Title = "Walk Speed",
	Min = 16,
	Max = 300,
	Rounding = 1,
	Default = S.speedValue,
	Callback = function(v)
		S.speedValue = math.floor(v)
	end,
})

Tabs.Extras:AddToggle(Tabs.Extras, {
	Title = "Fly",
	Description = "WASD to move, Space to go up, LeftCtrl or LeftAlt to go down",
	Default = S.flyOn,
	Callback = function(v)
		S.flyOn = v
		if v then
			startFly()
		else
			stopFly()
		end
	end,
})

Tabs.Extras:AddSlider(Tabs.Extras, {
	Title = "Fly Speed",
	Min = 10,
	Max = 300,
	Rounding = 1,
	Default = S.flySpeed,
	Callback = function(v)
		S.flySpeed = math.floor(v)
	end,
})

Tabs.Extras:AddToggle(Tabs.Extras, {
	Title = "Noclip",
	Description = "Walk through walls",
	Default = S.noclip,
	Callback = function(v)
		S.noclip = v
		if not v then
			noclipStep()
		end
	end,
})

Tabs.Extras:AddToggle(Tabs.Extras, {
	Title = "Infinite Jump",
	Description = "Jump again while in the air",
	Default = S.infJump,
	Callback = function(v)
		S.infJump = v
	end,
})

Tabs.Extras:AddButton({
	Title = "Teleport To Your Bar",
	Callback = function()
		tpToBar()
	end,
})

Tabs.Extras:AddButton({
	Title = "Teleport To Your Pen",
	Callback = function()
		tpToPen()
	end,
})

-- Events & Webhook -----------------------------------------------------------

Tabs.Events:AddToggle(Tabs.Events, {
	Title = "Auto Use SUPER LUCKY Egg",
	Description = "Uses a saved Super Lucky throw only while a selected event is active",
	Default = S.useSuperLucky,
	Callback = function(v)
		S.useSuperLucky = v
	end,
})

Tabs.Events:AddDropdown(Tabs.Events, {
	Title = "Events",
	Description = "Use Super Lucky throws only during these events",
	Values = { "Meteor", "Frozen" },
	Multi = true,
	Default = S.luckyEvents,
	Callback = function(v)
		local list = {}
		if type(v) == "table" then
			if v[1] ~= nil then
				for _, name in ipairs(v) do
					if type(name) == "string" then
						list[#list + 1] = name
					end
				end
			else
				for name, on in pairs(v) do
					if on and type(name) == "string" then
						list[#list + 1] = name
					end
				end
			end
		end
		S.luckyEvents = list
	end,
})

Tabs.Events:AddParagraph(Tabs.Events, {
	Title = "Discord Webhook",
	Content = "Sends an embed whenever a newly hatched pet is at least as rare as your minimum odds.",
})

Tabs.Events:AddInput(Tabs.Events, {
	Title = "Webhook URL",
	Description = "Leave empty to disable",
	Default = "",
	Placeholder = "https://discord.com/api/webhooks/...",
	Callback = function(text)
		S.webhookUrl = tostring(text or ""):gsub("%s+", "")
	end,
})

local ODDS_OPTIONS = {
	["1 in 1M"] = 1e6,
	["1 in 1B"] = 1e9,
	["1 in 1T"] = 1e12,
	["1 in 1Qa"] = 1e15,
	["1 in 1Qi"] = 1e18,
	["1 in 1Sx"] = 1e21,
	["1 in 1Sp"] = 1e24,
	["1 in 1Oc"] = 1e27,
	["1 in 1No"] = 1e30,
	["1 in 1Dc"] = 1e33,
}

Tabs.Events:AddDropdown(Tabs.Events, {
	Title = "Minimum Odds",
	Description = "Only send pets at least this rare",
	Values = { "1 in 1M", "1 in 1B", "1 in 1T", "1 in 1Qa", "1 in 1Qi", "1 in 1Sx", "1 in 1Sp", "1 in 1Oc", "1 in 1No", "1 in 1Dc" },
	Default = "1 in 1B",
	Multi = false,
	Callback = function(v)
		S.webhookOdds = ODDS_OPTIONS[v] or 1e9
	end,
})

-- Scheduler ------------------------------------------------------------------

local schedModeChoice = "Throw"
local schedMinutes = 10
local blocksPara = nil

local function blocksText()
	if #S.blocks == 0 then
		return "No blocks yet. Choose a mode and minutes, then press Add Block."
	end
	local lines = {}
	for i, b in ipairs(S.blocks) do
		lines[i] = string.format("%d. %s — %d min", i, b.mode == "Throw" and "Auto Throw + 2x Pet Luck" or "Auto Train + 2x Train Speed", b.minutes)
	end
	return table.concat(lines, "\n")
end

local function refreshBlocks()
	setParagraph(blocksPara, blocksText())
end

local function schedTimerText()
	if not schedMode() then
		return "Scheduler is off."
	end
	local left = math.max(0, SCHED.endsAt - os.clock())
	return string.format("Now: %s — block %d/%d — %s left\nLoop: %s left of %s", tostring(SCHED.mode), SCHED.index or 1, #S.blocks, fmtClock(left), fmtClock(schedLoopLeft()), fmtClock(schedLoopTotal()))
end

Tabs.Sched:AddToggle(Tabs.Sched, {
	Title = "Enable Scheduler",
	Description = "Runs your blocks in order on a loop",
	Default = S.schedulerOn,
	Callback = function(v)
		S.schedulerOn = v
		SCHED.index = nil
		SCHED.mode = nil
	end,
})

Tabs.Sched:AddDropdown(Tabs.Sched, {
	Title = "Block Mode",
	Values = { "Throw", "Train" },
	Default = schedModeChoice,
	Multi = false,
	Callback = function(v)
		schedModeChoice = v
	end,
})

Tabs.Sched:AddSlider(Tabs.Sched, {
	Title = "Block Minutes",
	Min = 1,
	Max = 120,
	Rounding = 1,
	Default = schedMinutes,
	Callback = function(v)
		schedMinutes = math.floor(v)
	end,
})

Tabs.Sched:AddButton({
	Title = "Add Block",
	Callback = function()
		S.blocks[#S.blocks + 1] = { mode = schedModeChoice, minutes = math.max(1, math.floor(schedMinutes)) }
		refreshBlocks()
	end,
})

Tabs.Sched:AddButton({
	Title = "Clear Blocks",
	Callback = function()
		S.blocks = {}
		SCHED.index = nil
		SCHED.mode = nil
		refreshBlocks()
	end,
})

schedPara = Tabs.Sched:AddParagraph(Tabs.Sched, {
	Title = "Loop Timer",
	Content = schedTimerText(),
})

blocksPara = Tabs.Sched:AddParagraph(Tabs.Sched, {
	Title = "Blocks",
	Content = blocksText(),
})

-- seed known pets so only newly hatched pets trigger the webhook
pcall(function()
	local d = data()
	if d and type(d.Bag) == "table" then
		for _, pet in ipairs(d.Bag) do
			if pet.id ~= nil then
				knownPets[pet.id] = true
			end
		end
	end
end)

-- unload: stops every loop, removes the hook and the window
unload = function()
	if getgenv().__ThrowAnEggStop ~= stopFlag then
		return
	end
	getgenv().__ThrowAnEggStop = nil
	pcall(stopBench)
	pcall(stopFly)
	S.speedOn = false
	pcall(speedStep)
	S.noclip = false
	pcall(noclipStep)
	pcall(function()
		for _, c in ipairs(conns) do
			c:Disconnect()
		end
	end)
	if hookCleanup then
		pcall(hookCleanup)
		if getgenv().__TossHookCleanup == hookCleanup then
			getgenv().__TossHookCleanup = nil
		end
	end
	local h = getgenv().__ThrowAnEgg
	if type(h) == "table" and h.stopFlag == stopFlag then
		getgenv().__ThrowAnEgg = nil
	end
	pcall(function()
		Window:Destroy()
	end)
	pcall(function()
		for _, c in ipairs(gethui():GetChildren()) do
			if c.Name == "FluentRenewed_Throw An Egg Into Space!" then
				c:Destroy()
			end
		end
	end)
end

-- ============================================================================
-- Configs (own function so it doesn't use up the script's local limit)
-- ============================================================================
;(function()
	local DIR = "ThrowAnEgg/configs"
	local AUTO = "ThrowAnEgg/autoload.txt"
	local PREFIX = "TAE1:"
	local hasFiles = writefile and readfile and isfile and isfolder and makefolder and listfiles and delfile

	local TITLES = {
		autoThrow = "Auto Throw Egg (Frame Perfect)", clickPetLuck = "Auto Click 2x Pet Luck",
		indexCollector = "Auto Index Collector", autoTrain = "Auto Train",
		clickTrainSpeed = "Auto Click 2x Train Speed", equipBest = "Auto Equip Best Pets",
		sellPets = "Auto Sell Extra Pets", claimIndex = "Auto Claim Index",
		claimQuests = "Auto Claim Daily Quests", claimAdvent = "Auto Claim Advent Calendar",
		claimPresents = "Auto Claim Prize Track", upgradeBar = "Auto Upgrade Bar",
		upgradeTrails = "Auto Upgrade Trails", trailTeleport = "Teleport To Trail Shop When Buying",
		freeRewards = "Auto Claim Free Rewards", buySlots = "Auto Buy Pen Slots",
		skipHatch = "Skip Hatch Animation", antiAfk = "Anti AFK",
		autoDismiss = "Auto Dismiss AFK Popups", speedOn = "Speed", speedValue = "Walk Speed",
		flyOn = "Fly", flySpeed = "Fly Speed", noclip = "Noclip", infJump = "Infinite Jump",
		useSuperLucky = "Auto Use SUPER LUCKY Egg", luckyEvents = "Events",
		webhookUrl = "Webhook URL", webhookOdds = "Minimum Odds", schedulerOn = "Enable Scheduler",
	}
	local RANGES = { speedValue = { 16, 300 }, flySpeed = { 10, 300 } }

	local function ensureDirs()
		if not isfolder("ThrowAnEgg") then makefolder("ThrowAnEgg") end
		if not isfolder(DIR) then makefolder(DIR) end
	end

	local function clean(name)
		name = tostring(name or ""):gsub("[^%w _%-]", "")
		return (name:match("^%s*(.-)%s*$") or ""):sub(1, 32)
	end

	local function path(name)
		return DIR .. "/" .. name .. ".json"
	end

	local function list()
		local names = {}
		if hasFiles then
			ensureDirs()
			for _, file in ipairs(listfiles(DIR)) do
				local name = file:match("([^/\\]+)%.json$")
				if name then names[#names + 1] = name end
			end
			table.sort(names)
		end
		return names
	end

	local function autoName()
		if hasFiles and isfile(AUTO) then
			local name = clean(readfile(AUTO))
			if name ~= "" and isfile(path(name)) then return name end
		end
		return nil
	end

	local function snapshot(forSharing)
		local out = {}
		for key in pairs(TITLES) do
			out[key] = S[key]
		end
		out.blocks = S.blocks
		if forSharing then
			out.webhookUrl = nil -- never share your webhook
		end
		return out
	end

	local function decode(text)
		text = tostring(text or ""):match("^%s*(.-)%s*$")
		if text:sub(1, #PREFIX) == PREFIX then
			text = text:sub(#PREFIX + 1)
		end
		local ok, result = pcall(HttpService.JSONDecode, HttpService, text)
		return ok and type(result) == "table" and result or nil
	end

	local function setControl(key, value)
		local control = CFG.controls[TITLES[key]]
		if control then
			local ok, err = pcall(function() control:SetValue(value) end)
			if not ok then warn("[Config] " .. key .. ": " .. tostring(err)) end
		end
	end

	local function apply(cfg)
		-- values first, so toggles start with the right settings
		for key, range in pairs(RANGES) do
			local n = tonumber(cfg[key])
			if n and n == n then
				n = math.floor(math.clamp(n, range[1], range[2]))
				setControl(key, n)
				S[key] = n
			end
		end
		if type(cfg.luckyEvents) == "table" then
			local picked, names = {}, {}
			for _, name in ipairs(cfg.luckyEvents) do
				if name == "Meteor" or name == "Frozen" then
					picked[name] = true
					names[#names + 1] = name
				end
			end
			setControl("luckyEvents", picked)
			S.luckyEvents = names
		end
		for label, odds in pairs(ODDS_OPTIONS) do
			if odds == cfg.webhookOdds then
				setControl("webhookOdds", label)
				S.webhookOdds = odds
			end
		end
		if type(cfg.webhookUrl) == "string" then
			setControl("webhookUrl", cfg.webhookUrl)
			S.webhookUrl = cfg.webhookUrl
		end
		if type(cfg.blocks) == "table" then
			local blocks = {}
			for _, b in ipairs(cfg.blocks) do
				if type(b) == "table" and (b.mode == "Throw" or b.mode == "Train") then
					blocks[#blocks + 1] = { mode = b.mode, minutes = math.floor(math.clamp(tonumber(b.minutes) or 1, 1, 120)) }
				end
			end
			S.blocks = blocks
			SCHED.index, SCHED.mode = nil, nil
			refreshBlocks()
		end
		-- turn things off before turning things on (Throw and Train exclude each other)
		for _, pass in ipairs({ false, true }) do
			for key in pairs(TITLES) do
				if type(S[key]) == "boolean" and cfg[key] == pass and S[key] ~= pass then
					setControl(key, pass)
					S[key] = pass
				end
			end
		end
	end

	-- UI ---------------------------------------------------------------------
	local nameText, importText, selected = "", "", nil
	local dropdown, para, pending

	local function refreshInfo()
		pending = string.format("Selected: %s\nAuto load: %s\nSaved configs: %d", selected or "none", autoName() or "off", #list())
	end

	local function refreshList(pick)
		local names = list()
		selected = table.find(names, pick) and pick or nil
		pcall(function()
			dropdown:SetValues(names)
			dropdown:SetValue(selected)
		end)
		refreshInfo()
	end

	local function save(name)
		ensureDirs()
		writefile(path(name), HttpService:JSONEncode(snapshot(false)))
		refreshList(name)
		notify("Configs", "Saved " .. name)
	end

	local function load(name)
		local cfg = name and isfile(path(name)) and decode(readfile(path(name)))
		if not cfg then
			notify("Configs", "Could not load that config")
			return
		end
		apply(cfg)
		notify("Configs", "Loaded " .. name)
	end

	local function needSelected()
		if selected and isfile(path(selected)) then return true end
		notify("Configs", "Pick a config first")
		return false
	end

	local function confirm(title, content, action)
		Window:Dialog({
			Title = title,
			Content = content,
			Buttons = { { Title = "Yes", Callback = action }, { Title = "Cancel" } },
		})
	end

	local function button(title, description, callback)
		Tabs.Config:AddButton({
			Title = title,
			Description = description,
			Callback = function()
				if not hasFiles then
					notify("Configs", "Your executor has no file functions")
					return
				end
				local ok, err = pcall(callback)
				if not ok then notify("Configs", "Error: " .. tostring(err)) end
			end,
		})
	end

	para = Tabs.Config:AddParagraph(Tabs.Config, { Title = "📁 My Configs", Content = "" })

	dropdown = Tabs.Config:AddDropdown(Tabs.Config, {
		Title = "Saved Config",
		Values = list(),
		Multi = false,
		Callback = function(v)
			selected = v
			refreshInfo()
		end,
	})

	button("Load Selected", "Apply the selected config", function()
		if needSelected() then load(selected) end
	end)
	button("Overwrite Selected", "Save your current settings over it", function()
		if needSelected() then
			local name = selected
			confirm("Overwrite", "Overwrite " .. name .. "?", function() save(name) end)
		end
	end)
	button("Set As Auto Load", "Loads this config every time you execute", function()
		if needSelected() then
			writefile(AUTO, selected)
			refreshInfo()
			notify("Configs", selected .. " will auto load")
		end
	end)
	button("Turn Off Auto Load", nil, function()
		if isfile(AUTO) then delfile(AUTO) end
		refreshInfo()
	end)
	button("Delete Selected", nil, function()
		if needSelected() then
			local name = selected
			confirm("Delete", "Delete " .. name .. "?", function()
				if autoName() == name then delfile(AUTO) end
				delfile(path(name))
				refreshList()
			end)
		end
	end)

	Tabs.Config:AddParagraph(Tabs.Config, { Title = "➕ Create", Content = "Name your current setup and save it." })
	Tabs.Config:AddInput(Tabs.Config, {
		Title = "Config Name",
		Default = "",
		Placeholder = "e.g. overnight",
		Callback = function(v) nameText = v end,
	})
	button("Save New Config", nil, function()
		local name = clean(nameText)
		if name == "" then
			notify("Configs", "Type a name first")
		elseif isfile(path(name)) then
			notify("Configs", "Name taken, use Overwrite Selected")
		else
			save(name)
		end
	end)

	Tabs.Config:AddParagraph(Tabs.Config, { Title = "🔗 Share", Content = "Share codes never include your webhook URL." })
	button("Copy Share Code", "Copies your current settings", function()
		local copy = setclipboard or toclipboard
		if not copy then
			notify("Configs", "Your executor cannot copy to the clipboard")
			return
		end
		copy(PREFIX .. HttpService:JSONEncode(snapshot(true)))
		notify("Configs", "Share code copied")
	end)
	Tabs.Config:AddInput(Tabs.Config, {
		Title = "Paste Share Code",
		Default = "",
		Placeholder = "TAE1:{...}",
		Callback = function(v) importText = v end,
	})
	button("Import Code", "Saves it to your list. Press Load Selected to use it", function()
		local cfg = decode(importText)
		if not cfg then
			notify("Configs", "Invalid share code")
			return
		end
		cfg.webhookUrl = nil -- ignore webhooks from other people
		local base = clean(nameText) ~= "" and clean(nameText) or "imported"
		local name, i = base, 1
		while isfile(path(name)) do
			i += 1
			name = base .. " " .. i
		end
		ensureDirs()
		writefile(path(name), HttpService:JSONEncode(cfg))
		refreshList(name)
		notify("Configs", "Imported as " .. name .. (cfg.sellPets == true and ". Warning: it turns on Auto Sell!" or ""))
	end)

	table.insert(conns, RunService.Heartbeat:Connect(function()
		if pending then
			local text = pending
			pending = nil
			setParagraph(para, text)
		end
	end))
	refreshList(autoName())

	CFG.snapshot = snapshot
	CFG.startup = function()
		local session = getgenv().__ThrowAnEggSession
		getgenv().__ThrowAnEggSession = nil
		if type(session) == "table" then
			apply(session) -- after an auto update, keep what was running
		elseif autoName() then
			local ok, err = pcall(load, autoName())
			if not ok then warn("[Config] auto load failed: " .. tostring(err)) end
		end
	end
end)()

-- status refresh loop
task.spawn(function()
	while not shouldStop() do
		pcall(function()
			local d = data()
			local parts = {}
			local ev = eventActive()
			local mode = schedMode()
			if mode then
				local left = math.max(0, SCHED.endsAt - os.clock())
				parts[#parts + 1] = string.format("Scheduler: %s block %d/%d (%s left, loop %s left)", mode, SCHED.index or 1, #S.blocks, fmtClock(left), fmtClock(schedLoopLeft()))
			end
			if ev then
				local kind, _, remaining = Config.weatherNow(now())
				parts[#parts + 1] = string.format("Event: %s (%ds left)", ev, math.floor(tonumber(remaining) or 0))
			end
			if d then
				parts[#parts + 1] = string.format("Cash $%s | Tosses %s | Lucky Throws %s", bigText(d.Cash), tostring(d.Tosses or 0), tostring(d.LuckyThrows or 0))
			end
			parts[#parts + 1] = "Activity: " .. statusText
			if d and (S.indexCollector or wantsTrain()) then
				local line = gateLine(strengthGate(d))
				if line then
					parts[#parts + 1] = line
				end
			end
			pendingStatusText = table.concat(parts, "\n")
			pendingSchedText = schedTimerText()
		end)
		task.wait(0.5)
	end
end)

getgenv().__ThrowAnEgg = { stopFlag = stopFlag, version = VERSION, S = S, unload = unload, doPerfectThrow = doPerfectThrow, tpForEgg = tpForEgg, eggHasMissing = eggHasMissing, eggMissingSub = eggMissingSub, eggSubName = eggSubName, stateAtTP = stateAtTP, strengthGate = strengthGate, gateLine = gateLine, fmtEta = fmtEta, strengthNum = strengthNum, petOddsIn = petOddsIn, bigText = bigText, stopBench = stopBench, data = data, toggleThrow = toggleThrow, toggleIndex = toggleIndex, toggleTrain = toggleTrain, sellStep = sellStep, unlockStep = unlockStep, freeRewardsStep = freeRewardsStep, skipHatchLanded = skipHatchLanded, antiAfkStep = antiAfkStep, popupStep = popupStep, pressButton = pressButton, speedStep = speedStep, startFly = startFly, stopFly = stopFly, noclipStep = noclipStep, infiniteJump = infiniteJump, tpToBar = tpToBar, tpToPen = tpToPen }

-- auto update: fetch the GitHub file, and if it has an other VERSION, load it in place
-- (the new copy keeps the toggles and blocks from this one and unloads it)
local function checkUpdate()
	local src = game:HttpGet(RAW_URL .. "?t=" .. os.time())
	if type(src) ~= "string" then
		return
	end
	local v = string.match(src, 'VERSION%s*=%s*"([^"]+)"')
	if not v or v == VERSION then
		return
	end
	local fn = loadstring(src, "ThrowAnEgg")
	if not fn then
		return
	end
	getgenv().__ThrowAnEggSession = CFG.snapshot(false)
	getgenv().__ThrowAnEggJustUpdated = true
	fn()
end

task.spawn(function()
	task.wait(15)
	while not shouldStop() do
		pcall(checkUpdate)
		for _ = 1, 60 do
			if shouldStop() then
				break
			end
			task.wait(1)
		end
	end
end)

CFG.startup()
if getgenv().__ThrowAnEggJustUpdated then
	getgenv().__ThrowAnEggJustUpdated = nil
	notify("Throw An Egg", "Updated to version " .. VERSION .. ". RightCtrl minimizes the window.")
else
	notify("Throw An Egg", "Script loaded. RightCtrl minimizes the window.")
end
