-- dps_lootpeds, on a player's game: the Rob option, and what the ped and the player do.
--
-- Nothing here decides a payout. This side asks the server to start, plays out the reaction the
-- server rolled, and says when the bar is done.

local OPTION <const> = 'dps_lootpeds_rob'
local UNARMED <const> = `WEAPON_UNARMED`
local ANIMAL <const> = 28
local HANDS_UP <const> = { dict = 'missminuteman_1ig_2', clip = 'handsup_base', flag = 49 }
---The state value the server puts on a robbed ped.
local STATE <const> = 'dps_robbed'
---How long to wait for control of a ped, and for it to turn, in milliseconds.
local CONTROL_TIMEOUT <const>, TURN_TIME <const> = 1000, 800
---How far past Config.Distance the player may drift before the robbery is called off, in metres.
local WATCH_SLACK <const> = 3.0

---@type integer? the ped this player is dealing with, from the click until it is over
local active
---@type integer? the ped held with its hands up, until it is let go
local held
---@type integer? the ped being watched while the bar runs
local watching

---@param text string
---@param kind 'inform' | 'success' | 'error' | nil
local function notify(text, kind)
    lib.notify({ description = text, type = kind or 'inform' })
end

---@return boolean
local function isPolice()
    local job = QBX.PlayerData and QBX.PlayerData.job
    return job ~= nil and job.type == 'leo'
end

---Whether the Rob option shows on a ped. The player's own state is asked first: unarmed, it ends there.
---@param entity integer
---@return boolean
local function canRob(entity)
    if active then return false end

    local me = cache.ped
    if GetSelectedPedWeapon(me) == UNARMED or IsPedInAnyVehicle(me, true) then return false end
    if not Config.PoliceCanRob and isPolice() then return false end

    if IsPedAPlayer(entity) or not IsPedHuman(entity) or GetPedType(entity) == ANIMAL then return false end
    if IsEntityDead(entity) or IsPedInAnyVehicle(entity, true) or IsEntityAMissionEntity(entity) then return false end
    if Entity(entity).state[STATE] then return false end

    return not exports.dps_npc:IsManaged(entity)
end

---The network id of a street ped. A ped that is not networked yet is made so.
---@param ped integer
---@return integer? netId nil when the ped could not be networked
local function networkIdOf(ped)
    if not NetworkGetEntityIsNetworked(ped) then NetworkRegisterEntityAsNetworked(ped) end
    if not DoesEntityExist(ped) or not NetworkGetEntityIsNetworked(ped) then return nil end

    local netId = NetworkGetNetworkIdFromEntity(ped)
    return netId ~= 0 and netId or nil
end

---Takes network control of the ped, once the server has agreed to the robbery.
---@param ped integer
---@return boolean controlled
local function takeControl(ped)
    local deadline = GetGameTimer() + CONTROL_TIMEOUT
    while DoesEntityExist(ped) and not NetworkHasControlOfEntity(ped) and GetGameTimer() < deadline do
        NetworkRequestControlOfEntity(ped)
        Wait(50)
    end

    return DoesEntityExist(ped) and NetworkHasControlOfEntity(ped)
end

---Street, cross street and zone, as text for the dispatch board.
---@param coords vector3
---@return string
local function locationOf(coords)
    local streetHash, crossHash = GetStreetNameAtCoord(coords.x, coords.y, coords.z)
    local text = GetStreetNameFromHashKey(streetHash)

    if crossHash ~= 0 then
        text = ('%s / %s'):format(text, GetStreetNameFromHashKey(crossHash))
    end

    local zone = GetLabelText(GetNameOfZone(coords.x, coords.y, coords.z))
    if zone ~= '' and zone ~= 'NULL' then
        text = ('%s, %s'):format(text, zone)
    end

    return text
end

---@param ped integer
local function raiseHands(ped)
    TaskPlayAnim(ped, HANDS_UP.dict, HANDS_UP.clip, 8.0, -8.0, -1, HANDS_UP.flag, 0.0, false, false, false)
end

---The ped turns to the player with its hands up, and is frozen once it has turned.
---@param ped integer
local function surrender(ped)
    lib.requestAnimDict(HANDS_UP.dict)

    ClearPedTasks(ped)
    SetBlockingOfNonTemporaryEvents(ped, true)
    TaskTurnPedToFaceEntity(ped, cache.ped, TURN_TIME)
    raiseHands(ped)

    SetTimeout(TURN_TIME, function()
        if held == ped and DoesEntityExist(ped) then FreezeEntityPosition(ped, true) end
    end)
end

---The player points a firearm at the ped, or faces it with anything else.
---@param ped integer
local function aimAt(ped)
    local me = cache.ped

    if IsPedArmed(me, 4) then
        TaskAimGunAtEntity(me, ped, -1, false)
    else
        TaskTurnPedToFaceEntity(me, ped, TURN_TIME)
    end
end

