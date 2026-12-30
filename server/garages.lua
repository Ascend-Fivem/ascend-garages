-- Where the garages are. /addgarage and /delgarage write them in data/garages.json.
local FILE = 'data/garages.json'

---@class GarageSpot
---@field x number
---@field y number
---@field z number
---@field w number

---@class Garage
---@field label string
---@field spots GarageSpot[] a vehicle comes out on one of them, and each one opens the garage

---@type Garage[]
local garages = lib.loadJson('data.garages')

local Garages = {}

function Garages.getAll()
    return garages
end

---@param coords vector3
---@param distance number
---@return Garage?
---@return number? spot
function Garages.getNearest(coords, distance)
    local nearest, nearestSpot

    for _, garage in ipairs(garages) do
        for i, spot in ipairs(garage.spots) do
            local spotDistance = #(coords - vec3(spot.x, spot.y, spot.z))

            if spotDistance < distance then
                nearest, nearestSpot, distance = garage, i, spotDistance
            end
        end
    end

    return nearest, nearestSpot
end

local function save()
    if not SaveResourceFile(cache.resource, FILE, json.encode(garages, { indent = true }), -1) then
        lib.print.error(('%s could not be written: this change is lost at the next start'):format(FILE))
    end

    TriggerClientEvent('ascend-garage:setGarages', -1, garages)
end

---@param label string a name that exists already: one more spot for this garage
---@param spot GarageSpot
---@return Garage
function Garages.addSpot(label, spot)
    local garage

    for _, other in ipairs(garages) do
        if other.label:lower() == label:lower() then garage = other end
    end

    if not garage then
        garage = { label = label, spots = {} }
        garages[#garages + 1] = garage
    end

    garage.spots[#garage.spots + 1] = spot
    save()

    return garage
end

---@param garage Garage
---@param spot number
function Garages.removeSpot(garage, spot)
    table.remove(garage.spots, spot)

    for i = #garages, 1, -1 do
        if #garages[i].spots == 0 then table.remove(garages, i) end
    end

    save()
end

return Garages
