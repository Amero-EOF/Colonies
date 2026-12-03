--!strict

-- Daily conversations and colonist quests: plain data and pure functions; the server owns the state.
-- Lines follow the style of Stronghold's Conscript quotes
-- (@url:`https://stronghold.fandom.com/wiki/Conscript/Quotes`): short, eager, "my lord"/"sire".
-- Replies are vague remarks; how a colonist takes one depends on their traits and occupation,
-- and each remark has its own answers so the response fits what was said.

const ColonistData = require(script.Parent.ColonistData)
const ColonistTypes = require(script.Parent.ColonistTypes)
const JobData = require(script.Parent.JobData)

type Colonist = ColonistTypes.Colonist
type Quest = ColonistTypes.Quest

-- A player reply, how far it moves the relationship, and the colonist's matching answers
export type Reply = {
	Text: string,
	Delta: number,
	Good: { string },
	Neutral: { string },
	Bad: { string },
}

type QuestTemplate = {
	Id: string,
	Title: string,
	Ask: string,
	Wants: ColonistTypes.QuestItem,
	Reward: ColonistTypes.QuestItem,
}

-- Relationship section names, 0 Angry -> 5 Happy
const MOODS: { [number]: string } = {
	[0] = "Angry",
	[1] = "Grumpy",
	[2] = "Wary",
	[3] = "Content",
	[4] = "Cheerful",
	[5] = "Happy",
}

-- What the colonist opens with, by relationship section
const GREETINGS: { [number]: { string } } = {
	[0] = {
		"What do you want now?",
		"Leave me be, my lord.",
		"Not you again...",
		"I've nothing to say to you.",
	},
	[1] = { "Yes... my lord?", "Must we talk, sire?", "Hmph. My lord.", "Make it quick, my lord." },
	[2] = { "My lord?", "Sire?", "You called, my lord?", "What is it, sire?" },
	[3] = { "Yes, my lord!", "At your service!", "Ready, sire!", "Your orders, my lord?" },
	[4] = {
		"Good day, my lord!",
		"Always a pleasure, sire!",
		"Ready for anything, my lord!",
		"What can I do for you, sire?",
	},
	[5] = {
		"For you, my lord, anything!",
		"Long live my lord!",
		"A fine day to see you, sire!",
		"I'd follow you anywhere, my lord!",
	},
}

-- Vague remarks, each quietly about one trait; colonists strong in it take it well, weak ones badly.
-- Each remark carries its own answers so the colonist's reply fits what the player said.
type Remark = { Text: string, Good: { string }, Neutral: { string }, Bad: { string } }

