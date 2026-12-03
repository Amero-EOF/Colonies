--!strict

const ProfessionTypes = require(script.Parent.ProfessionTypes)

type Profession = ProfessionTypes.Profession
type Progress = ProfessionTypes.Progress
type Research = ProfessionTypes.Research
type State = ProfessionTypes.State

-- Professions a player can hold at once (Free ones don't count)
const MAX_PROFESSIONS = 2
const MAX_LEVEL = 50
-- XP to go from level N to N + 1 is XP_PER_LEVEL * N
const XP_PER_LEVEL = 50

-- XP granted by the actions that train each profession
const XP = table.freeze({
	Fish = 10,
	Herb = 5,
	Smith = 8,
	-- Crafting a profession's own recipe (RecipeData Profession) trains that profession
	Craft = 6,
})

-- ItemsList item that removes a profession (sold by the merchant)
const UNLEARN_SCROLL = "UnlearnScroll"

-- In display order
const ORDER: { string } = { "Fishing", "Herbalism", "Smithing", "Lockpicking", "Enchanting" }

local function perk(id: string, name: string, description: string): Research
	return { Kind = "Perk", Id = id, Name = name, Description = description }
end

const PROFESSIONS: { [string]: Profession } = {
	Fishing = {
		Id = "Fishing",
		Name = "Fishing",
		TeacherJob = "Fisher",
		TeacherBuilding = "FisherHut",
		Free = false,
		Learnable = true,
		ScrollItem = "FishingResearchScroll",
		Research = {
			perk("PatientAngler", "Patient Angler", "Fish bite a little sooner. (Coming soon)"),
			perk("DeepWaters", "Deep Waters", "A better chance of rare catches. (Coming soon)"),
		},
	},
	Herbalism = {
		Id = "Herbalism",
		Name = "Herbalism",
		TeacherJob = "Farmer",
		TeacherBuilding = "FarmerHut",
		Free = false,
		Learnable = true,
		ScrollItem = "HerbalismResearchScroll",
		Research = {
			perk("GreenThumb", "Green Thumb", "Berry bushes sometimes yield extra. (Coming soon)"),
		},
	},
	Smithing = {
		Id = "Smithing",
		Name = "Smithing",
		TeacherJob = "Blacksmith",
		TeacherBuilding = "BlacksmithHut",
		Free = false,
		Learnable = true,
		ScrollItem = "SmithingResearchScroll",
		Research = {
			perk("TemperedEdges", "Tempered Edges", "Tools you craft last longer. (Coming soon)"),
		},
	},
	Lockpicking = {
		Id = "Lockpicking",
		Name = "Lockpicking",
		TeacherJob = "Builder",
		TeacherBuilding = "BuilderHut",
		Free = true,
		Learnable = true,
		ScrollItem = "LockpickingResearchScroll",
		Research = {
			perk("DeftFingers", "Deft Fingers", "Picks break less often. (Coming soon)"),
			perk("TumblerSense", "Tumbler Sense", "Feel the pins of tougher locks. (Coming soon)"),
		},
	},
	Enchanting = {
		Id = "Enchanting",
		Name = "Enchanting",
		TeacherJob = "Enchanter",
		TeacherBuilding = "EnchanterTower",
		Free = false,
		Learnable = false,
		Research = {},
	},
}

for _, profession in PROFESSIONS do
	for _, research in profession.Research do
		table.freeze(research)
	end
	table.freeze(profession.Research)
	table.freeze(profession)
end

const ProfessionData = {}

ProfessionData.MAX_PROFESSIONS = MAX_PROFESSIONS
ProfessionData.MAX_LEVEL = MAX_LEVEL
ProfessionData.XP = XP
ProfessionData.UNLEARN_SCROLL = UNLEARN_SCROLL
ProfessionData.ORDER = table.freeze(ORDER)
ProfessionData.PROFESSIONS = table.freeze(PROFESSIONS)

function ProfessionData.Get(id: string): Profession?
	return PROFESSIONS[id]
end

-- The profession a colonist with this job teaches
function ProfessionData.GetByTeacherJob(job: string): Profession?
	for _, id in ORDER do
		const profession = PROFESSIONS[id]
		if profession.TeacherJob == job then
			return profession
		end
	end
	return nil
end

-- The profession a research scroll item belongs to
function ProfessionData.GetByScroll(itemType: string): Profession?
	for _, id in ORDER do
		const profession = PROFESSIONS[id]
		if profession.ScrollItem == itemType then
			return profession
		end
	end
	return nil
end

function ProfessionData.GetResearch(profession: Profession, researchId: string): Research?
	for _, research in profession.Research do
		if research.Id == researchId then
			return research
		end
	end
	return nil
end

-- XP needed to go from this level to the next (0 at MAX_LEVEL)
function ProfessionData.XpToNext(level: number): number
	return if level >= MAX_LEVEL then 0 else XP_PER_LEVEL * level
end

-- Learned professions that take a slot
function ProfessionData.CountSlots(state: State): number
	local count = 0
	for id in state do
		const profession = ProfessionData.Get(id)
		if profession and not profession.Free then
			count += 1
		end
	end
	return count
end

-- Why `id` can't be learned now, or nil when it can
function ProfessionData.LearnError(
	state: State,
	id: string
): ("Unknown" | "NotLearnable" | "Known" | "Full")?
	const profession = ProfessionData.Get(id)
	if not profession then
		return "Unknown"
	elseif not profession.Learnable then
		return "NotLearnable"
	elseif state[id] then
		return "Known"
	elseif not profession.Free and ProfessionData.CountSlots(state) >= MAX_PROFESSIONS then
		return "Full"
	end
	return nil
end

function ProfessionData.NewProgress(): Progress
	return { Level = 1, Xp = 0, Research = {} }
end

return table.freeze(ProfessionData)
