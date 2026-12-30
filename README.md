# ascend-garage

Garages for ascend-base on ZexM. A player takes out the cars and bikes they own and puts them back. What is in the trunk and
the glovebox stays with the vehicle, also after a restart of the server.

## In game

| Who | What |
| --- | --- |
| Admin | `/addgarage <name>`: a garage where you are parked, turned as you are. The same name again adds one more spot to it. |
| Admin | `/delgarage`: removes the spot where you are. |
| Admin | `/givecar <player id> <model>`: a new vehicle in the garage of this player. |
| Player | On foot, hold Alt and aim at the blue circle: **Open the garage**. |
| Player | At the wheel or next to the vehicle, hold Alt: **Put in the garage**. |

- Every garage gives every vehicle of the player.
- A vehicle that is out can be brought back from the list, for a price (`config.lua`).
- A vehicle that was destroyed or removed is back in the garage at once.
- Its look is kept. A damaged engine stays damaged.

The garages are written in `data/garages.json`: keep this file when you replace the resource.

## For other scripts

```lua
-- Server. A car dealer, for example, once the player has paid. A nil plate comes with the reason, as a text.
local plate, problem = exports['ascend-garage']:GiveVehicle(source, 'futo')

-- Server. A vehicle that is already out becomes theirs: its network number and its model.
local plate, problem = exports['ascend-garage']:ClaimVehicle(source, netId, 'futo')
```

The police (ascend-policejob) uses these. A vehicle that is held stays in the list of its owner, who pays or waits.

```lua
exports['ascend-garage']:Impound(plate, 500)   -- the owner pays $500 in a garage. Without a price: only the police gives it back
exports['ascend-garage']:Release(plate)        -- back in the garage
exports['ascend-garage']:GetImpounded()        -- a list of { plate, name, price }
exports['ascend-garage']:GetOwner(plate)       -- { citizenid, name }, or nil
```

The vehicles are in the table `player_vehicles`. Their plate is also their key on ZexM: `ZexM.GetVehicleFromKey(plate)` gives
the vehicle, 0 if it is not out.
