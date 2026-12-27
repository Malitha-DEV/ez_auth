-- Admin callbacks & commands for /authadmin

local function ensureAdmin(src)
    if not EzAuth_IsAdmin(src) then
        return false
    end
    return true
end

lib.callback.register('ez_auth:admin:getSummary', function(src)
    if not ensureAdmin(src) then return nil end
    local blockedCount = MySQL.scalar.await('SELECT COUNT(*) FROM ez_accounts WHERE is_blocked = 1') or 0
    local totalCount = MySQL.scalar.await('SELECT COUNT(*) FROM ez_accounts') or 0
    local bypassCount = MySQL.scalar.await('SELECT COUNT(*) FROM ez_auth_bypass') or 0
    return {
        blocked = blockedCount,
        total = totalCount,
        bypass = bypassCount,
    }
end)

lib.callback.register('ez_auth:admin:getBlockedAccounts', function(src)
    if not ensureAdmin(src) then return {} end
    return MySQL.query.await(
        'SELECT id, username, email, discord_id, license2, fivem_id, blocked_reason, blocked_by, DATE_FORMAT(blocked_at, "%Y-%m-%d %H:%i") AS blocked_at_fmt FROM ez_accounts WHERE is_blocked = 1 ORDER BY blocked_at DESC LIMIT 100'
    ) or {}
end)

lib.callback.register('ez_auth:admin:searchAccounts', function(src, query)
    if not ensureAdmin(src) then return {} end
    query = tostring(query or ''):gsub('^%s+', ''):gsub('%s+$', '')
    if query == '' then
        return MySQL.query.await(
            'SELECT id, username, email, discord_id, license2, fivem_id, email_verified, bypass_lock, is_blocked, blocked_reason, blocked_by, DATE_FORMAT(last_login_at, "%Y-%m-%d %H:%i") AS last_login_fmt FROM ez_accounts ORDER BY id DESC LIMIT 50'
        ) or {}
    end
    local like = '%' .. query .. '%'
    return MySQL.query.await(
        'SELECT id, username, email, discord_id, license2, fivem_id, email_verified, bypass_lock, is_blocked, blocked_reason, blocked_by, DATE_FORMAT(last_login_at, "%Y-%m-%d %H:%i") AS last_login_fmt FROM ez_accounts WHERE username LIKE ? OR email LIKE ? OR discord_id LIKE ? OR fivem_id LIKE ? OR license2 LIKE ? ORDER BY id DESC LIMIT 50',
        { like, like, like, like, like }
    ) or {}
end)

