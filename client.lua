local prefix = 'jonathan_storage:'
local zone, status, pending, panel, hint, retry
local nextRequest = 0
local props = {}
local running = true

local function showHint(state)
    if hint == state then return end
    hint = state
    SendNUIMessage({
        action = 'hint', state = state or 'hidden',
        label = zone and Config.Storages[zone].label,
    })
end

local function close()
    if panel then
        TriggerServerEvent(prefix .. 'cancel', panel.data.id)
        if panel.focused then SetNuiFocus(false, false) end
        SendNUIMessage({ action = 'closeUI' })
        panel = nil
    end
end

local function leave()
    close()
    showHint(nil)
    zone, status, pending, retry = nil, nil, nil, nil
end

local function fail(message)
    close()
    showHint(nil)
    status, pending, retry = nil, nil, GetGameTimer()
    ESX.ShowNotification(message or '操作逾時，請稍後再試。')
end

local function request(action, data)
    if pending or not zone then return end
    nextRequest = (nextRequest % 0x7fffffff) + 1
    pending = { id = nextRequest, start = GetGameTimer(), action = action }
    if panel then
        panel.data.pending = true
    else
        showHint('loading')
    end
    data = data or {}
    TriggerServerEvent(prefix .. 'request', nextRequest, zone, action,
        panel and panel.data.id, data.from, data.slot, data.count)
end

local function showPanel(state, message, data, ticket)
    local locker = Config.Storages[zone]
    local form = {
        id = ticket, label = locker.label, capacity = locker.capacity, slot = locker.slot,
        pending = false, message = message or '',
    }
    if state == 'buy' then
        form.action = 'openPurchaseUI'
        form.desc = locker.desc or ''
        form.purchaseType = locker.purchaseByMoney and 'money' or 'item'
        form.cost, form.currencyName = locker.purchaseCost or 0, Config.CurrencyName
        form.itemName = locker.purchaseItemLabel or locker.purchaseItemName or ''
        form.itemCount = locker.purchaseItemCount or 0
        form.locations = #Lockers.groups[locker.stashId].coords
    else
        form.action = 'openCustomInventory'
        form.inventory, form.stash, form.weight = data.inventory, data.stash, data.weight
    end
    showHint(nil)
    panel = { data = form, opened = GetGameTimer(), focused = panel and panel.focused }
    SendNUIMessage(form)
end

local function nearby(index)
    local ped = PlayerPedId()
    return not IsEntityDead(ped) and Lockers.near(GetEntityCoords(ped), Config.Storages[index])
end

RegisterNetEvent(prefix .. 'response', function(id, state, message, data, ticket)
    if source ~= 65535 or not pending or pending.id ~= id then return end
    if not nearby(zone) then return leave() end
    local action = pending.action
    pending = nil
    if state == 'error' then return fail(message) end
    status = (state == 'buy' or state == 'available') and 'buy' or 'open'
    if action == 'inspect' then return showHint(status) end
    if state == 'native' then
        close()
        showHint(nil)
        if exports.ox_inventory:openInventory('stash', data) == false then
            fail('儲物箱暫時無法開啟，請稍後再試。')
        end
    elseif state == 'buy' or state == 'custom' then
        showPanel(state, message, data, ticket)
    end
end)

RegisterNUICallback('ready', function(_, cb)
    if panel then
        panel.opened = GetGameTimer()
        panel.rendered = false
        SendNUIMessage(panel.data)
    elseif hint then
        local state = hint
        hint = nil
        showHint(state)
    end
    cb({ ok = true })
end)

local function bind(name, callback)
    RegisterNUICallback(name, function(data, cb)
        local valid = panel and type(data) == 'table' and data.id == panel.data.id
        cb({ ok = valid and callback(data) or false })
    end)
end

-- Do not take focus until the web view acknowledges the current form.
bind('rendered', function()
    if not panel.focused then SetNuiFocus(true, true) end
    panel.focused, panel.rendered = true, true
    return true
end)

bind('purchaseConfirm', function()
    if pending or panel.data.action ~= 'openPurchaseUI' then return false end
    request('purchase')
    return true
end)

bind('transfer', function(data)
    if pending or panel.data.action ~= 'openCustomInventory' then return false end
    if (data.from ~= 'inventory' and data.from ~= 'stash')
        or not Lockers.positive(data.slot) or not Lockers.positive(data.count) then return false end
    request('transfer', data)
    return true
end)

bind('closeUI', function()
    close()
    if pending then
        -- Closing the view cannot cancel a purchase already on the server.
        status, pending, retry = nil, nil, GetGameTimer()
    end
    return true
end)

local function nearest()
    local ped = PlayerPedId()
    if IsEntityDead(ped) then return end
    local coords = GetEntityCoords(ped)
    for index, locker in ipairs(Config.Storages) do
        if Lockers.near(coords, locker) then return index end
    end
end

local function step()
    local index = nearest()
    if zone ~= index then
        leave()
        zone = index
    end
    if not zone then return 750 end
    if pending then
        if Lockers.elapsed(pending.start) >= 12000 then fail() end
        return 100
    end
    if panel then
        if not panel.rendered and Lockers.elapsed(panel.opened) >= 5000 then
            fail('介面未載入，請稍後再試。')
        elseif Lockers.elapsed(panel.opened) >= 120000 then
            fail()
        end
        return 100
    end
    if LocalPlayer.state.invOpen or IsPauseMenuActive() then
        showHint(nil)
        return 200
    end
    if not status then
        if not retry or Lockers.elapsed(retry) >= 3000 then request('inspect') end
        return 100
    end
    showHint(status)
    if IsControlJustReleased(0, 38) then request('open') end
    return 0
end

CreateThread(function()
    while running do Wait(step()) end
end)

local function place(locker)
    local model = GetHashKey(locker.prop)
    if not IsModelInCdimage(model) or not IsModelValid(model) then return end
    local start = GetGameTimer()
    RequestModel(model)
    while running and not HasModelLoaded(model) and Lockers.elapsed(start) < 5000 do Wait(50) end
    if running and HasModelLoaded(model) then
        local pos = locker.coords
        local z = pos.z - (locker.placePropOnGround and 1.0 or 0.0)
        local obj = CreateObject(model, pos.x, pos.y, z, false, false, false)
        if obj ~= 0 then
            props[#props + 1] = obj
            SetEntityAsMissionEntity(obj, true, true)
            SetEntityHeading(obj, locker.heading)
            FreezeEntityPosition(obj, true)
            SetEntityInvincible(obj, true)
        end
    end
    SetModelAsNoLongerNeeded(model)
end

CreateThread(function()
    for _, locker in ipairs(Config.Storages) do
        if not running then break end
        place(locker)
    end
end)

AddEventHandler('esx:onPlayerLogout', leave)
local function cleanup(resource)
    if resource == 'ox_inventory' then leave() end
    if resource ~= GetCurrentResourceName() or not running then return end
    running = false
    leave()
    for _, obj in ipairs(props) do
        if DoesEntityExist(obj) then DeleteObject(obj) end
    end
end

AddEventHandler('onResourceStop', cleanup)
AddEventHandler('onClientResourceStop', cleanup)
