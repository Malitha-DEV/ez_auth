fx_version 'cerulean'
game 'gta5'
lua54 'yes'

name 'ez_auth'
author 'Ezio'
description '3D Account System with Gmail OTP Verification, Returning Login, Strict PC/Discord/Rockstar/Cfx.re Auto-Block, Bypass List, and Admin Menu'
version '1.0.0'

dependencies {
    'oxmysql',
    'ox_lib',
}

shared_scripts {
    '@ox_lib/init.lua',
    'config.lua',
}

client_scripts {
    'client/main.lua',
    'client/admin.lua',
}

server_scripts {
    '@oxmysql/lib/MySQL.lua',
    'server/crypto_mail.js',
    'server/main.lua',
    'server/admin.lua',
}

ui_page 'html/index.html'

files {
    'html/index.html',
    'html/style.css',
    'html/app.js',
}