lib.callback.register('ez_auth:admin:accountAction', function(src, accountId, action, extra)
    if not ensureAdmin(src) then return { ok = false, err = 'No permission.' } end
    accountId = tonumber(accountId)
    if not accountId then return { ok = false, err = 'Invalid account ID.' } end

    local acc = MySQL.single.await('SELECT * FROM ez_accounts WHERE id = ? LIMIT 1', { accountId })
    if not acc then return { ok = false, err = 'Account not found.' } end

    local adminName = src == 0 and 'Console' or (GetPlayerName(src) or ('Admin#' .. src))

    if action == 'unblock' then
        MySQL.update.await('UPDATE ez_accounts SET is_blocked = 0, blocked_reason = NULL, blocked_at = NULL, blocked_by = NULL WHERE id = ?', { accountId })
        EzAuth_LogEvent(accountId, acc.username, 'admin_unblock', { discord = acc.discord_id, license2 = acc.license2, fivem = acc.fivem_id }, 'Unblocked by ' .. adminName)
        return { ok = true, msg = ('Unblocked "%s".'):format(acc.username) }

    elseif action == 'unblock_reset_all' then
        MySQL.update.await(
            'UPDATE ez_accounts SET is_blocked = 0, blocked_reason = NULL, blocked_at = NULL, blocked_by = NULL, discord_id = NULL, license2 = NULL, license = NULL, fivem_id = NULL, hw_tokens = "[]" WHERE id = ?',
            { accountId }
        )
        EzAuth_LogEvent(accountId, acc.username, 'admin_reset_bindings', {}, 'Unblocked & all bindings reset by ' .. adminName)
        return { ok = true, msg = ('Unblocked "%s" and reset ALL bindings.'):format(acc.username) }

    elseif action == 'block' then
        local reason = tostring(extra or 'Manually blocked by admin'):sub(1, 200)
        MySQL.update.await('UPDATE ez_accounts SET is_blocked = 1, blocked_reason = ?, blocked_at = NOW(), blocked_by = ? WHERE id = ?', { reason, adminName, accountId })
        EzAuth_LogEvent(accountId, acc.username, 'admin_block', { discord = acc.discord_id, license2 = acc.license2, fivem = acc.fivem_id }, reason .. ' (by ' .. adminName .. ')')
        return { ok = true, msg = ('Blocked "%s".'):format(acc.username) }

    elseif action == 'toggle_bypass' then
        local newVal = acc.bypass_lock == 1 and 0 or 1
        MySQL.update.await('UPDATE ez_accounts SET bypass_lock = ? WHERE id = ?', { newVal, accountId })
        EzAuth_LogEvent(accountId, acc.username, 'admin_bypass_toggle', { discord = acc.discord_id }, ('Bypass set to %d by %s'):format(newVal, adminName))
        return { ok = true, msg = ('Bypass lock for "%s" set to %s.'):format(acc.username, newVal == 1 and 'ON' or 'OFF') }

    elseif action == 'reset_pc' then
        MySQL.update.await('UPDATE ez_accounts SET hw_tokens = "[]" WHERE id = ?', { accountId })
        EzAuth_LogEvent(accountId, acc.username, 'admin_reset_bindings', { discord = acc.discord_id }, 'PC hardware tokens reset by ' .. adminName)
        return { ok = true, msg = ('Reset PC binding for "%s".'):format(acc.username) }

    elseif action == 'reset_discord' then
        MySQL.update.await('UPDATE ez_accounts SET discord_id = NULL WHERE id = ?', { accountId })
        EzAuth_LogEvent(accountId, acc.username, 'admin_reset_bindings', {}, 'Discord ID reset by ' .. adminName)
        return { ok = true, msg = ('Reset Discord binding for "%s".'):format(acc.username) }

    elseif action == 'reset_rockstar' then
        MySQL.update.await('UPDATE ez_accounts SET license2 = NULL, license = NULL WHERE id = ?', { accountId })
        EzAuth_LogEvent(accountId, acc.username, 'admin_reset_bindings', { discord = acc.discord_id }, 'Rockstar license reset by ' .. adminName)
        return { ok = true, msg = ('Reset Rockstar binding for "%s".'):format(acc.username) }

    elseif action == 'reset_cfx' then
        MySQL.update.await('UPDATE ez_accounts SET fivem_id = NULL WHERE id = ?', { accountId })
        EzAuth_LogEvent(accountId, acc.username, 'admin_reset_bindings', { discord = acc.discord_id }, 'Cfx.re ID reset by ' .. adminName)
        return { ok = true, msg = ('Reset Cfx.re binding for "%s".'):format(acc.username) }

    elseif action == 'force_verify' then
        MySQL.update.await('UPDATE ez_accounts SET email_verified = 1, verified_at = NOW() WHERE id = ?', { accountId })
        EzAuth_LogEvent(accountId, acc.username, 'admin_force_verify', { discord = acc.discord_id }, 'Email force-verified by ' .. adminName)
        return { ok = true, msg = ('Marked "%s" Gmail as verified.'):format(acc.username) }

    elseif action == 'delete' then
        MySQL.query.await('DELETE FROM ez_accounts WHERE id = ?', { accountId })
        EzAuth_LogEvent(nil, acc.username, 'admin_delete', { discord = acc.discord_id }, 'Account deleted by ' .. adminName)
        return { ok = true, msg = ('Deleted account "%s".'):format(acc.username) }
    end

    return { ok = false, err = 'Unknown action.' }
end)

lib.callback.register('ez_auth:admin:getBypassList', function(src)
    if not ensureAdmin(src) then return {} end
    return MySQL.query.await(
        'SELECT discord_id, label, skip_auth_screen, added_by, DATE_FORMAT(created_at, "%Y-%m-%d %H:%i") AS created_fmt FROM ez_auth_bypass ORDER BY created_at DESC'
    ) or {}
end)

