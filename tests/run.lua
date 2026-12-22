-- Lua 5.4 harness. No FiveM runtime, live database or public events needed.
local checks, now = 0, 0
local function check(ok, label)
    assert(ok, label)
    checks = checks + 1
end
function vector3(x, y, z) return { x = x, y = y, z = z } end
function GetGameTimer() return now end
local expire
function SetTimeout(delay, callback)
    assert(delay == 120000)
    expire = callback
end

dofile('config.lua')
dofile('lockers.lua')
local zones, away = Config.Storages, vector3(0, 0, 0)
check(#zones == 3 and #Lockers.groups.PTSD.coords == 3, 'three linked sites')
check(zones[1].purchaseCost == 5000 and zones[2].purchaseCost == 5000
    and zones[3].purchaseCost == 3000, 'original prices')
check(Lockers.near(zones[1].coords, zones[1]) and not Lockers.near(away, zones[1]), 'radius')
check(not Lockers.positive(0) and not Lockers.positive(1.5) and not Lockers.positive('1'), 'integer inputs')
zones[2].slot = 4
check(not pcall(dofile, 'lockers.lua'), 'reject mismatched dimensions')
zones[2].slot = 5
dofile('lockers.lua')

local db, legacy, lookups, beforeRead, beforeWrite = {}, {}, 0
MySQL = {
    ready = function(cb) cb() end,
    query = { await = function(sql) assert(sql:match('CREATE TABLE IF NOT EXISTS')) end },
    scalar = { await = function(sql, args)
        lookups = lookups + 1
        if beforeRead then beforeRead() end
        if sql:match('FROM ox_inventory') then return legacy[args[1]] end
        assert(sql:match('FROM jonathan_storage_ownership'))
        return db[args[1]]
    end },
    update = { await = function(sql, args)
        if beforeWrite then beforeWrite() end
        assert(sql:match('INSERT INTO jonathan_storage_ownership'))
        assert(not db[args[1]], 'duplicate ownership')
        db[args[1]] = args[2]
        return 1
    end },
}

local players, bags, stashes, hooks, events = {}, {}, {}, {}, {}
local function create(src, ident, balance, zone)
    local p = { identifier = ident, cash = balance, health = 200, coords = zones[zone].coords }
    function p.getMoney() return p.cash end
    function p.addMoney(amount) p.cash = p.cash + amount end
    function p.removeMoney(amount) p.cash = p.cash - amount end
    players[src] = p
    bags[src] = { id = src, weight = 0, items = {} }
    return p
end
ESX = { GetPlayerFromId = function(src) return players[src] end }
function GetPlayerPed(src) return players[src] and src or 0 end
function DoesEntityExist(id) return players[id] ~= nil end
function GetEntityCoords(id) return players[id].coords end
function GetEntityHealth(id) return players[id].health end
function AddEventHandler(name, fn) events[name] = fn end
RegisterNetEvent = AddEventHandler
local reply
function TriggerClientEvent(name, src, request, state, message, data, ticket)
    assert(name == 'jonathan_storage:response')
    reply = { src = src, id = request, state = state, message = message, data = data, ticket = ticket }
end

local ox = {}
local onStashRead, onCapacityCheck
exports = { ox_inventory = ox }
function ox:registerHook(name, fn) hooks[name] = fn end
function ox:RegisterStash(id, label, slots, capacity, owner, groups, coords)
    assert(label ~= '' and slots == 5 and capacity == 10000 and not groups and #coords == 3)
    local key = id .. ':' .. owner
    bags[key] = bags[key] or { id = key, owner = owner, weight = 0, items = {} }
    stashes[id] = key
end
function ox:GetInventory(id, owner)
    if owner then assert(stashes[id] == id .. ':' .. owner) end
    if owner and onStashRead then onStashRead() end
    return bags[stashes[id] or id]
end
function ox:CanCarryItem(id)
    if onCapacityCheck then onCapacityCheck() end
    return not bags[id].full
end
function ox:RemoveItem(id, name, count, metadata, slot, ignoreTotal, strict)
    assert(not ignoreTotal and strict)
    local bag = bags[id]
    if not slot then
        if name ~= 'voucher' or (bag.vouchers or 0) < count then return false end
        bag.vouchers = bag.vouchers - count
        return true
    end
    if bag.deny then return false end
    local row = bag.items[slot]
    assert(row.name == name and row.count >= count and row.metadata == metadata)
    row.count, bag.weight = row.count - count, bag.weight - 100 * count
    if row.count == 0 then bag.items[slot] = nil end
    return true
end
function ox:AddItem(id, name, count, metadata, slot)
    local bag = bags[id]
    if bag.deny then return false end
    if name == 'voucher' then bag.vouchers = bag.vouchers + count return true end
    slot = slot or 1
    local row = bag.items[slot] or { name = name, slot = slot, count = 0, metadata = metadata }
    row.count, bag.weight = row.count + count, bag.weight + 100 * count
    bag.items[slot] = row
    return true
end

dofile('ownership.lua')
dofile('inventory.lua')
dofile('server.lua')
local serial = 0
local function request(src, site, action, ...)
    source, reply = src, nil
    serial, now = serial + 1, now + 310
    events['jonathan_storage:request'](serial, site, action, ...)
    return reply
end
local function allowed(src, key)
    return hooks.openInventory({ source = src, inventoryId = key }) ~= false
end
local me = create(1, 'char1:test', 2999, 3)
local second = create(2, 'char2:test', 8000, 3)
local key = 'PTSD_' .. me.identifier
check(not allowed(1, key) and allowed(1, 'other'), 'protect only configured lockers')
check(not request(1, 0, 'open') and not request(1, {}, 'open') and not request(1, 2, 'open')
    and not request(1, 3, 'unknown') and lookups == 0, 'invalid requests never query storage')
me.health = 0
check(not request(1, 3, 'open'), 'dead player')
me.health = 200
check(not request(1, 3, 'purchase', 1), 'must have current offer')
check(request(1, 3, 'inspect').state == 'available', 'prompt before purchase')
local offer = request(1, 3, 'open')
check(offer.state == 'buy' and not db[key] and me.cash == 2999, 'opening costs nothing')
local refused = request(1, 3, 'purchase', offer.ticket)
check(refused.message and refused.ticket ~= offer.ticket and me.cash == 2999, 'insufficient funds refreshes offer')
me.cash = 6000
check(not request(1, 3, 'purchase', offer.ticket) and me.cash == 6000, 'stale token denied')
source = 1
events['jonathan_storage:cancel'](refused.ticket)
check(not request(1, 3, 'purchase', refused.ticket), 'cancel invalidates ticket')
offer = request(1, 3, 'open')
now = now + 120000
check(request(1, 3, 'purchase', offer.ticket).state == 'error' and me.cash == 6000, 'offer expiration')
offer = request(1, 3, 'open')
me.coords = zones[1].coords
check(not request(1, 1, 'purchase', offer.ticket) and me.cash == 6000, 'cannot switch sites')
me.coords = zones[3].coords
beforeRead = function() me.coords = away end
request(1, 3, 'purchase', offer.ticket)
check(me.cash == 6000 and not db[key], 'recheck after asynchronous query')
beforeRead = nil
me.coords = zones[3].coords
offer = request(1, 3, 'open')
local write = coroutine.create(function() request(1, 3, 'purchase', offer.ticket) end)
beforeWrite = function() coroutine.yield() end
check(coroutine.resume(write) and me.cash == 3000, 'single debit before delayed write')
check(not request(1, 3, 'purchase', offer.ticket) and me.cash == 3000, 'overlapping requests')
beforeWrite = nil
local resumed, err = coroutine.resume(write)
assert(resumed, err)
check(reply.state == 'native' and db[key] == me.identifier and reply.data.id == key, 'native stash unlocked')
check(not request(1, 3, 'purchase', offer.ticket) and me.cash == 3000, 'spent token rejected')
local queries = lookups
me.coords = zones[1].coords
check(request(1, 1, 'open').data.id == key and me.cash == 3000 and queries == lookups, 'linked stash and ownership cache')
local fullKey = stashes[key]
check(allowed(1, key) and allowed(1, fullKey) and not allowed(2, fullKey)
    and not allowed(2, { id = key }), 'enforce native stash ownership')
check(hooks.swapItems({source = 2, fromInventory = 2, toInventory = fullKey}) == false, 'denied foreign transfer')
me.coords = away
check(not allowed(1, fullKey) and hooks.swapItems({source = 1, fromInventory = key, toInventory = 1}) == false,
    'native proximity enforced on open and transfer')
me.coords = zones[2].coords
events.onServerResourceStart('ox_inventory')
check(not allowed(1, key) and request(1, 2, 'open').data.id == key and allowed(1, key), 're-register after restart')

local oldKey = 'PTSD_' .. second.identifier
legacy[oldKey] = second.identifier
check(request(2, 3, 'open').data.id == oldKey and db[oldKey] == second.identifier and second.cash == 8000,
    'adopt legacy owner without a second charge')

local voucher = create(3, 'char:3', 0, 3)
zones[3].purchaseByMoney, zones[3].purchaseItemName, zones[3].purchaseItemCount = false, 'voucher', 2
offer = request(3, 3, 'open')
offer = request(3, 3, 'purchase', offer.ticket)
check(offer.state == 'buy' and offer.message, 'voucher required')
bags[3].vouchers = 2
local log, original = '', print
print = function(line) log = line end
beforeWrite = function() error('offline') end
offer = request(3, 3, 'purchase', offer.ticket)
check(offer.message and bags[3].vouchers == 2 and log:find('offline'), 'voucher refund after SQL error')
beforeWrite = nil
check(request(3, 3, 'purchase', offer.ticket).state == 'native' and bags[3].vouchers == 0,
    'voucher payment')
zones[3].purchaseByMoney = true
local fourth = create(4, 'char:4', 7000, 3)
offer = request(4, 3, 'open')
beforeWrite = function() error('offline') end
check(request(4, 3, 'purchase', offer.ticket).state == 'buy' and fourth.cash == 7000, 'cash refund')
beforeWrite = nil
print = original
offer = request(4, 3, 'open')
source = 4
events.playerDropped()
check(not request(4, 3, 'purchase', offer.ticket), 'disconnect invalidates offer')
offer = request(4, 3, 'open')
fourth.identifier = 'char:5'
check(not request(4, 3, 'purchase', offer.ticket), 'cannot transfer offer between characters')

Config.useCustomInventoryUI = true
local bag, safe = bags[1], bags[fullKey]
local meta = { serial = 'sample', batch = { flags = { false, true } } }
bag.items[8] = { name = 'water', count = 3, slot = 8, metadata = meta }
bag.weight = 300
local snapshot = request(1, 2, 'open')
check(snapshot.state == 'custom' and snapshot.data.inventory[1].slot == 8 and not allowed(1, key),
    'custom UI uses slot numbers and disallows concurrent native access')
check(snapshot.data.inventory[1].metadata == nil, 'keep private slot metadata off the wire')
local function transfer(side, slot, count)
    snapshot = request(1, 2, 'transfer', snapshot.ticket, side, slot, count)
    return snapshot
end
local expireOld = expire
snapshot = request(1, 2, 'open')
expireOld()
check(transfer('inventory', 8, 0).state == 'custom', 'old timeout leaves new snapshot intact')
expire()
check(transfer('inventory', 8, 1).state == 'error' and bag.items[8].count == 3,
    'release abandoned snapshot and reject its expired ticket')
snapshot = request(1, 2, 'open')
check(transfer('invalid', 8, 1).message and transfer('inventory', 8, 0.5).message
    and transfer('inventory', 8, 4).message and bag.items[8].count == 3, 'reject invalid transfer')
bag.items[8].name = 'replacement'
check(transfer('inventory', 8, 1).message and bag.items[8].count == 3, 'reject replaced slot')
bag.items[8].name = 'water'
check(transfer('inventory', 8, 1).message and snapshot.data.inventory[1].name == 'water',
    'refresh after changed slot')
local old = snapshot.ticket
meta.serial = 'replacement'
check(transfer('inventory', 8, 1).message and bag.items[8].count == 3 and not safe.items[1]
    and snapshot.ticket ~= old, 'reject same-name, same-count slot after in-place metadata change')
check(not request(1, 2, 'transfer', old, 'inventory', 8, 1), 'retire stale selection')
meta.batch.flags[2] = false
check(transfer('inventory', 8, 1).message and bag.items[8].count == 3, 'nested metadata edit')
meta.batch.extra = 42
check(transfer('inventory', 8, 1).message and bag.items[8].count == 3, 'added metadata')
meta.batch.extra = nil
check(transfer('inventory', 8, 1).message and bag.items[8].count == 3, 'removed metadata')
bag.items[8].label = 'Other label'
check(transfer('inventory', 8, 1).message and bag.items[8].count == 3, 'visible label change')
onStashRead = function() me.coords = away end
check(transfer('inventory', 8, 1).state == 'error' and bag.items[8].count == 3 and not safe.items[1],
    'moving out of range during stash load stops the transfer')
me.coords = zones[2].coords
check(request(1, 2, 'open').state == 'error', 'no fresh panel if position changed while loading')
onStashRead, me.coords = nil, zones[2].coords
snapshot = request(1, 2, 'open')
local originalId = me.identifier
onCapacityCheck = function() me.identifier = 'other character' end
check(not transfer('inventory', 8, 1) and bag.items[8].count == 3 and not safe.items[1],
    'switching character before debit stops the transfer and suppresses the reply')
onCapacityCheck, me.identifier = nil, originalId
snapshot = request(1, 2, 'open')
safe.full = true
check(transfer('inventory', 8, 1).message and bag.items[8].count == 3, 'check capacity')
safe.full, safe.deny = false, true
check(transfer('inventory', 8, 1).message and bag.items[8].count == 3, 'restore failed transfer')
safe.deny = false
local stale = snapshot.ticket
-- Separate export calls can return structurally equal values in fresh tables.
meta = { batch = { flags = { false, false } }, serial = 'replacement' }
bag.items[8].metadata = meta
check(transfer('inventory', 8, 2).data.weight == 200 and safe.items[1].metadata == meta
    and bag.items[8].count == 1, 'deposit preserves metadata')
check(not request(1, 2, 'transfer', stale, 'inventory', 8, 1), 'repeated transfer ignored')
check(snapshot.data.stash[1].metadata == nil, 'stash metadata stays on server')
meta.serial = 'new lot'
check(transfer('stash', 1, 2).message and safe.items[1].count == 2 and not bag.items[1],
    'refresh a changed withdrawal without moving anything')
check(transfer('stash', 1, 2).data.weight == 0 and bag.items[1].metadata == meta, 'withdraw')
meta.container = 'bag'
check(transfer('inventory', 8, 1).message and bag.items[8].count == 1, 'nested container rejected')

Config.useCustomInventoryUI = false
for _, locker in ipairs(zones) do locker.shared = true end
check(request(1, 2, 'open').state == 'buy', 'shared locker requires one purchase')
check(request(1, 2, 'purchase', reply.ticket).state == 'buy', 'shared insufficient funds')
me.cash = 5000
local common = request(1, 2, 'purchase', reply.ticket)
check(common.data.id == 'PTSD' and request(2, 3, 'open').data.owner == me.identifier
    and second.cash == 8000, 'shared purchase uses one persistent owner')
for _, locker in ipairs(zones) do locker.shared = false end

assert(loadfile('tests/client.lua'))(check, function(ms) now = now + ms end, events, away)
print(('%d storage checks passed'):format(checks))
