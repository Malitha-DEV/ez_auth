local function notify(msg, ntype)
    lib.notify({
        title = 'EZ Auth Admin',
        description = msg,
        type = ntype or 'inform',
        duration = 5000,
    })
end

local function doAccountAction(accountId, action, extra, refreshFn)
    local res = lib.callback.await('ez_auth:admin:accountAction', false, accountId, action, extra)
    if res and res.ok then
        notify(res.msg, 'success')
    else
        notify(res and res.err or 'Action failed.', 'error')
    end
    if refreshFn then refreshFn() end
end

local function openAccountDetail(acc, backMenu)
    local options = {
        {
            title = acc.is_blocked == 1 and 'STATUS: BLOCKED' or 'STATUS: ACTIVE',
            description = ('Gmail: %s (%s)\nDiscord: %s\nCfx.re: %s\nRockstar: %s'):format(
                acc.email or 'n/a',
                acc.email_verified == 1 and 'Verified' or 'Unverified',
                acc.discord_id or 'Unbound',
                acc.fivem_id or 'Unbound',
                acc.license2 or 'Unbound'
            ),
            icon = acc.is_blocked == 1 and 'ban' or 'circle-check',
            iconColor = acc.is_blocked == 1 and '#ef4444' or '#22c55e',
        },
    }

    if acc.is_blocked == 1 then
        options[#options + 1] = {
            title = 'Unblock Account',
            description = ('Blocked by: %s\nReason: %s'):format(acc.blocked_by or 'System', acc.blocked_reason or 'n/a'),
            icon = 'unlock',
            iconColor = '#22c55e',
            onSelect = function()
                doAccountAction(acc.id, 'unblock', nil, openAdminRoot)
            end,
        }
        options[#options + 1] = {
            title = 'Unblock & Reset ALL Bindings',
            description = 'Unblocks and clears PC, Discord, Rockstar & Cfx.re bindings so player can re-bind on next join.',
            icon = 'rotate',
            iconColor = '#38bdf8',
            onSelect = function()
                doAccountAction(acc.id, 'unblock_reset_all', nil, openAdminRoot)
            end,
        }
    else
        options[#options + 1] = {
            title = 'Block Account',
            description = 'Manually block this account with a custom reason.',
            icon = 'ban',
            iconColor = '#ef4444',
            onSelect = function()
                local input = lib.inputDialog('Block Account: ' .. acc.username, {
                    { type = 'input', label = 'Reason', placeholder = 'Suspicious activity / account sharing', required = true },
                })
                if input and input[1] then
                    doAccountAction(acc.id, 'block', input[1], openAdminRoot)
                end
            end,
        }
    end

    options[#options + 1] = {
        title = acc.bypass_lock == 1 and 'Disable Bypass Lock' or 'Enable Bypass Lock (Special Player)',
        description = acc.bypass_lock == 1 and 'Currently exempt from PC/Discord/Rockstar/Cfx.re auto-block.' or 'Allow this account to bypass strict PC/Discord/Rockstar/Cfx.re checks.',
        icon = 'shield-halved',
        iconColor = '#a855f7',
        onSelect = function()
            doAccountAction(acc.id, 'toggle_bypass', nil, openAdminRoot)
        end,
    }

    options[#options + 1] = {
        title = 'Reset PC Hardware Binding',
        icon = 'computer',
        onSelect = function() doAccountAction(acc.id, 'reset_pc', nil, openAdminRoot) end,
    }
    options[#options + 1] = {
        title = 'Reset Discord Binding',
        icon = 'discord',
        onSelect = function() doAccountAction(acc.id, 'reset_discord', nil, openAdminRoot) end,
    }
    options[#options + 1] = {
        title = 'Reset Rockstar License Binding',
        icon = 'key',
        onSelect = function() doAccountAction(acc.id, 'reset_rockstar', nil, openAdminRoot) end,
    }
    options[#options + 1] = {
        title = 'Reset Cfx.re / FiveM Binding',
        icon = 'id-badge',
        onSelect = function() doAccountAction(acc.id, 'reset_cfx', nil, openAdminRoot) end,
    }

    if acc.email_verified == 0 then
        options[#options + 1] = {
            title = 'Force Verify Gmail',
            description = 'Marks Gmail verified without OTP.',
            icon = 'envelope-circle-check',
            iconColor = '#22c55e',
            onSelect = function() doAccountAction(acc.id, 'force_verify', nil, openAdminRoot) end,
        }
    end

    options[#options + 1] = {
        title = 'Delete Account',
        description = 'Permanently delete this account record.',
        icon = 'trash',
        iconColor = '#ef4444',
        onSelect = function()
            local confirm = lib.alertDialog({
                header = 'Delete Account?',
                content = ('Are you sure you want to permanently delete **%s**?'):format(acc.username),
                centered = true,
                cancel = true,
            })
            if confirm == 'confirm' then
                doAccountAction(acc.id, 'delete', nil, openAdminRoot)
            end
        end,
    }

    lib.registerContext({
        id = 'ez_auth_admin_account_detail',
        title = 'Manage: ' .. acc.username,
        menu = backMenu or 'ez_auth_admin_root',
        options = options,
    })
    lib.showContext('ez_auth_admin_account_detail')
