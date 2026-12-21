Config = {
    useCustomInventoryUI = false,
    CurrencyName = '生存點數',
    InteractionDistance = 3.0,
}

-- Keep stashId and shared unchanged for existing inventories. Locations with
-- the same stashId share one purchase, slot count and weight limit.
local function safe(coords, heading, price)
    return {
        stashId = 'PTSD',
        shared = false,
        coords = coords,
        prop = 'prop_ld_int_safe_01',
        heading = heading,
        placePropOnGround = true,
        label = '時空儲物箱',
        desc = '一次購買，跨據點共用。\n隨時存放與取回物品。',
        purchaseByMoney = true,
        purchaseCost = price,
        -- For item payment, set purchaseByMoney = false and specify both:
        -- purchaseItemName = 'voucher', purchaseItemCount = 1,
        capacity = 10000, -- grams
        slot = 5,
    }
end

Config.Storages = {
    safe(vector3(-570.3564453125, -170.81803894043, 38.179370880127), 200.64878845214844, 5000),
    safe(vector3(2340.16015625, 3136.3544921875, 48.208709716797), 83.57007598876953, 5000),
    safe(vector3(-3588.78, -4012.86, 57.51), -89.3679428100586, 3000),
}
