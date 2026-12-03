--!strict

const ReplicatedStorage = game:GetService("ReplicatedStorage")

const Packages = ReplicatedStorage.Packages
const Shared = ReplicatedStorage.Shared

const vide = require(Packages.vide)
const StormboatData = require(Shared.Merchant.StormboatData)
const WeatherData = require(Shared.Weather.WeatherData)
const MerchantShop = require(script.Parent.MerchantShop)
const StormboatShip = require(script.Parent.StormboatShip)

const cleanup = vide.cleanup
const source = vide.source

-- The Stormboat trader's shop: the merchant shop panel with the Stormboat's offers, drawn while
-- the server-wide weather brings it (the workspace Weather attribute)
local function StormboatShop()
	return MerchantShop({
		Name = StormboatData.NAME,
		Offers = StormboatData.OFFERS,
		BuyRemote = StormboatData.BUY_REMOTE,
		Present = function()
			local weather = source(workspace:GetAttribute(WeatherData.ATTRIBUTE))
			local connection = workspace
				:GetAttributeChangedSignal(WeatherData.ATTRIBUTE)
				:Connect(function()
					weather(workspace:GetAttribute(WeatherData.ATTRIBUTE))
				end)
			cleanup(function()
				connection:Disconnect()
			end)
			return function(): boolean
				return WeatherData.Get(weather()).Stormboat
			end
		end,
		World = function(onTrade)
			return StormboatShip({ OnTrade = onTrade })
		end,
	})
end

return StormboatShop
