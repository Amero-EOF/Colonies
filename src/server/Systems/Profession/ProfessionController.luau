--!strict

const ReplicatedStorage = game:GetService("ReplicatedStorage")

const Shared = ReplicatedStorage.Shared
const Packages = ReplicatedStorage.Packages
const Systems = script.Parent.Parent

const Net = require(Packages.Net)
const ItemsList = require(Shared.Inventory.ItemsList)
const ProfessionData = require(Shared.Profession.ProfessionData)
const ProfessionTypes = require(Shared.Profession.ProfessionTypes)
const ColonyController = require(Systems.Colony.ColonyController)
const ColonyLog = require(Systems.Colony.Components.ColonyLog)
const Notifications = require(Systems.Colony.Components.Notifications)
const Bag = require(Systems.Inventory.Components.Bag)
const InventoryController = require(Systems.Inventory.InventoryController)

type Profession = ProfessionTypes.Profession
type Progress = ProfessionTypes.Progress
type Research = ProfessionTypes.Research

-- A player's professions live in their colony save (ColonyData.Professions): learned from the
-- colonist who works the matching job (ConversationController), trained by XP from everyday
-- actions (AddXp), extended by research scrolls and removed only with an Unlearn Scroll.
const ProfessionController = {}

const rng = Random.new()

local started = false

local function getProgress(player: Player, id: string): Progress?
	const data = ColonyController.GetData(player)
	return if data then data.Professions[id] else nil
end

-- Takes one of an item from the backpack; false when there's none
local function takeItem(player: Player, itemType: string): boolean
	const data = ColonyController.GetData(player)
	const backpack = data and InventoryController.GetBackpack(data)
	const itemId = ItemsList.GetItemId(itemType)
	if not backpack or not itemId or Bag.CountItem(backpack, itemId) < 1 then
		return false
	end
	return Bag.RemoveItem(backpack, itemId, 1) == 1
end

local function lockedResearch(profession: Profession, progress: Progress): { Research }
	const locked = {}
	for _, research in profession.Research do
		if not table.find(progress.Research, research.Id) then
			table.insert(locked, research)
		end
	end
	return locked
end

-- Learns a profession (no checks on who taught it; the conversation does that)
function ProfessionController.Learn(player: Player, id: string): (boolean, string)
	const data = ColonyController.GetData(player)
	if not data then
		return false, "Colony not loaded"
	end
	const reason = ProfessionData.LearnError(data.Professions, id)
	const profession = ProfessionData.Get(id)
	if reason == "Unknown" or not profession then
		return false, "Unknown profession"
	elseif reason == "NotLearnable" then
		return false, `{profession.Name} can't be learned yet`
	elseif reason == "Known" then
		return false, `You already know {profession.Name}`
	elseif reason == "Full" then
		return false, `You already have {ProfessionData.MAX_PROFESSIONS} professions`
	end

	data.Professions[id] = ProfessionData.NewProgress()
	ColonyLog.Add(data, `Learned {profession.Name}`)
	ColonyController.Sync(player)
	return true, `You learned {profession.Name}!`
end

-- Forgets a profession with its XP and research. With `free`, no Unlearn Scroll is needed (dev)
function ProfessionController.Unlearn(player: Player, id: string, free: boolean?): (boolean, string)
	const data = ColonyController.GetData(player)
	const profession = ProfessionData.Get(id)
	if not data or not profession then
		return false, "Unknown profession"
	end
	if not data.Professions[id] then
		return false, `You don't know {profession.Name}`
	end
	if not free and not takeItem(player, ProfessionData.UNLEARN_SCROLL) then
		return false, "You need an Unlearn Scroll"
	end

	data.Professions[id] = nil
	ColonyLog.Add(data, `Unlearned {profession.Name}`)
	ColonyController.Sync(player)
	return true, `You forgot {profession.Name}`
end

