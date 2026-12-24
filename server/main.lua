-- dps_lootpeds, server side: who may rob which ped, and what it pays.
--
-- A player's game asks to start and says when the bar is done. Everything that decides the
-- outcome is read here: the weapon, both positions, the time, the ped. The cash amount is rolled
-- here at the start and never comes from a player's game.

---A robbery cancelled sooner than this, in milliseconds, leaves the ped robbable.
local GRACE <const> = 3000
---Slack on Config.Distance, in metres, at the start and at the finish.
local START_SLACK <const>, FINISH_SLACK <const> = 2.0, 4.0
---A ped at or under this health counts as dead.
local DEAD_HEALTH <const> = 101
---How long a robbery nobody finished or cancelled stays open, in seconds past Config.Duration.
local STALE_AFTER <const> = 30
---The state value every player's game reads to hide the option.
local STATE <const> = 'dps_robbed'
local REACTIONS <const> = { 'surrender', 'flee', 'fight' }

---@type table<integer, { netId: integer, ped: integer, startedAt: integer, amount: integer }> player -> robbery in progress
local pending = {}
---@type table<integer, boolean> player -> a start request is being checked
local starting = {}
---@type table<integer, integer> player -> game timer at which they may rob again
local cooldownUntil = {}
---@type table<integer, { entity: integer, robbed: boolean, alerted: boolean, heldBy: integer? }> network id -> what happened to that ped
local marks = {}
---@type table<integer, integer> entity -> network id
local netIdOf = {}

---@param src integer
---@return boolean armed true when the player has an inventory weapon in hand
local function armed(src)
    local ok, weapon = pcall(function() return exports.ox_inventory:GetCurrentWeapon(src) end)
    return ok and type(weapon) == 'table' and type(weapon.name) == 'string'
end

---@param ped integer
---@return boolean
local function onFoot(ped)
    return GetVehiclePedIsIn(ped, false) == 0
end

---@param ped integer
---@return boolean
local function alive(ped)
    return GetEntityHealth(ped) > DEAD_HEALTH
end

---@param src integer
---@param ped integer
---@param slack number
---@return boolean near true when the player stands within reach of the ped, by the server's own positions
local function near(src, ped, slack)
    local me = GetPlayerPed(src)
    if not me or me == 0 then return false end

    return #(GetEntityCoords(me) - GetEntityCoords(ped)) <= Config.Distance + slack
end

---The ped behind a network id, when it is a real ped and not a player.
---@param value any
---@param wait boolean true to give a ped that was networked a moment ago time to arrive
---@return integer? ped
---@return integer? netId
local function pedOf(value, wait)
    local netId = type(value) == 'number' and math.tointeger(value) or nil
    if not netId or netId <= 0 then return nil end

    local ped = NetworkGetEntityFromNetworkId(netId)
    for _ = 1, wait and 10 or 0 do
        if ped and ped ~= 0 and DoesEntityExist(ped) then break end
        Wait(50)
        ped = NetworkGetEntityFromNetworkId(netId)
    end

    if not ped or ped == 0 or not DoesEntityExist(ped) then return nil end
    if GetEntityType(ped) ~= 1 or IsPedAPlayer(ped) then return nil end

    return ped, netId
end

---A ped another script spawned or registered is not a street ped.
---@param ped integer
---@param netId integer
---@return boolean
local function streetPed(ped, netId)
    local population = GetEntityPopulationType(ped)
    if population == 6 or population == 7 then return false end

    local ok, managed = pcall(function() return exports.dps_npc:IsManaged(netId) end)
    return ok and not managed
end

---The mark for a ped, when it was made for that same ped. The game hands a network id out again.
---@param netId integer
---@param ped integer
local function markFor(netId, ped)
    local mark = marks[netId]
    return mark and mark.entity == ped and mark or nil
end

---@param netId integer
---@param ped integer
local function makeMark(netId, ped)
    local mark = markFor(netId, ped)
    if mark then return mark end

    if marks[netId] then netIdOf[marks[netId].entity] = nil end

    mark = { entity = ped, robbed = false, alerted = false }
    marks[netId] = mark
    netIdOf[ped] = netId
    return mark
end

local function setRobbed(mark)
    mark.robbed = true
    mark.heldBy = nil

    if DoesEntityExist(mark.entity) then
        Entity(mark.entity).state:set(STATE, true, true)
    end
end

---Ends a player's robbery with no payout.
---@param src integer
---@param robbed boolean? true to mark the ped robbed whatever the time
local function close(src, robbed)
    local job = pending[src]
    if not job then return end

    pending[src] = nil

    local mark = markFor(job.netId, job.ped)
    if not mark then return end

    mark.heldBy = nil
    if robbed or GetGameTimer() - job.startedAt >= GRACE then setRobbed(mark) end
end

---@param src integer
---@return boolean busy true when the player has a robbery that is still open
local function robbing(src)
    local job = pending[src]
    if not job then return false end

    if GetGameTimer() - job.startedAt > (Config.Duration + STALE_AFTER) * 1000 then
        close(src)
        return false
    end

    return true
end

---@return integer count officers on duty
local function policeOnDuty()
    local ok, count = pcall(function() return exports.qbx_core:GetDutyCountType('leo') end)
    return ok and tonumber(count) or 0
end

