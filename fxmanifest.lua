fx_version 'cerulean'
game 'gta5'
lua54 'yes'

name 'amc_prescription'
description 'Medical prescription pipeline for ESX + ox_lib + ox_inventory + ox_target'
version '1.0.0'

shared_scripts {
    '@es_extended/imports.lua',
    '@ox_lib/init.lua',
    'config.lua',
}

client_scripts {
    'client/main.lua',
}

server_scripts {
    '@oxmysql/lib/MySQL.lua',
    'server/main.lua',
}

dependencies {
    'es_extended',
    'ox_lib',
    'ox_inventory',
    'ox_target',
    'oxmysql',
}
