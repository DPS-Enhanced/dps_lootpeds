fx_version 'cerulean'
games { 'gta5', 'gta5enhanced' }
lua54 'yes'

name 'dps_lootpeds'
author 'DPS'
description 'Armed robbery of street NPCs: draw a weapon, hold a ped up and take their cash, with a chance of a police call.'
version '4.0.0'
license 'GPL-3.0'

shared_scripts {
    '@ox_lib/init.lua',
    'config.lua',
}

client_scripts {
    '@qbx_core/modules/playerdata.lua',
    'client/main.lua',
}

server_scripts {
    'server/main.lua',
}

dependencies {
    'ox_lib',
    'ox_target',
    'ox_inventory',
    'qbx_core',
    'dps_npc',
}
