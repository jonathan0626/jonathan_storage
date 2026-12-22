-- ox_inventory can expose the registered ID or the resolved ID with
-- ":owner" appended. Require the same identity and distance for either.
StorageInventory = {}
local ox = exports.ox_inventory
local registered = {}

local function allowed(src, ref)
    local key = type(ref) == 'table' and ref.id or ref
    if type(key) ~= 'string' then return true end
    local entry = registered[key]
    if not entry then
        -- Fail closed for unrecognized IDs in the managed namespace.
        for id in pairs(Lockers.groups) do
            local prefix = key:sub(1, #id + 1)
            if key == id or prefix == id .. '_' or prefix == id .. ':' then return false end
        end
        return true
    end
    if Config.useCustomInventoryUI then return false end
    local player, ped = ESX.GetPlayerFromId(src), GetPlayerPed(src)
    if not player or (not entry.group.locker.shared and entry.owner ~= player.identifier)
        or ped == 0 or not DoesEntityExist(ped) or GetEntityHealth(ped) <= 0 then return false end
    local coords = GetEntityCoords(ped)
    for _, point in ipairs(entry.group.coords) do
        if Lockers.near(coords, { coords = point }) then return true end
    end
    return false
end

local function installHooks()
    registered = {}
    ox:registerHook('openInventory', function(data)
        if not allowed(data.source, data.inventoryId) then return false end
    end)
    ox:registerHook('swapItems', function(data)
        if not allowed(data.source, data.fromInventory)
            or not allowed(data.source, data.toInventory) then return false end
    end)
end

installHooks()
AddEventHandler('onServerResourceStart', function(resource)
    if resource == 'ox_inventory' then installHooks() end
end)

function StorageInventory.register(session, owner)
    local key = session.key
    if registered[key] then return end
    local locker = session.locker
    local group = Lockers.groups[locker.stashId]
    ox:RegisterStash(key, locker.label, locker.slot, locker.capacity, owner, nil, group.coords)
    local entry = { owner = owner, group = group }
    registered[key] = entry
    registered[key .. ':' .. owner] = entry
end

local function inventories(session, owner)
    -- Resolving a cold stash can wait on SQL. Read the player bag afterwards.
    local stash = assert(ox:GetInventory(session.key, owner), 'Stash unavailable')
    local player = assert(ox:GetInventory(session.src), 'Player inventory unavailable')
    assert(stash.owner == owner and stash.id ~= player.id, 'Unexpected stash owner')
    return player, stash
end

-- ox_inventory metadata may include nested tables. Freeze the original values
-- even if another operation later edits the same object in place.
local function copy(value)
    if type(value) ~= 'table' then return value end
    local result = {}
    for key, child in pairs(value) do result[key] = copy(child) end
    return result
end

local function same(a, b)
    if a == b then return true end
    if type(a) ~= 'table' or type(b) ~= 'table' then return false end
    for key, child in pairs(a) do
        if not same(child, b[key]) then return false end
    end
    for key in pairs(b) do
        if a[key] == nil then return false end
    end
    return true
end

local function list(inv)
    local items, slots = {}, {}
    for _, row in pairs(inv.items) do
        local label = row.label or row.name
        items[#items + 1] = { slot = row.slot, name = row.name, label = label, count = row.count }
        slots[row.slot] = { name = row.name, label = label, count = row.count, metadata = copy(row.metadata) }
    end
    table.sort(items, function(a, b) return a.slot < b.slot end)
    return items, slots
end

function StorageInventory.snapshot(session, owner)
    local player, stash = inventories(session, owner)
    local bagRows, bagSlots = list(player)
    local stashRows, stashSlots = list(stash)
    -- Send only display rows to the client. Keep metadata in the server ticket.
    return { inventory = bagRows, stash = stashRows, weight = stash.weight },
        { inventory = bagSlots, stash = stashSlots }
end

function StorageInventory.transfer(session, owner, side, slot, count, displayed, canAccess)
    if (side ~= 'inventory' and side ~= 'stash') or not Lockers.positive(slot)
        or not Lockers.positive(count) then return '數量或欄位不正確。' end
    local from, to = inventories(session, owner)
    if side == 'stash' then from, to = to, from end

    local row, selected = from.items[slot], displayed[side][slot]
    if not row or not selected or row.slot ~= slot or row.name ~= selected.name
        or row.count ~= selected.count or row.count < count or (row.label or row.name) ~= selected.label
        or not same(row.metadata, selected.metadata) then
        return '物品已變更，請重新選擇。'
    end
    if row.metadata and row.metadata.container then return '巢狀容器不支援轉存。' end
    local name, metadata = row.name, row.metadata or {}
    if not ox:CanCarryItem(to.id, name, count, metadata) then return '重量或格數不足。' end
    -- Revalidate after the exports, before the first irreversible operation.
    if not canAccess(session) then return end
    if not ox:RemoveItem(from.id, name, count, metadata, slot, false, true) then
        return '無法移動該物品。'
    end
    local ok, added = pcall(function() return ox:AddItem(to.id, name, count, metadata) end)
    if ok and added then return end
    local restored, success = pcall(function() return ox:AddItem(from.id, name, count, metadata, slot) end)
    if not restored or not success then
        print(('[jonathan_storage] Restore failed for %s, slot %d, %d x %s'):format(
            session.key, slot, count, name))
        return '無法復原物品，請聯絡管理員。'
    end
    return '轉移失敗，物品已歸還。'
end
