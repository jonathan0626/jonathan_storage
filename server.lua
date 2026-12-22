local prefix = 'jonathan_storage:'
local actions = { inspect = true, open = true, purchase = true, transfer = true }
local sessions, locks = {}, {}
local serial = 0
local ticketLifetime = 120000

local function nearby(src, locker)
    local ped = GetPlayerPed(src)
    return ped ~= 0 and DoesEntityExist(ped) and GetEntityHealth(ped) > 0
        and Lockers.near(GetEntityCoords(ped), locker)
end

local function current(session)
    local player = ESX.GetPlayerFromId(session.src)
    return sessions[session.src] == session and player and player.identifier == session.identifier
end

local function canAccess(session)
    return current(session) and nearby(session.src, session.locker)
end

-- A lost close event must not retain a private snapshot indefinitely. Capture
-- only the source and ticket so superseded snapshots can be collected at once.
local function expireSnapshot(src, ticket)
    SetTimeout(ticketLifetime, function()
        local active = sessions[src]
        if active and active.ticket == ticket then active.displayed = nil end
    end)
end

local function respond(session, state, message, data)
    if not current(session) then return end
    if state == 'buy' or state == 'custom' then
        serial = (serial % 0x7fffffff) + 1
        session.ticket, session.state, session.created = serial, state, GetGameTimer()
        if state == 'custom' then expireSnapshot(session.src, serial) end
    end
    TriggerClientEvent(prefix .. 'response', session.src, session.request, state, message, data, session.ticket)
end

local function reject(session, message)
    respond(session, 'error', message or '儲物箱暫時無法使用，請稍後再試。')
end

local function handle(session, action, side, slot, count, displayed)
    local locker, key = session.locker, session.key
    if not Ownership.ready then return reject(session) end
    local owner = Ownership.lookup(locker, key, session.identifier)
    -- Ownership lookup can yield. Recheck source, character and original site
    -- after every asynchronous boundary and before touching player balances.
    if not canAccess(session) then return reject(session) end
    if action == 'inspect' then return respond(session, owner and 'owned' or 'available') end
    if not owner then
        if action ~= 'purchase' then return respond(session, 'buy') end
        local paid, message = Ownership.purchase(session)
        if not canAccess(session) then return reject(session) end
        if not paid then return respond(session, 'buy', message) end
        owner = session.identifier
    end

    StorageInventory.register(session, owner)
    if not Config.useCustomInventoryUI then
        return respond(session, 'native', nil, { id = key, owner = owner })
    end
    local message
    if action == 'transfer' then
        message = StorageInventory.transfer(session, owner, side, slot, count, displayed, canAccess)
        if not canAccess(session) then return reject(session) end
    end
    local data, slots = StorageInventory.snapshot(session, owner)
    if not canAccess(session) then return reject(session) end
    session.displayed = slots
    respond(session, 'custom', message, data)
end

RegisterNetEvent(prefix .. 'request', function(request, index, action, ticket, side, slot, count)
    local src = source
    if not Lockers.positive(request) or not Lockers.positive(index) or not actions[action] then return end
    local locker = Config.Storages[index]
    if not locker or not nearby(src, locker) then return end
    local player = ESX.GetPlayerFromId(src)
    if not player or type(player.identifier) ~= 'string' or player.identifier == '' then return end
    local previous = sessions[src]
    if previous and previous.busy then return end
    if action == 'purchase' or action == 'transfer' then
        local expected = action == 'purchase' and 'buy' or 'custom'
        if not previous or previous.index ~= index or previous.state ~= expected
            or previous.ticket ~= ticket or not current(previous) then return end
        if Lockers.elapsed(previous.created) >= ticketLifetime
            or (action == 'transfer' and not previous.displayed) then
            sessions[src] = nil
            return TriggerClientEvent(prefix .. 'response', src, request, 'error', '操作逾時，請重新開啟。')
        end
    elseif previous and Lockers.elapsed(previous.start) < 300
        and not (action == 'open' and previous.action == 'inspect') then
        return TriggerClientEvent(prefix .. 'response', src, request, 'error', '請稍後再試。')
    end

    local key = locker.shared and locker.stashId or (locker.stashId .. '_' .. player.identifier)
    local session = {
        src = src, request = request, index = index, locker = locker, key = key,
        identifier = player.identifier, action = action, start = GetGameTimer(), busy = true,
    }
    sessions[src] = session
    if locks[key] then
        session.busy = false
        return reject(session, '儲物箱使用中，請稍後再試。')
    end

    locks[key] = true
    local ok, err = pcall(handle, session, action, side, slot, count, previous and previous.displayed)
    locks[key] = nil
    session.busy = false
    if not ok then
        print(('[jonathan_storage] Request failed for #%d: %s'):format(src, err))
        reject(session)
    end
end)

RegisterNetEvent(prefix .. 'cancel', function(ticket)
    local session = sessions[source]
    if session and not session.busy and ticket and ticket == session.ticket then
        session.ticket, session.state, session.displayed = nil, nil, nil
    end
end)

local function forget(src)
    sessions[src] = nil
end

AddEventHandler('playerDropped', function() forget(source) end)
AddEventHandler('esx:playerLogout', forget)
