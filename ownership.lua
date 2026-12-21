-- Ownership survives ox_inventory cleaning empty stashes. Never insert or
-- modify inventory data directly. Existing stashes are adopted on first use.
Ownership = {}
local owners = {}

local function save(key, owner)
    local rows = MySQL.update.await(
        'INSERT INTO jonathan_storage_ownership (name, owner) VALUES (?, ?)', { key, owner })
    assert(rows == 1, 'Ownership write did not commit')
    owners[key] = owner
end

function Ownership.lookup(locker, key, identifier)
    if not owners[key] then
        local owner = MySQL.scalar.await(
            'SELECT owner FROM jonathan_storage_ownership WHERE name = ? LIMIT 1', { key })
        if owner then
            owners[key] = owner
        else
            -- Exact equality matters: prefixes can also match unrelated stashes.
            local legacy = MySQL.scalar.await('SELECT owner FROM ox_inventory WHERE name = ? LIMIT 1', { key })
            if legacy then
                assert(locker.shared or legacy == identifier, 'Legacy owner mismatch')
                save(key, legacy)
            end
        end
    end
    local owner = owners[key]
    assert(not owner or locker.shared or owner == identifier, 'Locker owner mismatch')
    return owner
end

local function charge(session)
    local locker = session.locker
    if locker.purchaseByMoney then
        local player = ESX.GetPlayerFromId(session.src)
        local amount, balance = locker.purchaseCost, player.getMoney()
        if balance < amount then return false, Config.CurrencyName .. '不足。' end
        player.removeMoney(amount, 'Storage purchase')
        if player.getMoney() ~= balance - amount then return false, '無法確認扣款，請聯絡管理員。' end
    else
        -- Item payments use plain, stackable vouchers without metadata.
        local paid = exports.ox_inventory:RemoveItem(session.src, locker.purchaseItemName,
            locker.purchaseItemCount, {}, nil, false, true)
        if not paid then return false, '購買所需的物品不足。' end
    end
    return true
end

local function refund(session)
    local locker = session.locker
    local player = ESX.GetPlayerFromId(session.src)
    if not player or player.identifier ~= session.identifier then return false end
    if locker.purchaseByMoney then
        local before = player.getMoney()
        player.addMoney(locker.purchaseCost, 'Storage purchase refund')
        return player.getMoney() == before + locker.purchaseCost
    end
    return exports.ox_inventory:AddItem(session.src, locker.purchaseItemName, locker.purchaseItemCount)
end

-- The caller holds a lock on both source and persistent locker key until
-- this returns. ESX and MariaDB cannot participate in one transaction.
function Ownership.purchase(session)
    local paid, message = charge(session)
    if not paid then return false, message end
    local ok, err = pcall(save, session.key, session.identifier)
    if ok then return true end
    print(('[jonathan_storage] Ownership write failed for %s: %s'):format(session.key, err))
    local checked, restored = pcall(refund, session)
    if checked and restored then return false, '購買失敗，已退款。' end
    print(('[jonathan_storage] Manual refund required for %s at locker #%d'):format(
        session.identifier, session.index))
    return false, '退款尚未完成，請聯絡管理員。'
end

MySQL.ready(function()
    MySQL.query.await([[
        CREATE TABLE IF NOT EXISTS jonathan_storage_ownership (
            name VARCHAR(191) NOT NULL PRIMARY KEY,
            owner VARCHAR(128) NOT NULL
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_bin
    ]])
    Ownership.ready = true
end)