const SKILL_REMARKS: { [string]: { Remark } } = {
	Athletics = {
		{
			Text = "Fine weather for a run, eh?",
			Good = {
				"Aye! I ran the walls twice at dawn, my lord!",
				"Perfect for it, sire! Race you?",
			},
			Neutral = { "I suppose it is, my lord.", "A short one, maybe." },
			Bad = { "Run? My knees say otherwise, sire.", "I'd sooner sit, my lord." },
		},
		{
			Text = "You look like you could outrun a horse.",
			Good = {
				"Ha! I nearly did once, my lord!",
				"Give me a head start and I'll prove it, sire!",
			},
			Neutral = { "A slow horse, perhaps.", "Kind of you to say, sire." },
			Bad = { "Is that meant to be funny, sire?", "A horse would laugh at me, my lord." },
		},
	},
	Dexterity = {
		{
			Text = "Nimble fingers make light work.",
			Good = { "Mine never slip, my lord!", "That they do, sire! Watch this." },
			Neutral = { "So they say, my lord.", "Mine get the job done." },
			Bad = { "Mine are all thumbs, sire...", "I dropped three nails this morning, my lord." },
		},
		{
			Text = "Steady hands are worth their weight in gold.",
			Good = { "Then I'm a rich one, my lord!", "Steady as stone, sire!" },
			Neutral = { "Gold would be nice, sire.", "Steady enough, I reckon." },
			Bad = { "Then I'm a pauper, my lord.", "Mine shake like leaves, sire." },
		},
	},
	Strength = {
		{
			Text = "Plenty of heavy lifting today.",
			Good = { "Bring it on, my lord!", "Pile it high, sire! I'll carry the lot." },
			Neutral = { "I'll manage my share, my lord.", "As ever, sire." },
			Bad = { "My back aches just hearing it, sire.", "Must I, my lord?" },
		},
		{
			Text = "Those barrels won't carry themselves.",
			Good = { "Two at a time, my lord!", "Leave them to me, sire!" },
			Neutral = { "I'll get to them, my lord.", "No, I suppose not." },
			Bad = { "Nor will I, sire. Too heavy.", "Find someone stronger, my lord." },
		},
	},
	Agility = {
		{
			Text = "Light on your feet, as ever.",
			Good = { "Like a cat, my lord!", "Never miss a step, sire!" },
			Neutral = { "I try, my lord.", "Most days, sire." },
			Bad = {
				"Are you mocking me, sire? I trip over my own boots.",
				"Light? Hardly, my lord.",
			},
		},
		{
			Text = "Quick as a hare, some say.",
			Good = { "Quicker, my lord!", "They speak true, sire!" },
			Neutral = { "Some say a lot of things.", "Quick enough, my lord." },
			Bad = { "More like a tortoise, sire.", "Whoever said that was lying, my lord." },
		},
	},
	Stamina = {
		{
			Text = "Long day ahead, I'd wager.",
			Good = { "The longer the better, my lord!", "I could work till moonrise, sire!" },
			Neutral = { "Aren't they all, my lord?", "I'll see it through." },
			Bad = { "I'm tired already, sire.", "Don't remind me, my lord." },
		},
		{
			Text = "Still going strong at sundown?",
			Good = { "Strong as at sunrise, my lord!", "Always, sire!" },
			Neutral = { "Going, at least, my lord.", "Mostly, sire." },
			Bad = { "I'm asleep by sundown, sire.", "Barely standing, my lord." },
		},
	},
	Mana = {
		{
			Text = "Strange lights in the sky last night...",
			Good = {
				"You saw them too, my lord? They called to me!",
				"I felt them in my bones, sire!",
			},
			Neutral = { "Can't say I noticed, my lord.", "Odd, that." },
			Bad = {
				"Witchery! Keep it away from me, sire.",
				"I'd rather not think on it, my lord.",
			},
		},
		{
			Text = "Do you ever feel the air hum?",
			Good = { "Always, my lord! Today it sings.", "Aye! Like a plucked string, sire." },
			Neutral = { "Can't say I do, my lord.", "Only near the forge, sire." },
			Bad = { "That's just bees, sire.", "You're scaring me, my lord." },
		},
	},
	Adaptability = {
		{
			Text = "Things change quickly around here.",
			Good = { "Keeps life interesting, my lord!", "I'll keep up, sire!" },
			Neutral = { "That they do, my lord.", "I'm getting used to it." },
			Bad = {
				"Too quickly, sire. I liked it how it was.",
				"Must everything change, my lord?",
			},
		},
		{
			Text = "New faces, new walls, new troubles.",
			Good = { "And new chances, my lord!", "I'll take them all on, sire!" },
			Neutral = { "Aye, plenty of all three.", "Such is a colony, my lord." },
			Bad = { "Mostly troubles, sire.", "I miss the old faces, my lord." },
		},
	},
	Focus = {
		{
			Text = "Mind on your work, I see.",
			Good = { "Always, my lord!", "Nothing gets past me, sire!" },
			Neutral = { "Most of the time, my lord.", "Trying to be, sire." },
			Bad = { "Sorry, sire, what was that?", "My mind's off wandering, my lord." },
		},
		{
			Text = "Not easily distracted, are you?",
			Good = { "Not for a moment, my lord!", "Not I, sire!" },
			Neutral = { "Depends on the day, my lord.", "Now and then, sire." },
			Bad = { "Ooh, a butterfly... sorry, my lord?", "Very easily, sire." },
		},
	},
	Creativity = {
		{
			Text = "Seen anything beautiful lately?",
			Good = {
				"The sunrise over the fields, my lord! I could paint it.",
				"Everywhere I look, sire!",
			},
			Neutral = { "A nice tree, maybe.", "Not much, my lord." },
			Bad = { "Beautiful? Mud and more mud, sire.", "I don't see the point, my lord." },
		},
		{
			Text = "The colony could use some colour.",
			Good = { "I've ideas for that, my lord!", "Banners! Flowers! Leave it to me, sire!" },
			Neutral = { "Wouldn't hurt, my lord.", "Perhaps, sire." },
			Bad = { "Grey suits it fine, sire.", "Colour won't fill bellies, my lord." },
		},
	},
	Knowledge = {
		{
			Text = "Read any good books?",
			Good = { "Three this week, my lord!", "Oh, sire, let me tell you about one!" },
			Neutral = { "One or two, my lord.", "Not lately, sire." },
			Bad = { "I can't read, sire.", "Books? What for, my lord?" },
		},
		{
			Text = "There's always more to learn.",
			Good = { "And I mean to learn it all, my lord!", "Wise words, sire!" },
			Neutral = { "I suppose there is, my lord.", "In time, sire." },
			Bad = { "I know enough, sire.", "My head's full already, my lord." },
		},
	},
	Intelligence = {
		{
			Text = "Puzzled out anything new?",
			Good = { "A better way to stack the logs, my lord!", "Plenty, sire! Want to hear?" },
			Neutral = { "Nothing worth telling, my lord.", "Working on it, sire." },
			Bad = { "Puzzles give me headaches, sire.", "Not a thing, my lord." },
		},
		{
			Text = "A sharp mind is a rare thing.",
			Good = { "Then I'm a rare one, my lord!", "Sharp as an axe, sire!" },
			Neutral = { "So it is, my lord.", "Rare indeed, sire." },
			Bad = { "Are you calling me dull, sire?", "Mine's more of a spoon, my lord." },
		},
	},
}

