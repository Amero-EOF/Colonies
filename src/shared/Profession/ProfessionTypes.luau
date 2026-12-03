--!strict

export type ProfessionId = "Fishing" | "Herbalism" | "Smithing" | "Enchanting" | "Lockpicking"

-- "Recipe" unlocks a RecipeData recipe (Recipe = its id); "Perk" is a passive bonus
export type ResearchKind = "Recipe" | "Perk"

-- One thing a research scroll can unlock
export type Research = {
	Kind: ResearchKind,
	Id: string,
	Name: string,
	Description: string,
	-- RecipeData id, for Kind "Recipe"
	Recipe: string?,
}

export type Profession = {
	Id: ProfessionId,
	Name: string,
	-- Colonist job (BuildingData Workplace.Jobs) that teaches it, and its building
	TeacherJob: string,
	TeacherBuilding: string,
	-- Doesn't take one of the MAX_PROFESSIONS slots
	Free: boolean,
	-- false: defined but can't be learned yet (and hidden in the UI)
	Learnable: boolean,
	-- ItemsList ItemType of its research scroll (nil when it has none)
	ScrollItem: string?,
	Research: { Research },
}

-- A learned profession's saved progress
export type Progress = {
	Level: number,
	-- XP toward the next level
	Xp: number,
	-- Unlocked Research ids
	Research: { string },
}

-- Learned professions by ProfessionId (a profession is learned when it has an entry)
export type State = { [string]: Progress }

return 0
