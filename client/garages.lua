-- The garages in the world of this player: the icon on the map, and the circle and the option of each spot.
local MARKER_COLOR = { 0, 162, 255, 130 }
local SPOT_WIDTH = 3.0 -- metres: a vehicle closer than this is in the way

---@type Garage[]
local garages = {}
local blips, markers, zones = {}, {}, {}

local Garages = {}

---@param spot GarageSpot
local function toCoords(spot)
    return vec3(spot.x, spot.y, spot.z)
end

---@param garage Garage
local function addBlip(garage)
    local spot = garage.spots[1]
    local blip = BlipAddForCoords('blip_style_center', spot.x, spot.y, spot.z)

    SetBlipSprite(blip, 'blip_garage')
    SetBlipAsShortRange(blip, true)
    BeginTextCommandSetBlipName('STRING')
    AddTextComponentSubstringPlayerName(garage.label)
    EndTextCommandSetBlipName(blip)

    blips[#blips + 1] = blip
end

---@param spot GarageSpot
---@param options table[]
local function addSpot(spot, options)
    markers[#markers + 1] = ZexM.CreateMarker({
        type = 25,
        pos = vec3(spot.x, spot.y, spot.z - 0.95),
        size = vec3(SPOT_WIDTH, SPOT_WIDTH, SPOT_WIDTH),
        color = MARKER_COLOR,
        distance = 30.0,
    })

    zones[#zones + 1] = exports.ox_target:addSphereZone({
        coords = toCoords(spot),
        radius = 2.0,
        options = options,
    })
end

local function clear()
    for _, blip in ipairs(blips) do RemoveBlip(blip) end
    for _, marker in ipairs(markers) do ZexM.DeleteMarker(marker) end
    for _, zone in ipairs(zones) do exports.ox_target:removeZone(zone) end

    blips, markers, zones = {}, {}, {}
end

---@param list Garage[]
---@param options table[] what a player can do at a spot
function Garages.set(list, options)
    clear()
    garages = list

    for _, garage in ipairs(garages) do
        addBlip(garage)

        for _, spot in ipairs(garage.spots) do
            addSpot(spot, options)
        end
    end
end

---@param coords vector3
---@param distance number
---@return Garage?
function Garages.getNearest(coords, distance)
    local nearest

    for _, garage in ipairs(garages) do
        for _, spot in ipairs(garage.spots) do
            local spotDistance = #(coords - toCoords(spot))

            if spotDistance < distance then
                nearest, distance = garage, spotDistance
            end
        end
    end

    return nearest
end

---@param spot GarageSpot
local function isFree(spot)
    for _, vehicle in ipairs(GetGamePool('CVehicle')) do
        if #(GetEntityCoords(vehicle) - toCoords(spot)) < SPOT_WIDTH then return false end
    end

    return true
end

---@param garage Garage
---@param coords vector3
---@return number? spot the closest one without a vehicle on it
function Garages.getFreeSpot(garage, coords)
    local free, freeDistance

    for i, spot in ipairs(garage.spots) do
        local distance = #(coords - toCoords(spot))

        if (not free or distance < freeDistance) and isFree(spot) then
            free, freeDistance = i, distance
        end
    end

    return free
end

return Garages
