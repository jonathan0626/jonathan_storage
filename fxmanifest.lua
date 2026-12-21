fx_version 'cerulean'
game 'gta5'

author 'Jonathan'
description 'Linked storage lockers for ESX Legacy and ox_inventory'
version '2.0.0'

dependencies { '/onesync', 'es_extended', 'oxmysql', 'ox_inventory' }
shared_scripts { '@es_extended/imports.lua', 'config.lua', 'lockers.lua' }
client_script 'client.lua'
server_scripts {
    '@oxmysql/lib/MySQL.lua',
    'ownership.lua',
    'inventory.lua',
    'server.lua',
}

ui_page 'html/index.html'
nui_callback_strict_mode 'true'
files { 'html/index.html', 'html/script.js', 'html/style.css', 'html/safe.webp' }