---@return string reaction one of REACTIONS, picked by the weights in Config.Reactions
local function rollReaction()
    local total = 0
    for i = 1, #REACTIONS do total += math.max(0, tonumber(Config.Reactions[REACTIONS[i]]) or 0) end
    if total <= 0 then return 'surrender' end

    local roll = math.random() * total
    for i = 1, #REACTIONS do
        roll -= math.max(0, tonumber(Config.Reactions[REACTIONS[i]]) or 0)
        if roll <= 0 then return REACTIONS[i] end
    end

    return 'surrender'
end

---Street and zone as a player's game named them. Display text only.
---@param text any
---@return string?
local function cleanLocation(text)
    if type(text) ~= 'string' then return nil end

    if #text > 60 or text:find("[^%w /,.'%-]") then return nil end
    return text:find('%a') and text or nil
end

---@param ped integer
---@param location any
local function alert(ped, location)
    if not DoesEntityExist(ped) then return end
    if math.random(100) > Config.AlertChance then return end

    pcall(function()
        exports.dps_npc:Alert({
            coords = GetEntityCoords(ped),
            code = '10-31',
            type = 'Armed robbery',
            priority = 2,
            location = cleanLocation(location),
        })
    end)
end

---@param src integer
---@param netId any
---@param location any
---@return string|false reaction false when the robbery may not start
---@return string? reason what to tell the player
local function start(src, netId, location)
    local player = exports.qbx_core:GetPlayer(src)
    if not player then return false end

    if robbing(src) then return false, 'You are already robbing someone' end

    local job = player.PlayerData.job
    if not Config.PoliceCanRob and job and job.type == 'leo' then return false, 'Police cannot rob people' end

    local wait = (cooldownUntil[src] or 0) - GetGameTimer()
    if wait > 0 then return false, ('Wait %d seconds'):format(math.ceil(wait / 1000)) end

    if Config.MinPolice > 0 and policeOnDuty() < Config.MinPolice then return false, 'Not enough police in the city' end

    local me = GetPlayerPed(src)
    if not me or me == 0 or not onFoot(me) then return false end
    if not armed(src) then return false, 'You need a weapon in your hand' end

    local ped, id = pedOf(netId, true)
    if not ped then return false, 'They got away' end
    if not streetPed(ped, id) or not alive(ped) or not onFoot(ped) then return false, 'You cannot rob them' end
    if not near(src, ped, START_SLACK) then return false, 'You are too far away' end

    local mark = markFor(id, ped)
    if mark and mark.robbed then return false, 'They have nothing left' end
    if mark and mark.heldBy and mark.heldBy ~= src and robbing(mark.heldBy) then
        return false, 'Someone else is robbing them'
    end

    -- The checks above can wait for the ped to arrive, so this one is asked again.
    if pending[src] then return false, 'You are already robbing someone' end

    mark = makeMark(id, ped)

    if not mark.alerted then
        mark.alerted = true
        CreateThread(function() alert(ped, location) end)
    end

    local reaction = rollReaction()
    if reaction ~= 'surrender' then
        setRobbed(mark)
        return reaction
    end

    mark.heldBy = src
    pending[src] = {
        netId = id,
        ped = ped,
        startedAt = GetGameTimer(),
        amount = math.random(Config.Cash.min, Config.Cash.max),
    }

    return reaction
end

lib.callback.register('dps_lootpeds:start', function(src, netId, location)
    if starting[src] then return false end
    starting[src] = true

    local ok, reaction, reason = pcall(start, src, netId, location)
    starting[src] = nil

    if not ok then
        lib.print.error(reaction)
        return false
    end
    return reaction, reason
end)

lib.callback.register('dps_lootpeds:finish', function(src, netId)
    local job = pending[src]
    if not job then return false end

    if job.netId ~= netId or GetGameTimer() - job.startedAt < (Config.Duration - 1) * 1000 then
        close(src)
        return false
    end

    local ped = job.ped
    local mark = markFor(job.netId, ped)
    local held = mark ~= nil and mark.heldBy == src and not mark.robbed
        and DoesEntityExist(ped) and NetworkGetEntityFromNetworkId(job.netId) == ped
        and alive(ped) and near(src, ped, FINISH_SLACK) and armed(src)

    close(src, true)
    if not held then return false, 'They got away' end

    cooldownUntil[src] = GetGameTimer() + Config.Cooldown * 1000

    if not exports.ox_inventory:CanCarryItem(src, 'money', job.amount)
        or not exports.ox_inventory:AddItem(src, 'money', job.amount) then
        return false, 'You cannot carry the cash'
    end

    return job.amount
end)

RegisterNetEvent('dps_lootpeds:cancel', function()
    close(source)
end)

AddEventHandler('playerDropped', function()
    local src = source
    local job = pending[src]

    close(src)
    starting[src] = nil
    cooldownUntil[src] = nil

    if job and DoesEntityExist(job.ped) and NetworkGetEntityFromNetworkId(job.netId) == job.ped then
        FreezeEntityPosition(job.ped, false)
        ClearPedTasks(job.ped)
    end
end)

AddEventHandler('entityRemoved', function(entity)
    local netId = netIdOf[entity]
    if not netId then return end

    netIdOf[entity] = nil
    if marks[netId] and marks[netId].entity == entity then marks[netId] = nil end
end)

AddEventHandler('onResourceStop', function(resource)
    if resource ~= GetCurrentResourceName() then return end

    for _, mark in pairs(marks) do
        if mark.robbed and DoesEntityExist(mark.entity) then
            Entity(mark.entity).state:set(STATE, nil, true)
        end
    end
end)