-- Answers to "How's the <job> trade treating you?"
const JOB_REACTIONS = {
	Good = {
		"Couldn't be better, my lord! I was born for it.",
		"Splendidly, sire! Best work in the colony.",
	},
	Neutral = { "Well enough, my lord.", "It pays the bread, sire." },
	Bad = { "Poorly, sire. I'm no good at it.", "Don't ask, my lord. Maybe another trade?" },
}

-- Answers to "Teach me <profession>", by outcome
const TEACH_LINES: { [string]: { string } } = {
	Learned = {
		"Watch closely, my lord. Like so... you have it!",
		"An honour to teach you, sire. You'll be a natural.",
	},
	Known = {
		"You know it as well as I do, my lord!",
		"There's nothing more I can teach you, sire.",
	},
	Full = {
		"Your head's too full of other trades, sire. Forget one first.",
		"Two crafts are plenty for any lord. Unlearn one, then come back.",
	},
	NotLearnable = {
		"Forgive me, my lord, that art can't be taught. Not yet.",
		"Some secrets I must keep, sire. Perhaps one day.",
	},
}

-- Once today's conversation is used up
const BUSY_LINES = {
	"We've spoken today, my lord. Back to work!",
	"Tomorrow, sire. There's work to be done.",
	"I've chores waiting, my lord. Another day?",
}

const QUEST_LINES: { [string]: { string } } = {
	Accept = {
		"I knew I could count on you, my lord!",
		"Bless you, sire!",
		"Right you are, my lord!",
	},
	Decline = {
		"Hmph. I'll manage alone then.",
		"As you wish... my lord.",
		"I see how it is, sire.",
	},
	Complete = {
		"You're a true lord, my lord!",
		"Bless you, sire! Take this, with my thanks.",
		"For the colony!",
	},
}

const QUESTS: { QuestTemplate } = {
	{
		Id = "Firewood",
		Title = "Firewood",
		Ask = "The nights are cold, my lord. Could you spare some wood?",
		Wants = { ItemType = "Wood", Quantity = 10 },
		Reward = { ItemType = "Food", Quantity = 5 },
	},
	{
		Id = "Rations",
		Title = "Rations",
		Ask = "My belly's empty, sire. A little food?",
		Wants = { ItemType = "Food", Quantity = 5 },
		Reward = { ItemType = "Stone", Quantity = 10 },
	},
	{
		Id = "Masonry",
		Title = "Masonry",
		Ask = "I need stone to mend my wall, my lord.",
		Wants = { ItemType = "Stone", Quantity = 10 },
		Reward = { ItemType = "Wood", Quantity = 12 },
	},
	{
		Id = "Prospecting",
		Title = "Prospecting",
		Ask = "Bring me ore and I'll make it worth your while, sire!",
		Wants = { ItemType = "Ore", Quantity = 5 },
		Reward = { ItemType = "Food", Quantity = 8 },
	},
}