end

local function openBlockedMenu()
    local rows = lib.callback.await('ez_auth:admin:getBlockedAccounts', false) or {}
    local options = {}

    if #rows == 0 then
        options[1] = {
            title = 'No Blocked Accounts',
            description = 'All player accounts are currently active.',
            icon = 'circle-check',
            iconColor = '#22c55e',
        }
    else
        for i = 1, #rows do
            local acc = rows[i]
            options[#options + 1] = {
                title = ('%s (%s)'):format(acc.username, acc.blocked_by or 'BLOCKED'),
                description = ('Reason: %s\nDiscord: %s | At: %s'):format(
                    acc.blocked_reason or 'n/a',
                    acc.discord_id or 'none',
                    acc.blocked_at_fmt or 'n/a'
                ),
                icon = 'ban',
                iconColor = '#ef4444',
                onSelect = function()
                    acc.is_blocked = 1
                    openAccountDetail(acc, 'ez_auth_admin_blocked')
                end,
            }
        end
    end

    lib.registerContext({
        id = 'ez_auth_admin_blocked',
        title = ('Blocked Accounts (%d)'):format(#rows),
        menu = 'ez_auth_admin_root',
        options = options,
    })
    lib.showContext('ez_auth_admin_blocked')
end

local function openAccountsSearch(query)
    local rows = lib.callback.await('ez_auth:admin:searchAccounts', false, query or '') or {}
    local options = {
        {
            title = 'Search Account',
            description = 'Filter by username, Gmail, Discord, Cfx.re or Rockstar license',
            icon = 'magnifying-glass',
            onSelect = function()
                local input = lib.inputDialog('Search Accounts', {
                    { type = 'input', label = 'Query', placeholder = 'username / gmail / discord id' },
                })
                openAccountsSearch(input and input[1] or '')
            end,
        },
    }

    for i = 1, #rows do
        local acc = rows[i]
        local status = acc.is_blocked == 1 and 'BLOCKED' or (acc.bypass_lock == 1 and 'BYPASS' or (acc.email_verified == 1 and 'ACTIVE' or 'UNVERIFIED'))
        options[#options + 1] = {
            title = ('%s  [%s]'):format(acc.username, status),
            description = ('%s | Discord: %s'):format(acc.email or 'n/a', acc.discord_id or 'none'),
            icon = acc.is_blocked == 1 and 'ban' or (acc.bypass_lock == 1 and 'shield-halved' or 'user'),
            iconColor = acc.is_blocked == 1 and '#ef4444' or (acc.bypass_lock == 1 and '#a855f7' or '#38bdf8'),
            onSelect = function()
                openAccountDetail(acc, 'ez_auth_admin_accounts')
            end,
        }
    end

    lib.registerContext({
        id = 'ez_auth_admin_accounts',
        title = 'Manage Accounts',
        menu = 'ez_auth_admin_root',
        options = options,
    })
    lib.showContext('ez_auth_admin_accounts')
end

local function openBypassMenu()
    local rows = lib.callback.await('ez_auth:admin:getBypassList', false) or {}
    local options = {
        {
            title = 'Add Special Player Bypass (Discord ID)',
            description = 'Allow a Discord ID to bypass PC/Discord/Rockstar/Cfx.re blocks.',
            icon = 'user-plus',
            iconColor = '#22c55e',
            onSelect = function()
                local input = lib.inputDialog('Add Bypass Discord ID', {
                    { type = 'input', label = 'Discord ID (numbers only)', placeholder = '939973939998916618', required = true },
                    { type = 'input', label = 'Label / Name', placeholder = 'VIP / Staff Name', required = true },
                    { type = 'checkbox', label = 'Also skip login screen completely?', checked = false },
                })
                if input and input[1] then
                    local res = lib.callback.await('ez_auth:admin:addBypass', false, input[1], input[2], input[3])
                    notify(res and (res.msg or res.err) or 'Done.', res and res.ok and 'success' or 'error')
                    openBypassMenu()
                end
            end,
        },
    }

    for i = 1, #rows do
        local b = rows[i]
        options[#options + 1] = {
            title = ('%s (%s)'):format(b.label or 'Special Player', b.discord_id),
            description = ('Skip Auth Screen: %s | Added by: %s'):format(b.skip_auth_screen == 1 and 'YES' or 'NO', b.added_by or 'n/a'),
            icon = 'shield-halved',
            iconColor = '#a855f7',
            onSelect = function()
                local confirm = lib.alertDialog({
                    header = 'Remove Bypass?',
                    content = ('Remove Discord ID **%s** (%s) from bypass list?'):format(b.discord_id, b.label or ''),
                    centered = true,
                    cancel = true,
                })
                if confirm == 'confirm' then
                    local res = lib.callback.await('ez_auth:admin:removeBypass', false, b.discord_id)
                    notify(res and (res.msg or res.err) or 'Removed.', res and res.ok and 'success' or 'error')
                    openBypassMenu()
                end
            end,
        }
    end

    lib.registerContext({
        id = 'ez_auth_admin_bypass',
        title = ('Bypass List (%d)'):format(#rows),
        menu = 'ez_auth_admin_root',
        options = options,
    })
    lib.showContext('ez_auth_admin_bypass')
end

local function openLogsMenu()
    local rows = lib.callback.await('ez_auth:admin:getLogs', false) or {}
    local options = {}
    if #rows == 0 then
        options[1] = { title = 'No logs yet', icon = 'clock' }
    else
        for i = 1, #rows do
            local l = rows[i]
            local isBlock = l.event_type:find('block') ~= nil
            options[#options + 1] = {
                title = ('[%s] %s'):format(l.event_type:upper(), l.username or l.discord_id or 'Unknown'),
                description = ('%s\n%s'):format(l.details or '', l.created_fmt or ''),
                icon = isBlock and 'triangle-exclamation' or 'clock-rotate-left',
                iconColor = isBlock and '#ef4444' or '#94a3b8',
            }
        end
    end

    lib.registerContext({
        id = 'ez_auth_admin_logs',
        title = 'Security Logs (Latest 40)',
        menu = 'ez_auth_admin_root',
        options = options,
    })
    lib.showContext('ez_auth_admin_logs')
end

function openAdminRoot()
    local summary = lib.callback.await('ez_auth:admin:getSummary', false)
    if not summary then
        notify('You do not have permission to open this menu.', 'error')
        return
    end

    lib.registerContext({
        id = 'ez_auth_admin_root',
        title = 'EZ Auth — Admin Panel',
        options = {
            {
                title = ('Blocked Accounts (%d)'):format(summary.blocked or 0),
                description = 'View auto-blocked & manually blocked accounts, unblock or reset bindings.',
                icon = 'ban',
                iconColor = (summary.blocked or 0) > 0 and '#ef4444' or '#22c55e',
                onSelect = openBlockedMenu,
            },
            {
                title = ('Manage All Accounts (%d)'):format(summary.total or 0),
                description = 'Search accounts, block/unblock, toggle bypass, reset PC/Discord/Rockstar/Cfx.re.',
                icon = 'users-gear',
                iconColor = '#38bdf8',
                onSelect = function() openAccountsSearch('') end,
            },
            {
                title = ('Bypass List — Special Players (%d)'):format(summary.bypass or 0),
                description = 'Add or remove Discord IDs allowed to bypass strict binding checks.',
                icon = 'shield-halved',
                iconColor = '#a855f7',
                onSelect = openBypassMenu,
            },
            {
                title = 'Security Logs',
                description = 'Inspect recent auto-blocks, failed logins, verifications & admin actions.',
                icon = 'clipboard-list',
                iconColor = '#f59e0b',
                onSelect = openLogsMenu,
            },
        },
    })
    lib.showContext('ez_auth_admin_root')
end

RegisterNetEvent('ez_auth:client:openAdminMenu', function()
    openAdminRoot()
end)
