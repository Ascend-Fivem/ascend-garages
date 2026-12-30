lib.locale()

local config = require 'config'
local Garages = require 'client.garages'

local Ascend = exports['ascend-base']:GetCoreObject({ 'Functions', 'ZexM' })

local MENU = 'ascend-garage'
local OPEN_DISTANCE = 10.0 -- metres

---@param success boolean?
---@param problem string?
---@param done? string the name of the text if it worked
local function showResult(success, problem, done)
    if not success then return Ascend.Functions.Notify(locale(problem or 'failed'), 'error') end
    if done then Ascend.Functions.Notify(locale(done), 'success') end
end

-- The looks of GTA VI: the colours and the parts of a vehicle in one number ---------------------------

---@param vehicle number
---@return string?
local function getLook(vehicle)
    local look = ZexM.GetVehiclePreset(vehicle)

    return look and ('%d'):format(look)
end

---A vehicle that has just come out isn't always ready: it is asked again.
---@param vehicle number
---@param look? string
---@param plate string
local function dress(vehicle, look, plate)
    for _ = 1, 10 do
        local hasLook = not look or getLook(vehicle) == look or ZexM.SetVehiclePreset(vehicle, math.tointeger(look))

        -- A look replaces the plate: always after it.
        if hasLook and ZexM.SetVehiclePlateText(vehicle, plate) then return end

        Wait(500)

        if not DoesEntityExist(vehicle) then return end
    end
end

-- Out of the garage --------------------------------------------------------------------------------

Ascend.Functions.CreateClientCallback('ascend-garage:spawn', function(cb, data)
    local vehicle, problem = Ascend.ZexM.SpawnVehicle(data.model, data.spot, true)

    if not vehicle then
        Ascend.Functions.Notify(problem, 'error')
        return cb(false)
    end

    local netId = Ascend.ZexM.GetNetworkId(vehicle)

    if not netId then
        DeleteVehicle(vehicle)
        return cb(false)
    end

    CreateThread(function()
        dress(vehicle, data.look, data.plate)
    end)

    cb({ netId = netId, look = data.look or getLook(vehicle) })
end)

RegisterNetEvent('ascend-garage:setPlate', function(netId, plate)
    local vehicle = ZexM.GetVehicleFromNetworkId(netId)
    if vehicle and vehicle ~= 0 then dress(vehicle, nil, plate) end
end)

---@param plate string
local function take(plate)
    local coords = GetEntityCoords(cache.ped)
    local garage = Garages.getNearest(coords, OPEN_DISTANCE)
    if not garage then return showResult(false, 'too_far') end

    local spot = Garages.getFreeSpot(garage, coords)
    if not spot then return showResult(false, 'no_free_spot') end

    showResult(lib.callback.await('ascend-garage:take', false, plate, spot))
end

---@param vehicle { plate: string, name: string }
local function tow(vehicle)
    local choice = lib.alertDialog({
        header = locale('tow_title'),
        content = locale('tow_text', vehicle.name, config.towPrice),
        centered = true,
        cancel = true,
    })

    if choice ~= 'confirm' then return end

    local success, problem = lib.callback.await('ascend-garage:tow', false, vehicle.plate)
    showResult(success, problem, 'towed')
end

---@param vehicle { plate: string, name: string, heldPrice: number }
local function payPolice(vehicle)
    if vehicle.heldPrice < 1 then return showResult(false, 'held') end

    local choice = lib.alertDialog({
        header = locale('held_title'),
        content = locale('held_text', vehicle.name, vehicle.heldPrice),
        centered = true,
        cancel = true,
    })

    if choice == 'confirm' then take(vehicle.plate) end
end

---@param vehicle { plate: string, distance?: number, heldPrice?: number }
---@return string
local function describe(vehicle)
    if vehicle.distance then return locale('vehicle_out', vehicle.plate, vehicle.distance) end
    if not vehicle.heldPrice then return locale('in_garage', vehicle.plate) end
    if vehicle.heldPrice < 1 then return locale('held_by_police', vehicle.plate) end

    return locale('held_for_price', vehicle.plate, vehicle.heldPrice)
