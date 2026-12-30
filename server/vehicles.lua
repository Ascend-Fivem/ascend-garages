-- The vehicles that belong to players: the table player_vehicles.
--
-- The plate is also the key of the vehicle on ZexM. ox_inventory keeps the trunk and the glovebox under this key, and it
-- tells if the vehicle is out: one that was destroyed or removed is back in the garage at once.
local config = require 'config'

local Vehicles = {}

local HELD = 2 -- the state of a vehicle the police holds

---@class OwnedVehicle
---@field plate string
---@field vehicle string its model
---@field mods? string
---@field engine? number
---@field state? number
---@field depotprice? number what the owner pays to the police to get it back. 0: only the police gives it back

---@param model string
---@return { name: string, brand: string, type: string, hash: number }? info nil if a garage doesn't take it
function Vehicles.getInfo(model)
    local info = exports['ascend-base']:GetShared('Vehicles')[model]

    return info and config.types[info.type] and info or nil
end

---@param citizenId string
---@return OwnedVehicle[]
function Vehicles.getAll(citizenId)
    return MySQL.query.await('SELECT plate, vehicle, state, depotprice FROM player_vehicles WHERE citizenid = ? ORDER BY vehicle, plate', { citizenId })
end

---@param citizenId string
---@param plate string
---@return OwnedVehicle?
function Vehicles.get(citizenId, plate)
    if type(plate) ~= 'string' then return end

    return MySQL.single.await('SELECT plate, vehicle, mods, engine, state, depotprice FROM player_vehicles WHERE plate = ? AND citizenid = ?', {
        plate,
        citizenId,
    })
end

---@return string
local function getFreePlate()
    while true do
        local plate = lib.string.random('11AAA111')
        if not Vehicles.exists(plate) then return plate end
    end
end

---@param playerData table
---@param model string
---@return string plate
function Vehicles.create(playerData, model)
    local plate = getFreePlate()

    MySQL.insert.await('INSERT INTO player_vehicles (license, citizenid, vehicle, hash, mods, plate, state) VALUES (?, ?, ?, ?, ?, ?, 1)', {
        playerData.license,
        playerData.citizenid,
        model,
        tostring(joaat(model)),
        '{}',
        plate,
    })

    return plate
end

---@param plate string
---@return boolean
function Vehicles.exists(plate)
    return MySQL.scalar.await('SELECT 1 FROM player_vehicles WHERE plate = ?', { plate }) ~= nil
end

---@param plate string
function Vehicles.delete(plate)
    MySQL.update.await('DELETE FROM player_vehicles WHERE plate = ?', { plate })
end

---The number of a look has too many digits for some JSON readers: it travels as text.
---@param look any what the game of a player answered
---@return string?
local function toLook(look)
    return type(look) == 'string' and #look <= 20 and look:match('^%-?%d+$') or nil
end

---@param owned OwnedVehicle
---@return string?
function Vehicles.getLook(owned)
    return toLook((json.decode(owned.mods or '{}') or {}).look)
end

---@param owned OwnedVehicle
---@param look any
function Vehicles.setLook(owned, look)
    look = toLook(look)
    if not look or look == Vehicles.getLook(owned) then return end

    local mods = json.decode(owned.mods or '{}') or {}
    mods.look = look

    MySQL.update.await('UPDATE player_vehicles SET mods = ? WHERE plate = ?', { json.encode(mods), owned.plate })
end

---For the scripts that read this table: 0 out, 1 in the garage.
---@param plate string
function Vehicles.setOut(plate)
    MySQL.update.await('UPDATE player_vehicles SET state = 0 WHERE plate = ?', { plate })
end

---@param owned OwnedVehicle
---@param garage string
---@param engineHealth? number from 0 to 1, nil if the server doesn't know it
function Vehicles.setStored(owned, garage, engineHealth)
    MySQL.update.await('UPDATE player_vehicles SET state = 1, garage = ?, engine = ? WHERE plate = ?', {
        garage,
        engineHealth and engineHealth * 1000 or owned.engine or 1000,
        owned.plate,
    })
end

-- Held by the police ---------------------------------------------------------------------------------

---@param owned OwnedVehicle
---@return boolean
function Vehicles.isHeld(owned)
    return owned.state == HELD
end

---@return OwnedVehicle[]
function Vehicles.getHeld()
    return MySQL.query.await('SELECT plate, vehicle, depotprice FROM player_vehicles WHERE state = ? ORDER BY plate', { HELD })
end

---@param plate string
---@param price number
---@param engineHealth? number from 0 to 1, nil if the server doesn't know it
function Vehicles.setHeld(plate, price, engineHealth)
    MySQL.update.await('UPDATE player_vehicles SET state = ?, depotprice = ? WHERE plate = ?', { HELD, price, plate })
    if not engineHealth then return end

    MySQL.update.await('UPDATE player_vehicles SET engine = ? WHERE plate = ?', { engineHealth * 1000, plate })
end

---Back in the garage of its owner.
---@param plate string
---@return boolean isDone false if the police doesn't hold it
function Vehicles.release(plate)
    return MySQL.update.await('UPDATE player_vehicles SET state = 1, depotprice = 0 WHERE plate = ? AND state = ?', { plate, HELD }) > 0
end

---@param plate string
---@return { citizenid: string, vehicle: string }?
function Vehicles.getOwner(plate)
    return MySQL.single.await('SELECT citizenid, vehicle FROM player_vehicles WHERE plate = ?', { plate })
end

---@param plate string
---@return table? vehicle what the server knows about it, nil if it is not out
function Vehicles.findOut(plate)
    return ZexM.GetNetworkVehicle(ZexM.GetVehicleFromKey(plate))
end

---With several players, ZexM has already brought a removed vehicle back once.
---@param plate string
---@return boolean isGone
function Vehicles.remove(plate)
    for _ = 1, 3 do
        local vehicle = Vehicles.findOut(plate)
        if not vehicle then return true end

        ZexM.DeleteNetworkEntity(vehicle.id)
        Wait(500)
    end

    return Vehicles.findOut(plate) == nil
end

---The vehicles that were out when the server stopped are gone.
function Vehicles.storeMissing()
    for _, owned in ipairs(MySQL.query.await('SELECT plate FROM player_vehicles WHERE state = 0')) do
        if not Vehicles.findOut(owned.plate) then
            MySQL.update.await('UPDATE player_vehicles SET state = 1 WHERE plate = ?', { owned.plate })
        end
    end
end

return Vehicles
