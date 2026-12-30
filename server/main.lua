lib.locale()

local config = require 'config'
local Garages = require 'server.garages'
local Vehicles = require 'server.vehicles'

local Ascend = exports['ascend-base']:GetCoreObject({ 'Functions', 'Commands' })

local OPEN_DISTANCE = 15.0 -- metres, from the player to a spot of the garage
local ARRIVAL_DISTANCE = 20.0 -- metres, from a new vehicle to its spot

---@param source number
local function getCoords(source)
    return GetEntityCoords(GetPlayerPed(source))
end

---@param vehicle table
local function getVehicleCoords(vehicle)
    return vec3(vehicle.x, vehicle.y, vehicle.z)
end

---@param source number
---@return string?
local function getCitizenId(source)
    local player = Ascend.Functions.GetPlayer(source)

    return player and player.PlayerData.citizenid
end

---@type table<string, true?>
local busyPlates = {}

---One thing at a time for each vehicle: two clicks can't take it out twice.
---@param plate string
---@param action fun(): boolean, string?
---@return boolean success
---@return string? problem the name of a text
local function whileLocked(plate, action)
    if busyPlates[plate] then return false, 'busy' end

    busyPlates[plate] = true
    local success, result, problem = pcall(action)
    busyPlates[plate] = nil

    if not success then
        lib.print.error(result)
        return false, 'failed'
    end

    return result, problem
end

-- The list -----------------------------------------------------------------------------------------

lib.callback.register('ascend-garage:getGarages', function()
    return Garages.getAll()
end)