lib.callback.register('ez_auth:admin:addBypass', function(src, discordId, label, skipAuth)
    if not ensureAdmin(src) then return { ok = false, err = 'No permission.' } end
    discordId = tostring(discordId or ''):gsub('^discord:', ''):gsub('%s+', '')
    if not discordId:match('^%d+$') then
        return { ok = false, err = 'Discord ID must be numbers only.' }
    end
    label = tostring(label or 'Special Player'):sub(1, 75)
    local skip = skipAuth and 1 or 0
    local adminName = src == 0 and 'Console' or (GetPlayerName(src) or ('Admin#' .. src))

    MySQL.query.await(
        'INSERT INTO ez_auth_bypass (discord_id, label, skip_auth_screen, added_by) VALUES (?, ?, ?, ?) ON DUPLICATE KEY UPDATE label = VALUES(label), skip_auth_screen = VALUES(skip_auth_screen), added_by = VALUES(added_by)',
        { discordId, label, skip, adminName }
    )
    EzAuth_ReloadBypassCache()
    EzAuth_LogEvent(nil, label, 'admin_bypass_add', { discord = discordId }, ('Added bypass (skipAuth=%d) by %s'):format(skip, adminName))
    return { ok = true, msg = ('Added Discord ID %s (%s) to bypass list.'):format(discordId, label) }
end)

lib.callback.register('ez_auth:admin:removeBypass', function(src, discordId)
    if not ensureAdmin(src) then return { ok = false, err = 'No permission.' } end
    discordId = tostring(discordId or ''):gsub('^discord:', ''):gsub('%s+', '')
    MySQL.query.await('DELETE FROM ez_auth_bypass WHERE discord_id = ?', { discordId })
    EzAuth_ReloadBypassCache()
    local adminName = src == 0 and 'Console' or (GetPlayerName(src) or ('Admin#' .. src))
    EzAuth_LogEvent(nil, nil, 'admin_bypass_remove', { discord = discordId }, 'Removed bypass by ' .. adminName)
    return { ok = true, msg = ('Removed Discord ID %s from bypass list.'):format(discordId) }
end)

lib.callback.register('ez_auth:admin:getLogs', function(src)
    if not ensureAdmin(src) then return {} end
    return MySQL.query.await(
        'SELECT id, username, event_type, discord_id, details, DATE_FORMAT(created_at, "%Y-%m-%d %H:%i:%s") AS created_fmt FROM ez_auth_logs ORDER BY id DESC LIMIT 40'
    ) or {}
end)

-- /authadmin command
RegisterCommand(Config.AdminCommand, function(src)
    if src == 0 then
        print('^3[ez_auth]^7 Use /authadmin in-game or use: resetauth <username>')
        return
    end
    if not ensureAdmin(src) then
        TriggerClientEvent('ox_lib:notify', src, { title = 'EZ Auth', description = 'No permission.', type = 'error' })
        return
    end
    TriggerClientEvent('ez_auth:client:openAdminMenu', src)
end, false)

-- Quick console/admin command: /resetauth <username>
RegisterCommand('resetauth', function(src, args)
    if not ensureAdmin(src) then return end
    local username = args[1]
    if not username then
        local msg = 'Usage: resetauth <username>'
        if src == 0 then print(msg) else TriggerClientEvent('ox_lib:notify', src, { description = msg, type = 'inform' }) end
        return
    end
    local acc = MySQL.single.await('SELECT id, username FROM ez_accounts WHERE username = ? LIMIT 1', { username })
    if not acc then
        local msg = ('Account "%s" not found.'):format(username)
        if src == 0 then print(msg) else TriggerClientEvent('ox_lib:notify', src, { description = msg, type = 'error' }) end
        return
    end
    MySQL.update.await(
        'UPDATE ez_accounts SET is_blocked = 0, blocked_reason = NULL, blocked_at = NULL, blocked_by = NULL, discord_id = NULL, license2 = NULL, license = NULL, fivem_id = NULL, hw_tokens = "[]" WHERE id = ?',
        { acc.id }
    )
    local adminName = src == 0 and 'Console' or (GetPlayerName(src) or ('Admin#' .. src))
    EzAuth_LogEvent(acc.id, acc.username, 'admin_reset_bindings', {}, 'Unblocked & reset all via /resetauth by ' .. adminName)
    local okMsg = ('Unblocked "%s" and reset all bindings.'):format(acc.username)
    if src == 0 then print('^2[ez_auth]^7 ' .. okMsg) else TriggerClientEvent('ox_lib:notify', src, { description = okMsg, type = 'success' }) end
end, false)