---@param ped integer
local function runAway(ped)
    if not DoesEntityExist(ped) or IsEntityDead(ped) then return end

    TaskSmartFleePed(ped, cache.ped, 150.0, -1, false, false)
    SetPedKeepTask(ped, true)
end

---@param ped integer
local function attack(ped)
    if not DoesEntityExist(ped) or IsEntityDead(ped) then return end

    local weapons = Config.FightWeapons
    if #weapons > 0 then
        GiveWeaponToPed(ped, joaat(weapons[math.random(#weapons)]), 1, false, true)
    end

    SetPedFleeAttributes(ped, 0, false)
    SetPedCombatAttributes(ped, 46, true)
    TaskCombatPed(ped, cache.ped, 0, 16)
    SetPedKeepTask(ped, true)
end

---Lets the ped and the player go. Runs on every way out of a hold-up.
---@param ped integer
---@param flee boolean true to send the ped running
local function release(ped, flee)
    held = nil
    watching = nil

    ClearPedTasks(cache.ped)
    RemoveAnimDict(HANDS_UP.dict)

    if not DoesEntityExist(ped) then return end

    FreezeEntityPosition(ped, false)
    SetBlockingOfNonTemporaryEvents(ped, false)

    if IsEntityDead(ped) then return end

    ClearPedTasks(ped)
    if flee then runAway(ped) end
end

---@param ped integer
---@return boolean lost true when the hold-up cannot go on
local function lost(ped)
    if not DoesEntityExist(ped) or IsEntityDead(ped) then return true end

    local me = cache.ped
    if GetSelectedPedWeapon(me) == UNARMED then return true end

    return #(GetEntityCoords(me) - GetEntityCoords(ped)) > Config.Distance + WATCH_SLACK
end

---Calls the bar off when the hold-up is lost, and keeps the ped's hands up. Runs only while the bar does.
---@param ped integer
local function watch(ped)
    CreateThread(function()
        while watching == ped do
            if lost(ped) then
                if lib.progressActive() then lib.cancelProgress() end
            elseif not NetworkHasControlOfEntity(ped) then
                NetworkRequestControlOfEntity(ped)
            elseif not IsEntityPlayingAnim(ped, HANDS_UP.dict, HANDS_UP.clip, 3) then
                raiseHands(ped)
            end

            Wait(250)
        end
    end)
end

---@param ped integer
---@param netId integer
local function holdUp(ped, netId)
    if not DoesEntityExist(ped) then
        TriggerServerEvent('dps_lootpeds:cancel')
        return
    end

    held = ped
    watching = ped
    surrender(ped)
    aimAt(ped)
    watch(ped)

    local done = lib.progressBar({
        duration = Config.Duration * 1000,
        label = 'Robbing',
        useWhileDead = false,
        canCancel = true,
        disable = { move = true, combat = true, car = true },
    })

    watching = nil

    if not done then
        TriggerServerEvent('dps_lootpeds:cancel')
        release(ped, false)
        return
    end

    -- An answer that never comes must not leave the ped frozen.
    local ok, amount, reason = pcall(lib.callback.await, 'dps_lootpeds:finish', false, netId)
    release(ped, true)

    if ok and amount then
        notify(('You took $%d'):format(amount), 'success')
    else
        notify(ok and reason or 'They got away', 'error')
    end
end

---@param ped integer
local function rob(ped)
    local netId = networkIdOf(ped)
    if not netId then return notify('They got away', 'error') end

    local reaction, reason = lib.callback.await('dps_lootpeds:start', false, netId, locationOf(GetEntityCoords(ped)))

    if reaction and not takeControl(ped) then
        TriggerServerEvent('dps_lootpeds:cancel')
        return notify('They got away', 'error')
    end

    if reaction == 'surrender' then
        holdUp(ped, netId)
    elseif reaction == 'flee' then
        runAway(ped)
        notify('They ran')
    elseif reaction == 'fight' then
        attack(ped)
        notify('They are fighting back', 'error')
    elseif reason then
        notify(reason, 'error')
    end
end

---One robbery at a time, and whatever goes wrong the ped is let go and the option comes back.
---@param ped integer
local function choose(ped)
    if active or not canRob(ped) then return end
    active = ped

    local ok, err = pcall(rob, ped)
    active = nil
    if ok then return end

    TriggerServerEvent('dps_lootpeds:cancel')
    if held then release(held, false) end
    lib.print.error(err)
end

exports.ox_target:addGlobalPed({
    {
        name = OPTION,
        label = 'Rob',
        icon = 'fa-solid fa-sack-dollar',
        distance = Config.Distance,
        canInteract = function(entity)
            return canRob(entity)
        end,
        onSelect = function(data)
            choose(data.entity)
        end,
    },
})

AddEventHandler('onResourceStop', function(resource)
    if resource ~= GetCurrentResourceName() then return end

    exports.ox_target:removeGlobalPed(OPTION)

    local ped = held
    if not ped then return end

    if lib.progressActive() then lib.cancelProgress() end
    release(ped, false)
end)
