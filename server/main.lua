local authenticatedPlayers = {} -- [source] = accountId
local bypassCache = {}          -- [discordId] = { label, skip_auth_screen }
local loginAttempts = {}        -- [key] = { count, lockedUntil }
local dbReady = false

-- Wait helper for DB readiness
local function waitForDb()
    while not dbReady do
        Wait(50)
    end
end

-- Node.js crypto/mail export wrappers
local cryptoRes = GetCurrentResourceName()

local function hashPassword(password)
    return exports[cryptoRes]:hashPassword(password)
end

local function verifyPassword(password, storedHash)
    return exports[cryptoRes]:verifyPassword(password, storedHash)
end

local function hashOtp(code, accountId)
    return exports[cryptoRes]:hashOtp(code, accountId)
end

local function hashToken(token)
    return exports[cryptoRes]:hashToken(token)
end

local function generateOtp(length)
    return exports[cryptoRes]:generateOtp(length)
end

local function isSmtpConfigured()
    return exports[cryptoRes]:isSmtpConfigured()
end

-- Database initialization
local function initDatabase()
    MySQL.query.await([[
        CREATE TABLE IF NOT EXISTS `ez_accounts` (
            `id` INT NOT NULL AUTO_INCREMENT,
            `username` VARCHAR(32) NOT NULL,
            `email` VARCHAR(120) NOT NULL,
            `password_hash` VARCHAR(255) NOT NULL,
            `license2` VARCHAR(80) NULL,
            `license` VARCHAR(80) NULL,
            `fivem_id` VARCHAR(40) NULL,
            `discord_id` VARCHAR(40) NULL,
            `hw_tokens` LONGTEXT NOT NULL,
            `email_verified` TINYINT(1) NOT NULL DEFAULT 0,
            `bypass_lock` TINYINT(1) NOT NULL DEFAULT 0,
            `is_blocked` TINYINT(1) NOT NULL DEFAULT 0,
            `blocked_reason` VARCHAR(255) NULL,
            `blocked_at` DATETIME NULL,
            `blocked_by` VARCHAR(80) NULL,
            `verified_at` DATETIME NULL,
            `last_login_at` DATETIME NULL,
            `created_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
            PRIMARY KEY (`id`),
            UNIQUE KEY `uniq_username` (`username`),
            UNIQUE KEY `uniq_email` (`email`),
            UNIQUE KEY `uniq_license2` (`license2`),
            UNIQUE KEY `uniq_fivem_id` (`fivem_id`),
            UNIQUE KEY `uniq_discord_id` (`discord_id`)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
    ]])

    MySQL.query.await([[
        CREATE TABLE IF NOT EXISTS `ez_auth_otps` (
            `id` INT NOT NULL AUTO_INCREMENT,
            `account_id` INT NOT NULL,
            `purpose` ENUM('verify', 'reset') NOT NULL DEFAULT 'verify',
            `code_hash` VARCHAR(64) NOT NULL,
            `attempts` INT NOT NULL DEFAULT 0,
            `expires_at` DATETIME NOT NULL,
            `last_sent_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
            `created_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
            PRIMARY KEY (`id`),
            KEY `idx_account_purpose` (`account_id`, `purpose`),
            CONSTRAINT `fk_ez_auth_otps_account` FOREIGN KEY (`account_id`) REFERENCES `ez_accounts`(`id`) ON DELETE CASCADE
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
    ]])

    MySQL.query.await([[
        CREATE TABLE IF NOT EXISTS `ez_auth_bypass` (
            `discord_id` VARCHAR(40) NOT NULL,
            `label` VARCHAR(80) NULL,
            `skip_auth_screen` TINYINT(1) NOT NULL DEFAULT 0,
            `added_by` VARCHAR(80) NULL,
            `created_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
            PRIMARY KEY (`discord_id`)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
    ]])

    MySQL.query.await([[
        CREATE TABLE IF NOT EXISTS `ez_auth_logs` (
            `id` INT NOT NULL AUTO_INCREMENT,
            `account_id` INT NULL,
            `username` VARCHAR(32) NULL,
            `event_type` VARCHAR(40) NOT NULL,
            `discord_id` VARCHAR(40) NULL,
            `license2` VARCHAR(80) NULL,
            `fivem_id` VARCHAR(40) NULL,
            `details` VARCHAR(255) NULL,
            `created_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
            PRIMARY KEY (`id`),
            KEY `idx_event_type` (`event_type`),
            KEY `idx_created_at` (`created_at`),
            CONSTRAINT `fk_ez_auth_logs_account` FOREIGN KEY (`account_id`) REFERENCES `ez_accounts`(`id`) ON DELETE SET NULL
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
    ]])
end

function EzAuth_ReloadBypassCache()
    local rows = MySQL.query.await('SELECT discord_id, label, skip_auth_screen FROM ez_auth_bypass') or {}
    local fresh = {}
    for i = 1, #rows do
        fresh[tostring(rows[i].discord_id)] = {
            label = rows[i].label or 'Special Player',
            skip_auth_screen = rows[i].skip_auth_screen == 1,
        }
    end
    bypassCache = fresh
end

function EzAuth_LogEvent(accountId, username, eventType, ids, details)
    ids = ids or {}
    MySQL.insert('INSERT INTO ez_auth_logs (account_id, username, event_type, discord_id, license2, fivem_id, details) VALUES (?, ?, ?, ?, ?, ?, ?)', {
        accountId,
        username,
        eventType,
        ids.discord,
        ids.license2,
        ids.fivem,
        details and tostring(details):sub(1, 250) or nil,
    })
end

local function detectFramework()
    if Config.Framework and Config.Framework ~= 'auto' then
        return Config.Framework:lower()
    end
    if GetResourceState('qbx_core') == 'started' then return 'qbox' end
    if GetResourceState('qb-core') == 'started' then return 'qbcore' end
    if GetResourceState('es_extended') == 'started' then return 'esx' end
    return 'standalone'
end

function EzAuth_IsAdmin(src)
    if src == 0 then return true end
    if IsPlayerAceAllowed(src, Config.AdminAce) or IsPlayerAceAllowed(src, 'group.admin') or IsPlayerAceAllowed(src, 'group.god') then
        return true
    end

    local fw = detectFramework()
    if fw == 'qbox' then
        local ok, res = pcall(function() return exports.qbx_core:HasPermission(src, 'admin') end)
        if ok and res then return true end
    elseif fw == 'qbcore' then
        local ok, res = pcall(function()
            local QBCore = exports['qb-core']:GetCoreObject()
            return QBCore and QBCore.Functions.HasPermission(src, 'admin')
        end)
        if ok and res then return true end
    elseif fw == 'esx' then
        local ok, res = pcall(function()
            local ESX = exports['es_extended']:getSharedObject()
            local xPlayer = ESX and ESX.GetPlayerFromId(src)
            if not xPlayer then return false end
            local g = xPlayer.getGroup()
            return g == 'admin' or g == 'superadmin' or g == 'owner'
        end)
        if ok and res then return true end
    end

    return false
end

function EzAuth_NotifyAdmins(msg)
    for _, pid in ipairs(GetPlayers()) do
        local src = tonumber(pid)
        if src and EzAuth_IsAdmin(src) then
            TriggerClientEvent('ox_lib:notify', src, {
                title = 'EZ Auth Security',
                description = msg,
                type = 'error',
                duration = 8000,
            })
        end
    end
    print(('[ez_auth][SECURITY] %s'):format(msg))
end

local function extractIdentifiers(src)
    local ids = {
        license2 = GetPlayerIdentifierByType(src, 'license2'),
        license = GetPlayerIdentifierByType(src, 'license'),
        discord = nil,
        fivem = nil,
        tokens = {},
        tokenMap = {},
    }

    local rawDiscord = GetPlayerIdentifierByType(src, 'discord')
    if rawDiscord then
        ids.discord = rawDiscord:gsub('^discord:', '')
    end

    local rawFivem = GetPlayerIdentifierByType(src, 'fivem')
    if rawFivem then
        ids.fivem = rawFivem:gsub('^fivem:', '')
    end

    local numTokens = GetNumPlayerTokens(src) or 0
    for i = 0, numTokens - 1 do
        local t = GetPlayerToken(src, i)
        if t and t ~= '' then
            local h = hashToken(t)
            if not ids.tokenMap[h] then
                ids.tokenMap[h] = true
                ids.tokens[#ids.tokens + 1] = h
            end
        end
    end

    return ids
end

local function countTokenMatches(storedJson, incomingTokenMap)
    if not storedJson or storedJson == '' then return 0, 0 end
    local ok, stored = pcall(json.decode, storedJson)
    if not ok or type(stored) ~= 'table' or #stored == 0 then return 0, 0 end

    local matches = 0
    for i = 1, #stored do
        if incomingTokenMap[stored[i]] then
            matches = matches + 1
        end
    end
    return matches, #stored
end

local function getBypassStatus(src, ids, account)
    local isBypassed = false
    local skipAuth = false

    if Config.BypassAdmins and EzAuth_IsAdmin(src) then
        isBypassed = true
        skipAuth = Config.BypassSkipAuthScreen == true
    end

    if ids.discord then
        if Config.BypassDiscordIds[ids.discord] then
            isBypassed = true
            skipAuth = skipAuth or (Config.BypassSkipAuthScreen == true)
        end

        local dbEntry = bypassCache[ids.discord]
        if dbEntry then
            isBypassed = true
            skipAuth = skipAuth or dbEntry.skip_auth_screen
        end
    end

    if account and account.bypass_lock == 1 then
        isBypassed = true
    end

    return isBypassed, skipAuth
end

local function maskEmail(email)
    if not email or not email:find('@') then return '***@gmail.com' end
    local localPart, domain = email:match('^([^@]+)@(.+)$')
    if not localPart or not domain then return '***@gmail.com' end
    if #localPart <= 2 then
        return localPart:sub(1, 1) .. '***@' .. domain
    end
    return localPart:sub(1, 2) .. string.rep('*', math.min(5, #localPart - 2)) .. '@' .. domain
end

local function isValidEmail(email)
    if type(email) ~= 'string' then return false end
    email = email:lower():gsub('^%s+', ''):gsub('%s+$', '')
    if #email > 120 then return false end
    local localPart, domain = email:match('^([a-z0-9._%%+-]+)@([a-z0-9.-]+%.[a-z]+)$')
    if not localPart or not domain then return false end
    if Config.AllowedEmailDomains and next(Config.AllowedEmailDomains) ~= nil then
        return Config.AllowedEmailDomains[domain] == true
    end
    return true
end

local function isValidUsername(username)
    if type(username) ~= 'string' then return false end
    username = username:gsub('^%s+', ''):gsub('%s+$', '')
    if #username < Config.MinUsernameLength or #username > Config.MaxUsernameLength then
        return false
    end
    return username:match('^[A-Za-z0-9_.-]+$') ~= nil
end

local function sendOtpToEmail(accountId, email, username, purpose)
    local code = generateOtp(Config.OtpLength)
    local codeHash = hashOtp(code, accountId)

    MySQL.query.await('DELETE FROM ez_auth_otps WHERE account_id = ? AND purpose = ?', { accountId, purpose })
    MySQL.insert.await(
        'INSERT INTO ez_auth_otps (account_id, purpose, code_hash, attempts, expires_at, last_sent_at) VALUES (?, ?, ?, 0, DATE_ADD(NOW(), INTERVAL ? SECOND), NOW())',
        { accountId, purpose, codeHash, Config.OtpExpirySeconds }
    )

    local p = promise.new()
    if not isSmtpConfigured() then
        if Config.DevConsoleOtpFallback then
            print(('[ez_auth][DEV OTP] Email: %s | User: %s | Purpose: %s | Code: %s'):format(email, username, purpose, code))
            p:resolve({ ok = true, devFallback = true })
        else
            print('[ez_auth][ERROR] Gmail SMTP convars (ez_auth:smtp_user / ez_auth:smtp_pass) are not set in server.cfg!')
            p:resolve({ ok = false, err = 'Email service is not configured on the server. Please contact an admin.' })
        end
        return Citizen.Await(p)
    end

    exports[cryptoRes]:sendOtpEmail(email, username, code, purpose, Config.ServerName, function(ok, err)
        if not ok then
            print(('[ez_auth][SMTP ERROR] Failed sending to %s: %s'):format(email, tostring(err)))
            p:resolve({ ok = false, err = 'Failed to send verification email. Please check your Gmail address or contact an admin.' })
        else
            p:resolve({ ok = true })
        end
    end)

    return Citizen.Await(p)
end

-- Check strict identity match against a stored account row.
-- Returns: isMatch (bool), mismatchType (string|nil), mismatchDesc (string|nil)
local function checkAccountBindingMatch(account, ids)
    if Config.EnforceOneDiscord and account.discord_id and account.discord_id ~= '' then
        if not ids.discord or ids.discord ~= account.discord_id then
            return false, 'auto_block_discord', ('Discord mismatch (expected %s, got %s)'):format(account.discord_id, ids.discord or 'none')
        end
    end

    if Config.EnforceOneRockstar and account.license2 and account.license2 ~= '' then
        if not ids.license2 or ids.license2 ~= account.license2 then
            return false, 'auto_block_rockstar', ('Rockstar license mismatch (expected %s, got %s)'):format(account.license2, ids.license2 or 'none')
        end
    end

    if Config.EnforceOneCfx and account.fivem_id and account.fivem_id ~= '' then
        if not ids.fivem or ids.fivem ~= account.fivem_id then
            return false, 'auto_block_cfx', ('Cfx.re account mismatch (expected %s, got %s)'):format(account.fivem_id, ids.fivem or 'none')
        end
    end

    if Config.EnforceOnePC then
        local matches, storedCount = countTokenMatches(account.hw_tokens, ids.tokenMap)
        if storedCount > 0 then
            local required = math.min(Config.MinTokenMatches, storedCount)
            if matches < required then
                return false, 'auto_block_pc', ('Different PC detected (%d/%d matching hardware tokens)'):format(matches, required)
            end
        end
    end

    return true, nil, nil
end

local function autoBlockAccount(account, eventType, reason, ids)
    local byTag = eventType:upper():gsub('^AUTO_BLOCK_', 'SYSTEM_AUTO_')
    MySQL.update.await(
        'UPDATE ez_accounts SET is_blocked = 1, blocked_reason = ?, blocked_at = NOW(), blocked_by = ? WHERE id = ?',
        { reason, byTag, account.id }
    )
    EzAuth_LogEvent(account.id, account.username, eventType, ids, reason)
    EzAuth_NotifyAdmins(('Account "%s" AUTO-BLOCKED (%s): %s'):format(account.username, byTag, reason))
end

local function findAccountsMatchingAny(ids)
    local results = {}
    local seen = {}

    local function addRows(rows)
        if not rows then return end
        for i = 1, #rows do
            if not seen[rows[i].id] then
                seen[rows[i].id] = true
                results[#results + 1] = rows[i]
            end
        end
    end

    if ids.discord then
        addRows(MySQL.query.await('SELECT * FROM ez_accounts WHERE discord_id = ?', { ids.discord }))
    end
    if ids.license2 then
        addRows(MySQL.query.await('SELECT * FROM ez_accounts WHERE license2 = ?', { ids.license2 }))
    end
    if ids.fivem then
        addRows(MySQL.query.await('SELECT * FROM ez_accounts WHERE fivem_id = ?', { ids.fivem }))
    end

    -- Check PC hardware tokens against existing accounts
    if Config.EnforceOnePC and #ids.tokens > 0 then
        local allRows = MySQL.query.await('SELECT * FROM ez_accounts WHERE hw_tokens IS NOT NULL AND hw_tokens != "[]"') or {}
        for i = 1, #allRows do
            local row = allRows[i]
            if not seen[row.id] then
                local matches, storedCount = countTokenMatches(row.hw_tokens, ids.tokenMap)
                local required = math.min(Config.MinTokenMatches, math.max(1, storedCount))
                if storedCount > 0 and matches >= required then
                    seen[row.id] = true
                    results[#results + 1] = row
                end
            end
        end
    end

    return results
end

-- Helper to fill missing identifiers after an admin reset a binding
local function syncMissingBindings(account, ids)
    local updates = {}
    local params = {}

    if (not account.discord_id or account.discord_id == '') and ids.discord then
        updates[#updates + 1] = 'discord_id = ?'
        params[#params + 1] = ids.discord
        account.discord_id = ids.discord
    end
    if (not account.license2 or account.license2 == '') and ids.license2 then
        updates[#updates + 1] = 'license2 = ?'
        params[#params + 1] = ids.license2
        account.license2 = ids.license2
    end
    if (not account.license or account.license == '') and ids.license then
        updates[#updates + 1] = 'license = ?'
        params[#params + 1] = ids.license
        account.license = ids.license
    end
    if (not account.fivem_id or account.fivem_id == '') and ids.fivem then
        updates[#updates + 1] = 'fivem_id = ?'
        params[#params + 1] = ids.fivem
        account.fivem_id = ids.fivem
    end
    if (not account.hw_tokens or account.hw_tokens == '[]' or account.hw_tokens == '') and #ids.tokens > 0 then
        local encoded = json.encode(ids.tokens)
        updates[#updates + 1] = 'hw_tokens = ?'
        params[#params + 1] = encoded
        account.hw_tokens = encoded
    end

    if #updates > 0 then
        params[#params + 1] = account.id
        MySQL.update.await(('UPDATE ez_accounts SET %s WHERE id = ?'):format(table.concat(updates, ', ')), params)
    end
end

-- Pre-check on playerConnecting
AddEventHandler('playerConnecting', function(name, _, deferrals)
    local src = source
    deferrals.defer()
    Wait(0)

    deferrals.update('🔒 Checking security & account bindings...')
    waitForDb()

    local ids = extractIdentifiers(src)
    local isBypassed = getBypassStatus(src, ids, nil)

    if Config.RequireDiscord and not ids.discord and not isBypassed then
        deferrals.done('⚠️ Discord Required: Please open Discord, link it to FiveM, and reconnect.')
        return
    end

    if Config.RequireCfx and not ids.fivem and not isBypassed then
        deferrals.done('⚠️ Cfx.re Account Required: Please sign in to your Cfx.re account in FiveM settings and reconnect.')
        return
    end

    local matches = findAccountsMatchingAny(ids)

    -- Block reconnecting while on a login/reset cooldown
    if not isBypassed then
        local lockKey = (ids.discord and ('discord:' .. ids.discord))
            or (ids.license2 and ('license2:' .. ids.license2))
            or (ids.license and ('license:' .. ids.license))
            or (ids.fivem and ('fivem:' .. ids.fivem))
        if lockKey then
            local entry = loginAttempts[lockKey]
            local now = os.time()
            if entry and entry.lockedUntil and entry.lockedUntil > now then
                local waitSec = entry.lockedUntil - now
                local mins = math.floor(waitSec / 60)
                local secs = waitSec % 60
                local waitStr = (mins > 0 and secs > 0) and ('%d min %d sec'):format(mins, secs)
                    or (mins > 0 and ('%d min'):format(mins) or ('%d sec'):format(secs))
                deferrals.done(('⏳ TOO MANY FAILED ATTEMPTS\nYou are on a cooldown for %s. Please try again later.'):format(waitStr))
                return
            end
        end
    end

    if #matches == 0 then
        -- Brand new player, allow them to connect to Create Account screen
        deferrals.done()
        return
    end

    -- Check if any matched account is blocked or has a binding mismatch
    for i = 1, #matches do
        local acc = matches[i]
        local accBypassed = getBypassStatus(src, ids, acc)

        if acc.is_blocked == 1 and not accBypassed then
            local reason = acc.blocked_reason or 'Security violation detected.'
            deferrals.done(('🚫 ACCOUNT BLOCKED (%s)\nReason: %s\nPlease contact server staff/admin to remove this block.'):format(acc.username, reason))
            return
        end

        if not accBypassed then
            local okMatch, mismatchType, mismatchDesc = checkAccountBindingMatch(acc, ids)
            if not okMatch then
                if Config.AutoBlockOnMismatch then
                    autoBlockAccount(acc, mismatchType, mismatchDesc, ids)
                    deferrals.done(('🚫 ACCOUNT AUTO-BLOCKED (%s)\n%s\nYou have been kicked for security. Contact an admin to unblock.'):format(acc.username, mismatchDesc))
                else
                    deferrals.done(('🚫 Security Mismatch (%s): %s\nUse your registered PC, Discord, Rockstar & Cfx.re account.'):format(acc.username, mismatchDesc))
                end
                return
            end
        end
    end

    deferrals.done()
end)

AddEventHandler('playerDropped', function()
    local src = source
    authenticatedPlayers[src] = nil
end)

-- Helper: find the player's own account row
local function findPrimaryAccountForPlayer(src, ids)
    local acc = nil
    if ids.discord then
        acc = MySQL.single.await('SELECT * FROM ez_accounts WHERE discord_id = ? LIMIT 1', { ids.discord })
    end
    if not acc and ids.license2 then
        acc = MySQL.single.await('SELECT * FROM ez_accounts WHERE license2 = ? LIMIT 1', { ids.license2 })
    end
    if not acc and ids.fivem then
        acc = MySQL.single.await('SELECT * FROM ez_accounts WHERE fivem_id = ? LIMIT 1', { ids.fivem })
    end
    return acc
end

-- Rate-limit helpers (keyed by persistent player identity so reconnecting cannot bypass cooldown)
local function getRateLimitKey(src, ids)
    if ids then
        if ids.discord then return 'discord:' .. ids.discord end
        if ids.license2 then return 'license2:' .. ids.license2 end
        if ids.license then return 'license:' .. ids.license end
        if ids.fivem then return 'fivem:' .. ids.fivem end
    end
    return 'src:' .. tostring(src)
end

local function formatCooldown(seconds)
    seconds = math.max(1, math.floor(tonumber(seconds) or 0))
    local mins = math.floor(seconds / 60)
    local secs = seconds % 60
    if mins > 0 and secs > 0 then
        return ('%d min %d sec'):format(mins, secs)
    elseif mins > 0 then
        return ('%d min'):format(mins)
    end
    return ('%d sec'):format(secs)
end

local function checkRateLimit(key)
    local entry = loginAttempts[key]
    if not entry then return true, 0 end
    local now = os.time()
    if entry.lockedUntil and entry.lockedUntil > now then
        return false, entry.lockedUntil - now
    end
    if entry.lockedUntil and entry.lockedUntil > 0 and entry.lockedUntil <= now then
        loginAttempts[key] = nil
    end
    return true, 0
end

local function recordFailedAttempt(key, maxAttempts, lockoutSeconds)
    local now = os.time()
    maxAttempts = maxAttempts or Config.MaxLoginAttempts or 5
    lockoutSeconds = lockoutSeconds or Config.LoginLockoutSeconds or 1800
    local entry = loginAttempts[key] or { count = 0, lockedUntil = 0 }
    if entry.lockedUntil and entry.lockedUntil > 0 and entry.lockedUntil <= now then
        entry.count = 0
        entry.lockedUntil = 0
    end
    entry.count = entry.count + 1
    if entry.count >= maxAttempts then
        entry.lockedUntil = now + lockoutSeconds
        loginAttempts[key] = entry
        return lockoutSeconds, 0
    end
    loginAttempts[key] = entry
    return 0, math.max(0, maxAttempts - entry.count)
end

local function clearFailedLogins(key)
    loginAttempts[key] = nil
end

-- ========================
-- Client Auth Callbacks
-- ========================

lib.callback.register('ez_auth:server:getAuthState', function(src)
    waitForDb()
    local ids = extractIdentifiers(src)
    local account = findPrimaryAccountForPlayer(src, ids)
    local isBypassed, skipAuth = getBypassStatus(src, ids, account)

    if skipAuth then
        authenticatedPlayers[src] = account and account.id or -1
        EzAuth_LogEvent(account and account.id or nil, account and account.username or GetPlayerName(src), 'bypass_login', ids, 'Skipped auth screen via bypass')
        return {
            mode = 'bypass',
            serverName = Config.ServerName,
            serverSubtitle = Config.ServerSubtitle,
        }
    end

    if not account then
        return {
            mode = 'register',
            discordLinked = ids.discord ~= nil,
            discordId = ids.discord,
            cfxLinked = ids.fivem ~= nil,
            isBypassed = isBypassed,
            serverName = Config.ServerName,
            serverSubtitle = Config.ServerSubtitle,
            forgotEnabled = Config.EnableForgotPassword,
            allowedDomains = Config.AllowedEmailDomains,
        }
    end

    if account.email_verified == 0 then
        return {
            mode = 'verify',
            username = account.username,
            maskedEmail = maskEmail(account.email),
            discordLinked = ids.discord ~= nil,
            discordId = ids.discord,
            cfxLinked = ids.fivem ~= nil,
            isBypassed = isBypassed,
            serverName = Config.ServerName,
            serverSubtitle = Config.ServerSubtitle,
            forgotEnabled = Config.EnableForgotPassword,
        }
    end

    return {
        mode = 'login',
        usernameHint = account.username,
        discordLinked = ids.discord ~= nil,
        discordId = ids.discord,
        cfxLinked = ids.fivem ~= nil,
        isBypassed = isBypassed,
        serverName = Config.ServerName,
        serverSubtitle = Config.ServerSubtitle,
        forgotEnabled = Config.EnableForgotPassword,
    }
end)

lib.callback.register('ez_auth:server:register', function(src, data)
    waitForDb()
    if type(data) ~= 'table' then return { ok = false, err = 'Invalid request.' } end

    local username = (tostring(data.username or '')):gsub('^%s+', ''):gsub('%s+$', '')
    local email = (tostring(data.email or '')):lower():gsub('^%s+', ''):gsub('%s+$', '')
    local password = tostring(data.password or '')
    local confirmPassword = tostring(data.confirmPassword or '')

    if not isValidUsername(username) then
        return { ok = false, err = ('Username must be %d-%d characters (letters, numbers, _ . - only).'):format(Config.MinUsernameLength, Config.MaxUsernameLength) }
    end
    if not isValidEmail(email) then
        return { ok = false, err = 'Please enter a valid @gmail.com email address.' }
    end
    if #password < Config.MinPasswordLength or #password > Config.MaxPasswordLength then
        return { ok = false, err = ('Password must be at least %d characters.'):format(Config.MinPasswordLength) }
    end
    if password ~= confirmPassword then
        return { ok = false, err = 'Passwords do not match.' }
    end

    local ids = extractIdentifiers(src)
    local isBypassed = getBypassStatus(src, ids, nil)

    if Config.RequireDiscord and not ids.discord and not isBypassed then
        return { ok = false, err = 'Discord must be open and linked to create an account.' }
    end
    if Config.RequireCfx and not ids.fivem and not isBypassed then
        return { ok = false, err = 'Cfx.re account must be linked to create an account.' }
    end

    -- Atomic uniqueness check
    local existingUser = MySQL.scalar.await('SELECT id FROM ez_accounts WHERE username = ? LIMIT 1', { username })
    if existingUser then
        return { ok = false, err = 'That username is already taken.' }
    end
    local existingEmail = MySQL.scalar.await('SELECT id FROM ez_accounts WHERE email = ? LIMIT 1', { email })
    if existingEmail then
        return { ok = false, err = 'That Gmail address is already registered.' }
    end

    local conflicts = findAccountsMatchingAny(ids)
    if #conflicts > 0 then
        local existingName = conflicts[1] and conflicts[1].username
        local msg = existingName
            and ('An account (%s) is already registered on this PC, Discord, Rockstar, or Cfx.re account. Please sign in instead.'):format(existingName)
            or 'An account is already registered on this PC, Discord, Rockstar, or Cfx.re account. Please sign in instead.'
        return { ok = false, err = msg }
    end

    local pwHash = hashPassword(password)
    local hwJson = json.encode(ids.tokens)

    local okInsert, accountId = pcall(function()
        return MySQL.insert.await(
            'INSERT INTO ez_accounts (username, email, password_hash, license2, license, fivem_id, discord_id, hw_tokens, email_verified) VALUES (?, ?, ?, ?, ?, ?, ?, ?, 0)',
            { username, email, pwHash, ids.license2, ids.license, ids.fivem, ids.discord, hwJson }
        )
    end)

    if not okInsert or not accountId then
        return { ok = false, err = 'An account is already registered on this PC, Discord, Rockstar, or Cfx.re account. Please sign in instead.' }
    end

    EzAuth_LogEvent(accountId, username, 'register', ids, 'New account created: ' .. maskEmail(email))

    local mailRes = sendOtpToEmail(accountId, email, username, 'verify')
    return {
        ok = true,
        username = username,
        maskedEmail = maskEmail(email),
        mailSent = mailRes.ok,
        mailWarning = not mailRes.ok and mailRes.err or nil,
        devFallback = mailRes.devFallback or false,
        resendCooldown = Config.OtpResendCooldownSeconds,
    }
end)

lib.callback.register('ez_auth:server:verifyEmail', function(src, code)
    waitForDb()
    code = tostring(code or ''):gsub('%s+', '')
    if #code ~= Config.OtpLength or not code:match('^%d+$') then
        return { ok = false, err = ('Please enter the %d-digit verification code.'):format(Config.OtpLength) }
    end

    local ids = extractIdentifiers(src)
    local account = findPrimaryAccountForPlayer(src, ids)
    if not account then
        return { ok = false, err = 'Account not found. Please create an account first.' }
    end
    if account.is_blocked == 1 and not getBypassStatus(src, ids, account) then
        return { ok = false, err = 'Your account is blocked. Contact an admin.' }
    end

    local otpRow = MySQL.single.await(
        'SELECT *, (expires_at < NOW()) AS is_expired FROM ez_auth_otps WHERE account_id = ? AND purpose = "verify" ORDER BY id DESC LIMIT 1',
        { account.id }
    )
    if not otpRow then
        return { ok = false, err = 'No verification code found. Please click Resend Code.' }
    end
    if otpRow.is_expired == 1 then
        return { ok = false, err = 'This code has expired. Please click Resend Code.' }
    end
    if otpRow.attempts >= Config.MaxOtpAttempts then
        return { ok = false, err = 'Too many wrong attempts. Please click Resend Code for a new code.' }
    end

    local submittedHash = hashOtp(code, account.id)
    if submittedHash ~= otpRow.code_hash then
        MySQL.update.await('UPDATE ez_auth_otps SET attempts = attempts + 1 WHERE id = ?', { otpRow.id })
        local remaining = math.max(0, Config.MaxOtpAttempts - (otpRow.attempts + 1))
        return { ok = false, err = ('Invalid code. %d attempt(s) remaining.'):format(remaining) }
    end

    MySQL.query.await('DELETE FROM ez_auth_otps WHERE account_id = ? AND purpose = "verify"', { account.id })
    MySQL.update.await('UPDATE ez_accounts SET email_verified = 1, verified_at = NOW(), last_login_at = NOW() WHERE id = ?', { account.id })
    syncMissingBindings(account, ids)

    authenticatedPlayers[src] = account.id
    EzAuth_LogEvent(account.id, account.username, 'verify', ids, 'Gmail verified & signed in')

    return { ok = true, username = account.username }
end)

lib.callback.register('ez_auth:server:resendOtp', function(src)
    waitForDb()
    local ids = extractIdentifiers(src)
    local account = findPrimaryAccountForPlayer(src, ids)
    if not account then
        return { ok = false, err = 'Account not found.' }
    end
    if account.email_verified == 1 then
        return { ok = false, err = 'Your Gmail is already verified.' }
    end

    local last = MySQL.single.await(
        'SELECT TIMESTAMPDIFF(SECOND, last_sent_at, NOW()) AS elapsed FROM ez_auth_otps WHERE account_id = ? AND purpose = "verify" ORDER BY id DESC LIMIT 1',
        { account.id }
    )
    if last and last.elapsed and last.elapsed < Config.OtpResendCooldownSeconds then
        local wait = Config.OtpResendCooldownSeconds - last.elapsed
        return { ok = false, err = ('Please wait %d seconds before resending.'):format(wait), cooldown = wait }
    end

    local mailRes = sendOtpToEmail(account.id, account.email, account.username, 'verify')
    if not mailRes.ok then
        return { ok = false, err = mailRes.err }
    end

    return {
        ok = true,
        maskedEmail = maskEmail(account.email),
        devFallback = mailRes.devFallback or false,
        resendCooldown = Config.OtpResendCooldownSeconds,
    }
end)

lib.callback.register('ez_auth:server:changeEmail', function(src, newEmail)
    waitForDb()
    newEmail = tostring(newEmail or ''):lower():gsub('^%s+', ''):gsub('%s+$', '')
    if not isValidEmail(newEmail) then
        return { ok = false, err = 'Please enter a valid @gmail.com email address.' }
    end

    local ids = extractIdentifiers(src)
    local account = findPrimaryAccountForPlayer(src, ids)
    if not account or account.email_verified == 1 then
        return { ok = false, err = 'Cannot change email at this stage.' }
    end

    local exists = MySQL.scalar.await('SELECT id FROM ez_accounts WHERE email = ? AND id != ? LIMIT 1', { newEmail, account.id })
    if exists then
        return { ok = false, err = 'That Gmail address is already in use.' }
    end

    MySQL.update.await('UPDATE ez_accounts SET email = ? WHERE id = ?', { newEmail, account.id })
    local mailRes = sendOtpToEmail(account.id, newEmail, account.username, 'verify')
    if not mailRes.ok then
        return { ok = false, err = mailRes.err }
    end

    return {
        ok = true,
        maskedEmail = maskEmail(newEmail),
        resendCooldown = Config.OtpResendCooldownSeconds,
    }
end)

lib.callback.register('ez_auth:server:login', function(src, data)
    waitForDb()
    if type(data) ~= 'table' then return { ok = false, err = 'Invalid request.' } end

    local username = tostring(data.username or ''):gsub('^%s+', ''):gsub('%s+$', '')
    local password = tostring(data.password or '')
    if username == '' or password == '' then
        return { ok = false, err = 'Please enter both username and password.' }
    end

    local ids = extractIdentifiers(src)
    local limitKey = getRateLimitKey(src, ids)
    local allowed, waitSec = checkRateLimit(limitKey)
    if not allowed then
        local waitStr = formatCooldown(waitSec)
        DropPlayer(src, ('⏳ TOO MANY FAILED ATTEMPTS\nYou are on a cooldown for %s. Please try again later.'):format(waitStr))
        return { ok = false, err = ('Too many failed attempts. Try again in %s.'):format(waitStr) }
    end

    local account = MySQL.single.await('SELECT * FROM ez_accounts WHERE username = ? LIMIT 1', { username })
    if not account then
        local lockedFor, remaining = recordFailedAttempt(limitKey, Config.MaxLoginAttempts, Config.LoginLockoutSeconds)
        EzAuth_LogEvent(nil, username, lockedFor > 0 and 'login_lockout' or 'login_fail', ids, lockedFor > 0 and 'Locked out (30 min) after max failed logins' or 'Unknown username')
        if lockedFor > 0 then
            local waitStr = formatCooldown(lockedFor)
            DropPlayer(src, ('⏳ TOO MANY FAILED ATTEMPTS\nYou are on a cooldown for %s. Please try again later.'):format(waitStr))
            return { ok = false, err = ('Too many failed attempts. Locked for %s.'):format(waitStr) }
        end
        return { ok = false, err = ('Invalid username or password. %d attempt(s) remaining.'):format(remaining) }
    end

    local isBypassed = getBypassStatus(src, ids, account)

    if account.is_blocked == 1 and not isBypassed then
        DropPlayer(src, ('🚫 ACCOUNT BLOCKED (%s)\nReason: %s\nContact an admin to remove the block.'):format(account.username, account.blocked_reason or 'Security block'))
        return { ok = false, err = 'Account is blocked.' }
    end

    if Config.LockLoginToOwner and not isBypassed then
        local okMatch, mismatchType, mismatchDesc = checkAccountBindingMatch(account, ids)
        if not okMatch then
            if Config.AutoBlockOnMismatch then
                autoBlockAccount(account, mismatchType, mismatchDesc, ids)
                DropPlayer(src, ('🚫 ACCOUNT AUTO-BLOCKED (%s)\n%s\nYou have been kicked for security. Contact an admin to unblock.'):format(account.username, mismatchDesc))
            else
                DropPlayer(src, ('🚫 Security Mismatch (%s): %s'):format(account.username, mismatchDesc))
            end
            return { ok = false, err = 'Security mismatch. Disconnected.' }
        end
    end

    if not verifyPassword(password, account.password_hash) then
        local lockedFor, remaining = recordFailedAttempt(limitKey, Config.MaxLoginAttempts, Config.LoginLockoutSeconds)
        EzAuth_LogEvent(account.id, account.username, lockedFor > 0 and 'login_lockout' or 'login_fail', ids, lockedFor > 0 and 'Locked out after max wrong passwords' or 'Wrong password')
        if lockedFor > 0 then
            local waitStr = formatCooldown(lockedFor)
            DropPlayer(src, ('⏳ TOO MANY FAILED ATTEMPTS\nYou are on a cooldown for %s. Please try again later.'):format(waitStr))
            return { ok = false, err = ('Too many wrong passwords. Locked for %s.'):format(waitStr) }
        end
        return { ok = false, err = ('Invalid username or password. %d attempt(s) remaining.'):format(remaining) }
    end

    clearFailedLogins(limitKey)
    syncMissingBindings(account, ids)

    if account.email_verified == 0 then
        local mailRes = sendOtpToEmail(account.id, account.email, account.username, 'verify')
        return {
            ok = false,
            needsVerify = true,
            username = account.username,
            maskedEmail = maskEmail(account.email),
            err = mailRes.ok and 'Please verify your Gmail first.' or mailRes.err,
        }
    end

    MySQL.update.await('UPDATE ez_accounts SET last_login_at = NOW() WHERE id = ?', { account.id })
    authenticatedPlayers[src] = account.id
    EzAuth_LogEvent(account.id, account.username, 'login', ids, isBypassed and 'Login (bypass enabled)' or 'Login successful')

    return { ok = true, username = account.username }
end)

lib.callback.register('ez_auth:server:requestPasswordReset', function(src, email)
    waitForDb()
    if not Config.EnableForgotPassword then
        return { ok = false, err = 'Password reset is disabled.' }
    end
    email = tostring(email or ''):lower():gsub('^%s+', ''):gsub('%s+$', '')
    if not isValidEmail(email) then
        return { ok = false, err = 'Please enter your registered @gmail.com address.' }
    end

    local ids = extractIdentifiers(src)
    local limitKey = getRateLimitKey(src, ids)
    local allowed, waitSec = checkRateLimit(limitKey)
    if not allowed then
        local waitStr = formatCooldown(waitSec)
        return { ok = false, err = ('Too many failed attempts. Try again in %s.'):format(waitStr) }
    end

    local account = MySQL.single.await('SELECT * FROM ez_accounts WHERE email = ? LIMIT 1', { email })
    if not account then
        return { ok = false, err = 'No account found with that Gmail address.' }
    end

    local isBypassed = getBypassStatus(src, ids, account)
    if not isBypassed then
        local okMatch = checkAccountBindingMatch(account, ids)
        if not okMatch then
            return { ok = false, err = 'You can only reset password from your registered PC, Discord, Rockstar & Cfx.re account.' }
        end
    end

    local mailRes = sendOtpToEmail(account.id, account.email, account.username, 'reset')
    if not mailRes.ok then
        return { ok = false, err = mailRes.err }
    end
    return {
        ok = true,
        maskedEmail = maskEmail(account.email),
        devFallback = mailRes.devFallback or false,
    }
end)

lib.callback.register('ez_auth:server:confirmPasswordReset', function(src, data)
    waitForDb()
    if type(data) ~= 'table' then return { ok = false, err = 'Invalid request.' } end

    local email = tostring(data.email or ''):lower():gsub('^%s+', ''):gsub('%s+$', '')
    local code = tostring(data.code or ''):gsub('%s+', '')
    local newPassword = tostring(data.newPassword or '')

    if #newPassword < Config.MinPasswordLength or #newPassword > Config.MaxPasswordLength then
        return { ok = false, err = ('Password must be at least %d characters.'):format(Config.MinPasswordLength) }
    end

    local ids = extractIdentifiers(src)
    local limitKey = getRateLimitKey(src, ids)
    local allowed, waitSec = checkRateLimit(limitKey)
    if not allowed then
        local waitStr = formatCooldown(waitSec)
        DropPlayer(src, ('⏳ TOO MANY FAILED ATTEMPTS\nYou are on a cooldown for %s. Please try again later.'):format(waitStr))
        return { ok = false, err = ('Too many failed attempts. Try again in %s.'):format(waitStr) }
    end

    local account = MySQL.single.await('SELECT * FROM ez_accounts WHERE email = ? LIMIT 1', { email })
    if not account then
        local lockedFor, remaining = recordFailedAttempt(limitKey, Config.MaxResetAttempts, Config.ResetLockoutSeconds)
        if lockedFor > 0 then
            local waitStr = formatCooldown(lockedFor)
            DropPlayer(src, ('⏳ TOO MANY FAILED ATTEMPTS\nYou are on a cooldown for %s. Please try again later.'):format(waitStr))
            return { ok = false, err = ('Too many failed attempts. Locked for %s.'):format(waitStr) }
        end
        return { ok = false, err = ('Invalid code or email. %d attempt(s) remaining.'):format(remaining) }
    end

    local otpRow = MySQL.single.await(
        'SELECT *, (expires_at < NOW()) AS is_expired FROM ez_auth_otps WHERE account_id = ? AND purpose = "reset" ORDER BY id DESC LIMIT 1',
        { account.id }
    )
    if not otpRow or otpRow.is_expired == 1 or otpRow.attempts >= Config.MaxOtpAttempts then
        return { ok = false, err = 'Reset code expired or invalid. Please request a new one.' }
    end

    if hashOtp(code, account.id) ~= otpRow.code_hash then
        MySQL.update.await('UPDATE ez_auth_otps SET attempts = attempts + 1 WHERE id = ?', { otpRow.id })
        local lockedFor, remaining = recordFailedAttempt(limitKey, Config.MaxResetAttempts, Config.ResetLockoutSeconds)
        EzAuth_LogEvent(account.id, account.username, lockedFor > 0 and 'reset_lockout' or 'reset_fail', ids, lockedFor > 0 and 'Locked out after max wrong reset codes' or 'Wrong reset code')
        if lockedFor > 0 then
            local waitStr = formatCooldown(lockedFor)
            DropPlayer(src, ('⏳ TOO MANY FAILED ATTEMPTS\nYou are on a cooldown for %s. Please try again later.'):format(waitStr))
            return { ok = false, err = ('Too many wrong reset codes. Locked for %s.'):format(waitStr) }
        end
        return { ok = false, err = ('Invalid reset code. %d attempt(s) remaining.'):format(remaining) }
    end

    clearFailedLogins(limitKey)
    local pwHash = hashPassword(newPassword)
    MySQL.query.await('DELETE FROM ez_auth_otps WHERE account_id = ? AND purpose = "reset"', { account.id })
    MySQL.update.await('UPDATE ez_accounts SET password_hash = ? WHERE id = ?', { pwHash, account.id })

    EzAuth_LogEvent(account.id, account.username, 'password_reset', extractIdentifiers(src), 'Password reset via Gmail OTP')
    return { ok = true }
end)

-- ========================
-- Public Exports
-- ========================

exports('isAuthenticated', function(src)
    return authenticatedPlayers[src] ~= nil
end)

exports('getAccount', function(src)
    local id = authenticatedPlayers[src]
    if not id or id < 1 then return nil end
    return MySQL.single.await('SELECT id, username, email, discord_id, license2, fivem_id, email_verified, bypass_lock, is_blocked FROM ez_accounts WHERE id = ? LIMIT 1', { id })
end)

exports('reloadBypassCache', EzAuth_ReloadBypassCache)

MySQL.ready(function()
    initDatabase()
    EzAuth_ReloadBypassCache()
    dbReady = true
    print('^2[ez_auth]^7 Database initialized and bypass cache loaded.')
end)