end

local function openGarage()
    local garage = Garages.getNearest(GetEntityCoords(cache.ped), OPEN_DISTANCE)
    if not garage then return end

    local vehicles = lib.callback.await('ascend-garage:getVehicles', false)
    if #vehicles == 0 then return showResult(false, 'no_vehicles') end

    local options = {}

    for i, vehicle in ipairs(vehicles) do
        local isOut = vehicle.distance

        options[i] = {
            title = vehicle.name,
            description = describe(vehicle),
            icon = isOut and 'truck-pickup' or vehicle.heldPrice and 'lock' or 'car',
            onSelect = function()
                if isOut then return tow(vehicle) end
                if vehicle.heldPrice then return payPolice(vehicle) end

                take(vehicle.plate)
            end,
        }
    end

    lib.registerContext({ id = MENU, title = garage.label, options = options })
    lib.showContext(MENU)
end

-- ZexM takes the mouse back when a menu of the game opens.
AddEventHandler('sixm:focusLost', function(resource)
    if resource == 'ox_lib' and lib.getOpenContextMenu() == MENU then lib.hideContext() end
end)

-- Into the garage ----------------------------------------------------------------------------------

RegisterNetEvent('ascend-garage:leaveVehicle', function()
    if cache.vehicle then TaskLeaveVehicle(cache.ped, cache.vehicle, 0) end
end)

---@param vehicle number
local function store(vehicle)
    local netId = ZexM.GetVehicleNetworkId(vehicle)
    local success, problem = lib.callback.await('ascend-garage:store', false, netId, getLook(vehicle))

    showResult(success, problem, 'stored')
end

---@param vehicle number
---@return boolean
local function canStore(vehicle)
    return Garages.getNearest(GetEntityCoords(vehicle), config.storeDistance) ~= nil
end

exports.ox_target:addGlobalVehicle({
    name = 'ascend-garage:store',
    icon = 'fas fa-square-parking',
    label = locale('store_vehicle'),
    distance = 3,
    canInteract = function(vehicle)
        return not cache.vehicle and canStore(vehicle)
    end,
    onSelect = function(data)
        store(data.entity)
    end,
})

-- At the wheel, whatever the player aims at.
exports.ox_target:addGlobalOption({
    name = 'ascend-garage:storeOwn',
    icon = 'fas fa-square-parking',
    label = locale('store_vehicle'),
    canInteract = function()
        return cache.vehicle and cache.seat == -1 and canStore(cache.vehicle)
    end,
    onSelect = function()
        if cache.vehicle then store(cache.vehicle) end
    end,
})

-- The garages --------------------------------------------------------------------------------------

---Where the admin stands or is parked, one metre above the ground as for a player.
Ascend.Functions.CreateClientCallback('ascend-garage:getSpot', function(cb)
    local entity = cache.vehicle or cache.ped
    local coords = GetEntityCoords(entity)
    local hasGround, ground = GetGroundZFor_3dCoord(coords.x, coords.y, coords.z + 1.0, false)

    cb({
        x = coords.x,
        y = coords.y,
        z = hasGround and ground + 1.0 or coords.z,
        w = GetEntityHeading(entity),
    })
end)

local spotOptions = {
    {
        name = 'ascend-garage:open',
        icon = 'fas fa-warehouse',
        label = locale('open_garage'),
        distance = 5,
        canInteract = function()
            return not cache.vehicle
        end,
        onSelect = openGarage,
    },
}

RegisterNetEvent('ascend-garage:setGarages', function(garages)
    Garages.set(garages, spotOptions)
end)

CreateThread(function()
    Garages.set(lib.callback.await('ascend-garage:getGarages', false), spotOptions)
end)