-- Gives XP to a learned profession (ignored when it isn't learned). Doesn't sync: the callers
-- already sync after the action that earned it. Returns the levels gained.
function ProfessionController.AddXp(player: Player, id: string, amount: number): number
	const progress = getProgress(player, id)
	const profession = ProfessionData.Get(id)
	if not progress or not profession or amount <= 0 or amount ~= amount then
		return 0
	end

	const startLevel = progress.Level
	progress.Xp += amount
	while progress.Level < ProfessionData.MAX_LEVEL do
		const needed = ProfessionData.XpToNext(progress.Level)
		if progress.Xp < needed then
			break
		end
		progress.Xp -= needed
		progress.Level += 1
	end
	if progress.Level >= ProfessionData.MAX_LEVEL then
		progress.Level = ProfessionData.MAX_LEVEL
		progress.Xp = 0
	end

	const gained = progress.Level - startLevel
	if gained > 0 then
		Notifications.Send(player, "Profession", `{profession.Name} is now level {progress.Level}!`)
	end
	return gained
end

-- Whether any learned profession has unlocked this research id
function ProfessionController.HasResearch(player: Player, researchId: string): boolean
	const data = ColonyController.GetData(player)
	if not data then
		return false
	end
	for _, progress in data.Professions do
		if table.find(progress.Research, researchId) then
			return true
		end
	end
	return false
end

-- Unlocks `researchId` (or a random locked entry when nil) of a learned profession
function ProfessionController.UnlockResearch(
	player: Player,
	id: string,
	researchId: string?
): (boolean, string)
	const profession = ProfessionData.Get(id)
	const progress = getProgress(player, id)
	if not profession then
		return false, "Unknown profession"
	elseif not progress then
		return false, `You need to know {profession.Name} to research it`
	end

	local research: Research? = nil
	if researchId then
		research = ProfessionData.GetResearch(profession, researchId)
		if not research then
			return false, `{profession.Name} has no research "{researchId}"`
		elseif table.find(progress.Research, researchId) then
			return false, `{research.Name} is already unlocked`
		end
	else
		const locked = lockedResearch(profession, progress)
		if #locked == 0 then
			return false, `You've unlocked all {profession.Name} research`
		end
		research = locked[rng:NextInteger(1, #locked)]
	end
	assert(research, "research picked")

	table.insert(progress.Research, research.Id)
	const data = ColonyController.GetData(player)
	if data then
		ColonyLog.Add(data, `Researched {research.Name} ({profession.Name})`)
	end
	ColonyController.Sync(player)
	return true, `Unlocked {research.Name}: {research.Description}`
end

-- "Use" on a research scroll: needs its profession and something left to unlock, else it's kept
local function onUseResearchScroll(player: Player, itemType: unknown): (boolean, string)
	const profession = if typeof(itemType) == "string"
		then ProfessionData.GetByScroll(itemType)
		else nil
	if not profession or not profession.ScrollItem then
		return false, "That's not a research scroll"
	end
	const data = ColonyController.GetData(player)
	const backpack = data and InventoryController.GetBackpack(data)
	const itemId = ItemsList.GetItemId(profession.ScrollItem)
	if not backpack or not itemId or Bag.CountItem(backpack, itemId) < 1 then
		return false, "You don't have that scroll"
	end
	const progress = getProgress(player, profession.Id)
	if not progress then
		return false, `You need to know {profession.Name} to read this scroll`
	end
	if #lockedResearch(profession, progress) == 0 then
		return false, `You've unlocked all {profession.Name} research`
	end

	Bag.RemoveItem(backpack, itemId, 1)
	return ProfessionController.UnlockResearch(player, profession.Id)
end

local function onUnlearn(player: Player, id: unknown): (boolean, string)
	if typeof(id) ~= "string" or not ProfessionData.Get(id) then
		return false, "Unknown profession"
	end
	return ProfessionController.Unlearn(player, id)
end

function ProfessionController.Start()
	if started then
		return
	end
	started = true

	Net:Handle("UseResearchScroll", onUseResearchScroll)
	Net:Handle("UnlearnProfession", onUnlearn)
end

return ProfessionController