local function pick<T>(list: { T }, random: Random): T
	return list[random:NextInteger(1, #list)]
end

-- 0-1 for how good the colonist is at a trait
local function getSkillScore(colonist: Colonist, skill: string): number
	local value = colonist.Skills[skill] or ColonistData.SKILL_MIN
	return (value - ColonistData.SKILL_MIN) / (ColonistData.SKILL_MAX - ColonistData.SKILL_MIN)
end

-- -TALK_MAX_DELTA (worst) to +TALK_MAX_DELTA (best) from a 0-1 score
local function toDelta(score: number): number
	return ColonistData.TALK_MAX_DELTA * (2 * math.clamp(score, 0, 1) - 1)
end

const Conversation = {}

-- Relationship section (0-5) a value falls in
function Conversation.GetStep(relationship: number): number
	return math.clamp(math.floor(relationship), 0, ColonistData.RELATIONSHIP_MAX)
end

function Conversation.GetMood(relationship: number): string
	return MOODS[Conversation.GetStep(relationship)]
end

function Conversation.AddRelationship(colonist: Colonist, delta: number)
	colonist.Relationship =
		math.clamp(colonist.Relationship + delta, 0, ColonistData.RELATIONSHIP_MAX)
end

-- One conversation per colonist per DayCycle day
function Conversation.CanTalk(colonist: Colonist, day: number): boolean
	return colonist.TalkedDay ~= day
end

function Conversation.GetGreeting(colonist: Colonist, random: Random): string
	return pick(GREETINGS[Conversation.GetStep(colonist.Relationship)], random)
end

function Conversation.GetBusyLine(random: Random): string
	return pick(BUSY_LINES, random)
end

function Conversation.GetTeachLine(
	kind: "Learned" | "Known" | "Full" | "NotLearnable",
	random: Random
): string
	return pick(TEACH_LINES[kind], random)
end

function Conversation.GetQuestLine(kind: "Accept" | "Decline" | "Complete", random: Random): string
	return pick(QUEST_LINES[kind], random)
end

-- What the colonist says about their quest when spoken to
function Conversation.GetQuestPrompt(quest: Quest): string
	return if quest.State == "Pending"
		then quest.Ask
		else `Have you brought the {quest.Wants.ItemType:lower()}, my lord?`
end

-- REPLY_COUNT remarks about different traits; one is about their occupation when they have one
function Conversation.RollReplies(colonist: Colonist, random: Random): { Reply }
	local skills = table.clone(ColonistData.SKILLS)
	local replies: { Reply } = {}
	local job = colonist.Job and JobData.Get(colonist.Job)
	if colonist.Job and job then
		local score = getSkillScore(colonist, job.Primary)
		if job.Secondary then
			score = (score + getSkillScore(colonist, job.Secondary)) / 2
		end
		table.insert(replies, {
			Text = `How's the {colonist.Job:lower()} trade treating you?`,
			Delta = toDelta(score),
			Good = JOB_REACTIONS.Good,
			Neutral = JOB_REACTIONS.Neutral,
			Bad = JOB_REACTIONS.Bad,
		})
	end
	while #replies < ColonistData.REPLY_COUNT and #skills > 0 do
		local skill = table.remove(skills, random:NextInteger(1, #skills)) :: string
		local remarks = SKILL_REMARKS[skill]
		if remarks then
			local remark = pick(remarks, random)
			table.insert(replies, {
				Text = remark.Text,
				Delta = toDelta(getSkillScore(colonist, skill)),
				Good = remark.Good,
				Neutral = remark.Neutral,
				Bad = remark.Bad,
			})
		end
	end
	for i = #replies, 2, -1 do
		local j = random:NextInteger(1, i)
		replies[i], replies[j] = replies[j], replies[i]
	end
	return replies
end

-- Uses up today's conversation and moves the relationship bar; returns the colonist's reaction
function Conversation.ApplyReply(
	colonist: Colonist,
	reply: Reply,
	day: number,
	random: Random
): string
	colonist.TalkedDay = day
	Conversation.AddRelationship(colonist, reply.Delta)
	local third = ColonistData.TALK_MAX_DELTA / 3
	local kind = if reply.Delta > third
		then "Good"
		elseif reply.Delta < -third then "Bad"
		else "Neutral"
	return pick(reply[kind], random)
end

-- Colonists whose quest is still awaiting the player's answer
function Conversation.CountPendingQuests(colonists: { Colonist }): number
	local count = 0
	for _, colonist in colonists do
		if colonist.Quest and colonist.Quest.State == "Pending" then
			count += 1
		end
	end
	return count
end

-- Rolls the chance of the colonist asking for a quest (at most MAX_PENDING_QUESTS awaiting an answer)
function Conversation.RollQuest(colonists: { Colonist }, colonist: Colonist, random: Random): Quest?
	if
		colonist.Quest
		or colonist.Leaving
		or Conversation.CountPendingQuests(colonists) >= ColonistData.MAX_PENDING_QUESTS
		or random:NextNumber() >= ColonistData.QUEST_CHANCE
	then
		return nil
	end
	local template = pick(QUESTS, random)
	local quest: Quest = {
		Id = template.Id,
		Title = template.Title,
		Ask = template.Ask,
		Wants = table.clone(template.Wants),
		Reward = table.clone(template.Reward),
		State = "Pending",
	}
	colonist.Quest = quest
	return quest
end

-- "Bring 10 Wood - reward: 5 Food"
function Conversation.Describe(quest: Quest): string
	return `Bring {quest.Wants.Quantity} {quest.Wants.ItemType} - reward: {quest.Reward.Quantity} {quest.Reward.ItemType}`
end

return Conversation
