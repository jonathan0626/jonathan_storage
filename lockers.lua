-- Shared configuration validation and zone geometry.
Lockers = { groups = {} }

function Lockers.positive(n)
    return type(n) == 'number' and math.tointeger(n) and n > 0 and n <= 0x7fffffff
end

function Lockers.near(coords, locker)
    local dst = locker.coords
    local x, y, z = coords.x - dst.x, coords.y - dst.y, coords.z - dst.z
    return x*x + y*y + z*z <= Config.InteractionDistance ^ 2
end

function Lockers.elapsed(start)
    return (GetGameTimer() - start) & 0xffffffff
end

assert(Config.InteractionDistance > 0 and #Config.Storages > 0, 'Invalid interaction range or empty storage list')
for index, locker in ipairs(Config.Storages) do
    local id = locker.stashId
    local message = 'Invalid storage configuration at index ' .. index
    assert(type(id) == 'string' and id:match('^[%w_-]+$') and #id <= 32, message)
    assert(type(locker.shared) == 'boolean' and type(locker.purchaseByMoney) == 'boolean', message)
    assert(Lockers.positive(locker.slot) and Lockers.positive(locker.capacity), message)
    if locker.purchaseByMoney then
        assert(Lockers.positive(locker.purchaseCost), message)
    else
        assert(type(locker.purchaseItemName) == 'string' and locker.purchaseItemName ~= ''
            and Lockers.positive(locker.purchaseItemCount), message)
    end

    local group = Lockers.groups[id]
    if not group then
        group = { locker = locker, coords = {} }
        Lockers.groups[id] = group
    end
    local first = group.locker
    assert(first.shared == locker.shared and first.slot == locker.slot and first.capacity == locker.capacity,
        id .. ': linked lockers must use the same owner mode, slot count and capacity')
    group.coords[#group.coords + 1] = locker.coords
    locker.label = locker.label:gsub('~%w+~', '')
end