lib.callback.register('ascend-garage:getVehicles', function(source)
    local citizenId = getCitizenId(source)
    if not citizenId then return {} end

    local coords = getCoords(source)
    local vehicles = {}

    for _, owned in ipairs(Vehicles.getAll(citizenId)) do
        local info = Vehicles.getInfo(owned.vehicle)

        if info then
            local out = Vehicles.findOut(owned.plate)

            vehicles[#vehicles + 1] = {
                plate = owned.plate,
                name = ('%s %s'):format(info.brand, info.name),
                distance = out and math.floor(#(coords - getVehicleCoords(out))),
                heldPrice = Vehicles.isHeld(owned) and owned.depotprice or nil,
            }
        end
    end

    return vehicles
end)

-- Out of the garage --------------------------------------------------------------------------------

---@param netId any what the game of the player answered
---@param known table<number, true> the vehicles that were already there
---@param spot GarageSpot
---@return boolean
local function isNewVehicle(netId, known, spot)
    if math.type(netId) ~= 'integer' or known[netId] then return false end

    local stop = GetGameTimer() + 3000
    local vehicle = ZexM.GetNetworkVehicle(netId)

    while not vehicle and GetGameTimer() < stop do
        Wait(100)
        vehicle = ZexM.GetNetworkVehicle(netId)
    end

    return vehicle ~= nil and #(getVehicleCoords(vehicle) - vec3(spot.x, spot.y, spot.z)) < ARRIVAL_DISTANCE
end

---@param source number
---@param owned OwnedVehicle
---@param spot GarageSpot
---@return boolean success
---@return string? problem
local function takeOut(source, owned, spot)
    if Vehicles.findOut(owned.plate) then return false, 'already_out' end

    local known = {}

    for _, vehicle in ipairs(ZexM.GetNetworkVehicles()) do
        known[vehicle.id] = true
    end

    -- Only the game of a player can make a vehicle.
    local made = Ascend.Functions.TriggerClientCallback('ascend-garage:spawn', source, {
        model = owned.vehicle,
        plate = owned.plate,
        look = Vehicles.getLook(owned),
        spot = spot,
    })

    if type(made) ~= 'table' or not isNewVehicle(made.netId, known, spot) then return false, 'failed' end

    if not ZexM.SetVehicleKey(made.netId, owned.plate) then
        ZexM.DeleteNetworkEntity(made.netId)
        return false, 'failed'
    end

    local engine = math.max(owned.engine or 1000, config.minEngineHealth)
    if engine < 1000 then ZexM.SetVehicleEngineHealth(made.netId, engine / 1000) end

    Vehicles.setLook(owned, made.look)
    Vehicles.setOut(owned.plate)

    return true
end

---@param source number
---@param owned OwnedVehicle one the police holds
---@return string? problem
local function payPolice(source, owned)
    local price = owned.depotprice or 0
    if price < 1 then return 'held' end

    local player = Ascend.Functions.GetPlayer(source)
    -- ascend-base lets a bank account go under 0: the police doesn't.
    if not player or player.PlayerData.money.bank < price then return 'no_money' end
    if not player.Functions.RemoveMoney('bank', price, 'garage-police') then return 'no_money' end

    if GetResourceState('ascend-banking') == 'started' then
        exports['ascend-banking']:AddMoney('police', price, owned.plate)
    end

    Vehicles.release(owned.plate)
end

---@param plate string
---@param spotIndex number the first free one, for the player
lib.callback.register('ascend-garage:take', function(source, plate, spotIndex)
    local garage = Garages.getNearest(getCoords(source), OPEN_DISTANCE)
    local spot = garage and garage.spots[spotIndex]
    if not spot then return false, 'too_far' end

    local citizenId = getCitizenId(source)
    local owned = citizenId and Vehicles.get(citizenId, plate)
    if not owned or not Vehicles.getInfo(owned.vehicle) then return false, 'not_yours' end

    return whileLocked(plate, function()
        -- It may have changed while the player was looking at the list.
        owned = Vehicles.get(citizenId, plate)
        if not owned then return false, 'not_yours' end

        if Vehicles.isHeld(owned) then
            local problem = payPolice(source, owned)
            if problem then return false, problem end
        end

        return takeOut(source, owned, spot)
    end)
end)

-- Into the garage ----------------------------------------------------------------------------------

---@param netId number
---@return boolean isEmpty
local function emptyVehicle(netId)
    for _, player in pairs(ZexM.GetVehicleOccupants(netId)) do
        TriggerClientEvent('ascend-garage:leaveVehicle', player)
    end

    local stop = GetGameTimer() + 8000

    while next(ZexM.GetVehicleOccupants(netId)) do
        if GetGameTimer() > stop then return false end

        Wait(100)
    end

    return true
end

---@param netId number
---@param look? string
lib.callback.register('ascend-garage:store', function(source, netId, look)
    local citizenId = getCitizenId(source)
    local vehicle = math.type(netId) == 'integer' and ZexM.GetNetworkVehicle(netId)
    local owned = citizenId and vehicle and Vehicles.get(citizenId, vehicle.key)
    if not owned then return false, 'not_yours' end

    local coords = getVehicleCoords(vehicle)
    local garage = Garages.getNearest(coords, config.storeDistance + 5.0)
    if not garage or #(getCoords(source) - coords) > OPEN_DISTANCE then return false, 'too_far' end

    return whileLocked(owned.plate, function()
        if not emptyVehicle(netId) then return false, 'in_use' end

        local parked = Vehicles.findOut(owned.plate)
        if not Vehicles.remove(owned.plate) then return false, 'failed' end

        Vehicles.setLook(owned, look)
        Vehicles.setStored(owned, garage.label, parked and parked.engineHealth)

        return true
    end)
end)

---@param plate string
lib.callback.register('ascend-garage:tow', function(source, plate)
    local garage = Garages.getNearest(getCoords(source), OPEN_DISTANCE)
    if not garage then return false, 'too_far' end

    local player = Ascend.Functions.GetPlayer(source)
    local owned = player and Vehicles.get(player.PlayerData.citizenid, plate)
    if not owned then return false, 'not_yours' end

    return whileLocked(plate, function()
        local vehicle = Vehicles.findOut(plate)
        if not vehicle then return true end
        if next(ZexM.GetVehicleOccupants(vehicle.id)) then return false, 'in_use' end
        if player.PlayerData.money.bank < config.towPrice then return false, 'no_money' end
        if not Vehicles.remove(plate) then return false, 'failed' end

        if config.towPrice > 0 then player.Functions.RemoveMoney('bank', config.towPrice, 'garage-tow') end

        Vehicles.setStored(owned, garage.label, vehicle.engineHealth)

        return true
    end)
end)

-- New vehicles -------------------------------------------------------------------------------------

---@param source number
---@param model string
---@return string? plate
---@return string? problem
local function giveVehicle(source, model)
    local player = Ascend.Functions.GetPlayer(source)
    if not player then return nil, locale('unknown_player') end
    if not Vehicles.getInfo(model) then return nil, locale('unknown_model', model) end

    return Vehicles.create(player.PlayerData, model)
end

-- For the scripts that sell or give vehicles.
exports('GiveVehicle', giveVehicle)

---Makes a vehicle that is out belong to a player, with what is in its trunk.
---@param source number
---@param netId number
---@param model string only the games know it
---@return string? plate
---@return string? problem
local function claimVehicle(source, netId, model)
    local player = Ascend.Functions.GetPlayer(source)
    if not player then return nil, locale('unknown_player') end
    if not Vehicles.getInfo(model) then return nil, locale('unknown_model', model) end

    local vehicle = math.type(netId) == 'integer' and ZexM.GetNetworkVehicle(netId)
    local key = vehicle and vehicle.key
    if not key then return nil, locale('failed') end
    if Vehicles.exists(key) then return nil, locale('has_owner') end

    local plate = Vehicles.create(player.PlayerData, model)

    if not ZexM.SetVehicleKey(netId, plate) then
        Vehicles.delete(plate)
        return nil, locale('failed')
    end

    Vehicles.setOut(plate)

    if GetResourceState('ox_inventory') == 'started' then exports.ox_inventory:UpdateVehicle(key, plate) end

    TriggerClientEvent('ascend-garage:setPlate', source, netId, plate)

    return plate
end

exports('ClaimVehicle', claimVehicle)

-- For the police -------------------------------------------------------------------------------------

---Takes a vehicle away from its owner. If it is out, it is removed.
---@param plate string
---@param price? number what the owner pays in a garage to get it back. nil or 0: only the police gives it back
---@return boolean isDone
exports('Impound', function(plate, price)
    if type(plate) ~= 'string' or not Vehicles.exists(plate) then return false end

    return (whileLocked(plate, function()
        local vehicle = Vehicles.findOut(plate)
        if not Vehicles.remove(plate) then return false, 'failed' end

        Vehicles.setHeld(plate, math.max(0, math.floor(tonumber(price) or 0)), vehicle and vehicle.engineHealth)

        return true
    end))
end)

---@param plate string
---@return boolean isDone
exports('Release', function(plate)
    return type(plate) == 'string' and Vehicles.release(plate)
end)

---@param model string
---@return string
local function getModelName(model)
    local info = Vehicles.getInfo(model)

    return info and ('%s %s'):format(info.brand, info.name) or model
end

---@return { plate: string, name: string, price: number }[]
exports('GetImpounded', function()
    local list = {}

    for i, owned in ipairs(Vehicles.getHeld()) do
        list[i] = { plate = owned.plate, name = getModelName(owned.vehicle), price = owned.depotprice }
    end

    return list
end)

---@param plate string
---@return { citizenid: string, name: string }? owner nil if it belongs to nobody
exports('GetOwner', function(plate)
    local owned = type(plate) == 'string' and Vehicles.getOwner(plate)

    return owned and { citizenid = owned.citizenid, name = getModelName(owned.vehicle) } or nil
end)

-- Commands -----------------------------------------------------------------------------------------

---@param source number 0 for the console of the server
---@param text string
---@param kind 'success' | 'error'
local function answer(source, text, kind)
    if source == 0 then return print(text) end

    Ascend.Functions.Notify(source, text, kind)
end

Ascend.Commands.Add('givecar', locale('help_givecar'), {
    { name = 'id', help = locale('help_givecar_id') },
    { name = 'model', help = locale('help_givecar_model') },
}, true, function(source, args)
    local target, model = tonumber(args[1]), args[2]:lower()
    local plate, problem = giveVehicle(target, model)
    if not plate then return answer(source, problem, 'error') end

    local name = Vehicles.getInfo(model).name

    answer(source, locale('given', GetPlayerName(target), name, plate), 'success')
    Ascend.Functions.Notify(target, locale('received', name, plate), 'success')
end, 'admin')

Ascend.Commands.Add('addgarage', locale('help_addgarage'), {
    { name = 'name', help = locale('help_addgarage_name') },
}, true, function(source, args)
    if source == 0 then return print(locale('only_in_game')) end

    local spot = Ascend.Functions.TriggerClientCallback('ascend-garage:getSpot', source)
    if not spot then return answer(source, locale('failed'), 'error') end

    local garage = Garages.addSpot(table.concat(args, ' '), spot)

    answer(source, locale('spot_added', garage.label, #garage.spots), 'success')
end, 'admin')

Ascend.Commands.Add('delgarage', locale('help_delgarage'), {}, false, function(source)
    if source == 0 then return print(locale('only_in_game')) end

    local garage, spot = Garages.getNearest(getCoords(source), 5.0)
    if not garage then return answer(source, locale('no_spot_here'), 'error') end

    Garages.removeSpot(garage, spot)
    answer(source, locale('spot_removed', garage.label), 'success')
end, 'admin')

CreateThread(function()
    while not exports['ascend-base']:IsDatabaseReady() do Wait(500) end

    Vehicles.storeMissing()
end)
