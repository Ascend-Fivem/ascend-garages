fx_version 'cerulean'
use_experimental_fxv2_oal 'yes'
lua54 'yes'
game 'gta6'

name 'ascend-garage'
description 'Garages for ascend-base on ZexM: the vehicles of the players, with what is in their trunk and glovebox'
version '1.0.0'

shared_script '@ox_lib/init.lua'

client_script 'client/main.lua'

server_scripts {
    '@oxmysql/lib/MySQL.lua',
    'server/main.lua',
}

files {
    'config.lua',
    'locales/*.json',
    'client/garages.lua',
}

dependencies {
    'oxmysql',
    'ox_lib',
    'ox_target',
    'ascend-base',
}
