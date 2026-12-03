--!strict

const Players = game:GetService("Players")
const StarterGui = game:GetService("StarterGui")
const ReplicatedStorage = game:GetService("ReplicatedStorage")

const Packages = ReplicatedStorage.Packages
const UI = script.UI
const Colony = script.Colony

const vide = require(Packages.vide)
const App = require(UI.App)
const BuildingAmbience = require(Colony.BuildingAmbience)
const CarriageView = require(Colony.CarriageView)
const ColonistStore = require(Colony.ColonistStore)
const ColonistView = require(Colony.ColonistView)
const ColonyStore = require(Colony.ColonyStore)
const ColonyView = require(Colony.ColonyView)
const DayNight = require(Colony.DayNight)
const FieldView = require(Colony.FieldView)
const MineView = require(Colony.MineView)
const NodeView = require(Colony.NodeView)
const ClickTargets = require(Colony.ClickTargets)
const RaidStore = require(Colony.RaidStore)
const RaidView = require(Colony.RaidView)
const RoadView = require(Colony.RoadView)
const SpireTravel = require(Colony.SpireTravel)
const ToolAnimations = require(Colony.ToolAnimations)
const WeatherView = require(Colony.WeatherView)
const YardView = require(Colony.YardView)

-- No hotbar: tools are used from the inventory, the sword from its equipment slot
StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.Backpack, false)

ColonyStore.Start()
ColonyView.Start()
FieldView.Start()
YardView.Start()
RoadView.Start()
MineView.Start()
NodeView.Start()
ClickTargets.Start()
ColonistStore.OnMessage = ColonyStore.Notify
ColonistStore.Start()
ColonistView.Start()
CarriageView.Start()
RaidStore.OnMessage = ColonyStore.Notify
RaidStore.Start()
RaidView.Start()
DayNight.Start()
WeatherView.Start()
BuildingAmbience.Start()
SpireTravel.Start()
ToolAnimations.Start()

vide.mount(App, Players.LocalPlayer:WaitForChild("PlayerGui"))

-- Cmdr console (F2), for testing commands
const requireModule: any = require
requireModule(ReplicatedStorage:WaitForChild("CmdrClient"))
