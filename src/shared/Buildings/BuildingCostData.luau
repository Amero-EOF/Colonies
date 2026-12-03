--!strict

-- Building material overrides, edited by the Building Costs Studio plugin (tools/buildingcosts).
-- [BuildingId] = { [level] = { [ItemType] = count } }. Levels not listed use the formulas in
-- BuildingCosts; an empty table makes that level free. Hand edits are fine if they keep this shape.

const BuildingCostData: { [string]: { [number]: { [string]: number } } } = {}

return BuildingCostData
