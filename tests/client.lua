local check, advance, events, away = ...
local worker, props, focused, visible = {}, {}, false, false
local callbacks, posted, calls, frame, frames = {}, nil, 0, nil, 0
local coords, pressed, dead = away, false, false
local opened, notification
LocalPlayer = { state = {} }
function GetCurrentResourceName() return 'jonathan_storage' end
function PlayerPedId() return 1 end
function GetEntityCoords() return coords end
function IsEntityDead() return dead end
function IsPauseMenuActive() return false end
function IsControlJustReleased(_, key) assert(key == 38) return pressed end
function GetHashKey() return 10 end
function IsModelInCdimage() return true end
function IsModelValid() return true end
function HasModelLoaded() return true end
function CreateObject()
    local id = #props + 1
    props[id] = true
    return id
end
function DoesEntityExist(id) return props[id] end
function DeleteObject(id) assert(props[id]) props[id] = nil end
local function noop() end
RequestModel, FreezeEntityPosition, SetModelAsNoLongerNeeded = noop, noop, noop
SetEntityAsMissionEntity, SetEntityHeading, SetEntityInvincible = noop, noop, noop
function CreateThread(callback) worker[#worker + 1] = coroutine.create(callback) end
Wait = coroutine.yield
function TriggerServerEvent(name, id, site, action, ticket, side, slot, count)
    if name == 'jonathan_storage:cancel' then return end
    assert(name == 'jonathan_storage:request')
    posted = { id = id, site = site, action = action, ticket = ticket, side = side, slot = slot, count = count }
    calls = calls + 1
end
function SetNuiFocus(keyboard, mouse)
    assert(keyboard == mouse)
    focused = keyboard
end
function SendNUIMessage(data)
    frame, frames = data, frames + 1
    if data.action == 'closeUI' then visible = false end
    if data.action == 'openPurchaseUI' or data.action == 'openCustomInventory' then visible = true end
end
function RegisterNUICallback(name, fn) callbacks[name] = fn end
function ESX.ShowNotification(message) notification = message end
function exports.ox_inventory:openInventory(kind, data)
    assert(kind == 'stash' and not focused and not visible)
    opened = data.id
    return true
end
local function tick(ms, key)
    advance(ms)
    pressed = key
    local ok, delay = coroutine.resume(worker[1])
    assert(ok, delay)
    return delay
end
local function receive(state, message, data, ticket, req)
    source = 65535
    events['jonathan_storage:response'](req or posted.id, state, message, data, ticket)
end
local function invoke(name, data)
    local reply
    callbacks[name](data, function(result)
        assert(type(result.ok) == 'boolean' and not reply)
        reply = result
    end)
    return reply.ok
end

dofile('client.lua')
check(coroutine.resume(worker[2]) and #props == 3, 'one prop per site')
check(tick(0) == 750 and not posted and not visible, 'idle throttling')
coords = Config.Storages[3].coords
check(tick(0) == 100 and posted.action == 'inspect' and frame.state == 'loading', 'inspect on entry')
tick(500, true)
check(calls == 1, 'one pending ownership query')
receive('available')
check(frame.state == 'buy' and not focused, 'purchase hint')
local before = frames
tick(100)
check(frames == before, 'edge-triggered hint updates')
tick(100, true)
check(posted.action == 'open' and posted.site == 3, 'request current site')
receive('buy', nil, nil, 42, posted.id - 1)
check(not visible, 'stale response ignored')
receive('buy', nil, nil, 42)
check(frame.action == 'openPurchaseUI' and frame.id == 42 and frame.locations == 3
    and frame.cost == 3000 and frame.capacity == 10000 and frame.slot == 5
    and frame.currencyName == '生存點數' and not focused, 'correct offer before focus')
check(not invoke('rendered', { id = 41 }) and not focused, 'ignore stale render')
check(invoke('rendered', { id = 42 }) and focused, 'focus after render')
check(invoke('purchaseConfirm', {id = 42}) and posted.ticket == 42 and posted.action == 'purchase'
    and not invoke('purchaseConfirm', {id = 42}), 'single in-flight charge')
check(invoke('ready', {}) and frame.pending and frame.id == 42, 'reload pending offer')
receive('buy', '不足', nil, 43)
check(frame.message == '不足' and frame.id == 43 and not frame.pending, 'payment error can retry')
invoke('rendered', {id = 43})
invoke('purchaseConfirm', {id = 43})
receive('native', nil, { id = 'original' })
check(opened == 'original' and not visible and not focused, 'hand off focus to native inventory')
tick(0)
check(frame.state == 'open', 'update ownership hint')
tick(0, true)
receive('custom', nil, { inventory = {}, stash = {}, weight = 4800 }, 44)
check(frame.action == 'openCustomInventory' and frame.weight == 4800, 'optional custom panel')
invoke('rendered', {id = 44})
check(not invoke('transfer', {id = 44, from = 'inv', count = 1, slot = 2}), 'invalid transfer refused')
check(invoke('transfer', {id = 44, from = 'inventory', count = 1, slot = 2})
    and posted.ticket == 44 and posted.side == 'inventory' and posted.slot == 2 and posted.count == 1,
    'request does not include a stash name or item ID')
receive('custom', '容量不足', { inventory = {}, stash = {}, weight = 4800 }, 45)
check(frame.message == '容量不足' and not frame.pending and frame.id == 45, 'transfer error refreshes state')
check(invoke('closeUI', {id = 45}) and not focused and not visible, 'cancel releases focus')
tick(500, true)
receive('custom', nil, { inventory = {}, stash = {}, weight = 0 }, 46)
invoke('rendered', {id = 46})
coords = away
tick(100)
check(not focused and not visible, 'walking away closes the panel')
coords = Config.Storages[1].coords
tick(100)
tick(12000)
check(notification and not focused, 'request timeout')
tick(3000)
receive('available')
tick(300, true)
receive('buy', nil, nil, 47)
tick(5000)
check(not focused and not visible, 'failed render never traps input')
tick(3000)
receive('available')
tick(300, true)
receive('buy', nil, nil, 48)
invoke('rendered', {id = 48})
events['esx:onPlayerLogout']()
check(not focused and not visible, 'logout closes a purchase')
events.onResourceStop('other')
check(#props == 3, 'unrelated stop ignored')
events.onResourceStop(GetCurrentResourceName())
events.onClientResourceStop(GetCurrentResourceName())
check(not next(props), 'clean up all local props once')
