return {
    -- A vehicle can go into the garage this close to one of its spots, in metres.
    storeDistance = 10.0,

    -- What it costs to bring back a vehicle that was left somewhere, taken from the bank. 0: free.
    towPrice = 250,

    -- A damaged engine comes out as it went in, but never under this value (1000: new). Nothing repairs vehicles on the
    -- server yet: at 0, a broken one would never start again.
    minEngineHealth = 300,

    -- What a garage takes: the types in shared/vehicles.lua of ascend-base.
    types = {
        automobile = true,
        bike = true,
    },
}
