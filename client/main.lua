local authCam = nil
local authActive = false

local function stopAuthCam()
    if authCam and DoesCamExist(authCam) then
        SetCamActive(authCam, false)
        DestroyCam(authCam, true)
    end
    RenderScriptCams(false, false, 0, true, true)
    authCam = nil
    SetTimecycleModifier('default')
    SetTimecycleModifierStrength(0.0)
end

local function startAuthCam()
    local views = Config.CameraViews
    if not views or #views == 0 then return end
    local view = views[math.random(1, #views)]

    authCam = CreateCamWithParams(
        'DEFAULT_SCRIPTED_CAMERA',
        view.coords.x, view.coords.y, view.coords.z,
        0.0, 0.0, 0.0,
        view.fov or 48.0,
        false, 0
    )
    PointCamAtCoord(authCam, view.lookAt.x, view.lookAt.y, view.lookAt.z)
    SetCamActive(authCam, true)
    RenderScriptCams(true, false, 0, true, true)

    -- Soft cinematic blur behind the 3D glass card
    SetTimecycleModifier('hud_def_blur')
    SetTimecycleModifierStrength(0.45)

    -- Smooth subtle 3D orbit drift while auth UI is active
    CreateThread(function()
        local base = view.coords
        local look = view.lookAt
        local t = 0.0
        while authActive and authCam and DoesCamExist(authCam) do
            t = t + 0.0025
            local ox = math.sin(t) * 28.0
            local oy = math.cos(t * 0.7) * 22.0
            local oz = math.sin(t * 0.5) * 6.0
            SetCamCoord(authCam, base.x + ox, base.y + oy, base.z + oz)
            PointCamAtCoord(authCam, look.x, look.y, look.z)
            Wait(16)
        end
    end)
end

local function triggerMulticharacter()
    local mc = (Config.Multicharacter or 'auto'):lower()

    if mc == 'custom' and Config.CustomMulticharEvent and Config.CustomMulticharEvent ~= '' then
        if Config.CustomMulticharIsServer then
            TriggerServerEvent(Config.CustomMulticharEvent)
        else
            TriggerEvent(Config.CustomMulticharEvent)
        end
        return
    end

    if mc == 'none' then
        local ped = PlayerPedId()
        FreezeEntityPosition(ped, false)
        SetEntityVisible(ped, true, false)
        return
    end

    if mc == 'qbox' or (mc == 'auto' and GetResourceState('qbx_core') == 'started') then
        TriggerEvent('qbx_core:client:openMultichar')
        return
    end

    if mc == 'qb-multicharacter' or (mc == 'auto' and GetResourceState('qb-multicharacter') == 'started') then
        TriggerEvent('qb-multicharacter:client:chooseChar')
        return
    end

    if mc == 'esx_multicharacter' or (mc == 'auto' and GetResourceState('esx_multicharacter') == 'started') then
        TriggerEvent('esx_multicharacter:SetupCharacters')
        return
    end

    if mc == 'qs-multicharacter' or (mc == 'auto' and GetResourceState('qs-multicharacter') == 'started') then
        TriggerEvent('qs-multicharacter:client:chooseChar')
        return
    end

    -- Fallback for standalone / unknown multicharacter
    if Config.CustomMulticharEvent and Config.CustomMulticharEvent ~= '' then
        if Config.CustomMulticharIsServer then
            TriggerServerEvent(Config.CustomMulticharEvent)
        else
            TriggerEvent(Config.CustomMulticharEvent)
        end
        return
    end

    local ped = PlayerPedId()
    FreezeEntityPosition(ped, false)
    SetEntityVisible(ped, true, false)
end

local function closeAuthAndOpenMultichar()
    authActive = false
    SetNuiFocus(false, false)
    SendNUIMessage({ action = 'close' })
    stopAuthCam()
    local ped = PlayerPedId()
    SetEntityVisible(ped, true, false)
    DisplayRadar(true)
    Wait(250)
    triggerMulticharacter()
end

local function openAuthUI()
    if authActive then return end
    authActive = true

    DoScreenFadeOut(250)
    Wait(300)

    local ped = PlayerPedId()
    FreezeEntityPosition(ped, true)
    SetEntityVisible(ped, false, false)
    DisplayRadar(false)

    NetworkStartSoloTutorialSession()
    local tries = 0
    while not NetworkIsInTutorialSession() and tries < 50 do
        Wait(50)
        tries = tries + 1
    end

    local state = lib.callback.await('ez_auth:server:getAuthState', false)
    if state and state.mode == 'bypass' then
        ShutdownLoadingScreen()
        ShutdownLoadingScreenNui()
        SetEntityVisible(ped, true, false)
        DoScreenFadeIn(400)
        closeAuthAndOpenMultichar()
        return
    end

    startAuthCam()
    ShutdownLoadingScreen()
    ShutdownLoadingScreenNui()
    DoScreenFadeIn(600)

    SetNuiFocus(true, true)
    SendNUIMessage({
        action = 'open',
        state = state or { mode = 'register', serverName = Config.ServerName, serverSubtitle = Config.ServerSubtitle },
    })

    -- Disable game controls while auth UI is open
    CreateThread(function()
        while authActive do
            DisableAllControlActions(0)
            Wait(0)
        end
    end)
end

RegisterNetEvent('ez_auth:client:openAuth', function()
    openAuthUI()
end)

-- Auto-open on session start for ESX / QBCore / Standalone servers
-- (If qbx_core triggers ez_auth:client:openAuth first, authActive prevents duplicate opening.)
CreateThread(function()
    if not Config.AutoOpenOnSessionStart then return end
    while not NetworkIsSessionStarted() do
        Wait(100)
    end
    Wait(600)
    if not authActive and GetResourceState('qbx_core') ~= 'started' then
        openAuthUI()
    end
end)

-- ========================
-- NUI Callbacks
-- ========================

RegisterNUICallback('register', function(data, cb)
    local res = lib.callback.await('ez_auth:server:register', false, data)
    cb(res or { ok = false, err = 'Server error. Please try again.' })
end)

RegisterNUICallback('verify', function(data, cb)
    local code = data and data.code or ''
    local res = lib.callback.await('ez_auth:server:verifyEmail', false, code)
    cb(res or { ok = false, err = 'Server error. Please try again.' })
    if res and res.ok then
        SetTimeout(650, function()
            closeAuthAndOpenMultichar()
        end)
    end
end)

RegisterNUICallback('resendOtp', function(_, cb)
    local res = lib.callback.await('ez_auth:server:resendOtp', false)
    cb(res or { ok = false, err = 'Could not resend code.' })
end)

RegisterNUICallback('changeEmail', function(data, cb)
    local email = data and data.email or ''
    local res = lib.callback.await('ez_auth:server:changeEmail', false, email)
    cb(res or { ok = false, err = 'Could not update email.' })
end)

RegisterNUICallback('login', function(data, cb)
    local res = lib.callback.await('ez_auth:server:login', false, data)
    cb(res or { ok = false, err = 'Server error. Please try again.' })
    if res and res.ok then
        SetTimeout(650, function()
            closeAuthAndOpenMultichar()
        end)
    end
end)

RegisterNUICallback('requestReset', function(data, cb)
    local email = data and data.email or ''
    local res = lib.callback.await('ez_auth:server:requestPasswordReset', false, email)
    cb(res or { ok = false, err = 'Could not send reset code.' })
end)

RegisterNUICallback('confirmReset', function(data, cb)
    local res = lib.callback.await('ez_auth:server:confirmPasswordReset', false, data)
    cb(res or { ok = false, err = 'Could not reset password.' })
end)
