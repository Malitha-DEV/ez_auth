Config = {}

-- Server branding shown in the 3D UI and verification emails
Config.ServerName = 'QBOX ROLEPLAY'
Config.ServerSubtitle = 'IDENTITY & SECURITY PORTAL'

-- Framework & Multicharacter compatibility
-- Framework: 'auto' | 'qbox' | 'qbcore' | 'esx' | 'standalone'
Config.Framework = 'auto'
-- Multicharacter: 'auto' | 'qbox' | 'qb-multicharacter' | 'esx_multicharacter' | 'qs-multicharacter' | 'custom' | 'none'
Config.Multicharacter = 'auto'
-- Used when Config.Multicharacter = 'custom' (or when triggering a custom/paid multicharacter)
Config.CustomMulticharEvent = ''
Config.CustomMulticharIsServer = false
-- Set true if you drop ez_auth into a server WITHOUT editing your multicharacter script
Config.AutoOpenOnSessionStart = true

-- Email rules
Config.AllowedEmailDomains = {
    ['gmail.com'] = true,
}

-- Strict 1-to-1 identity binding
Config.RequireDiscord = true
Config.RequireCfx = true -- Requires fivem: Cfx.re identifier to enforce 1 Cfx.re = 1 account
Config.EnforceOnePC = true
Config.EnforceOneDiscord = true
Config.EnforceOneRockstar = true
Config.EnforceOneCfx = true
Config.MinTokenMatches = 2 -- Minimum matching hardware tokens to consider it the same PC
Config.LockLoginToOwner = true -- Only the bound owner can log in to their account

-- Auto-block & kick when another PC / Discord / Rockstar / Cfx.re account is detected
Config.AutoBlockOnMismatch = true

-- Admin & special player bypass
Config.BypassAdmins = true -- Admins with ACE `command.authadmin` or `group.admin` bypass the lock checks
Config.BypassSkipAuthScreen = false -- false = bypassed players still login normally; true = skip auth screen straight to multicharacter
Config.BypassDiscordIds = {
    -- Put numeric Discord IDs (without 'discord:' prefix)
    ['939973939998916618'] = true, -- Ezio_Fk1 (Owner)
}

-- Admin menu settings
Config.AdminCommand = 'authadmin'
Config.AdminAce = 'command.authadmin'

-- Username & Password rules
Config.MinUsernameLength = 3
Config.MaxUsernameLength = 24
Config.MinPasswordLength = 6
Config.MaxPasswordLength = 72

-- OTP verification settings
Config.OtpLength = 6
Config.OtpExpirySeconds = 600 -- 10 minutes
Config.OtpResendCooldownSeconds = 60 -- 1 minute
Config.MaxOtpAttempts = 5

-- Login & Password Reset rate limit / brute-force protection
Config.MaxLoginAttempts = 5
Config.LoginLockoutSeconds = 1800 -- 30 minutes
Config.MaxResetAttempts = 5
Config.ResetLockoutSeconds = 1800 -- 30 minutes

-- Forgot Password feature on Login screen
Config.EnableForgotPassword = true

-- Development fallback: ONLY when true and SMTP convars are not configured,
-- prints the generated 6-digit OTP code in the server console for local testing.
-- Set to false in production!
Config.DevConsoleOtpFallback = false

-- Cinematic 3D camera backdrop behind the login UI
Config.CameraViews = {
    {
        coords = vec3(-1037.6, -2738.3, 140.0),
        lookAt = vec3(-200.0, -900.0, 80.0),
        fov = 48.0,
    },
    {
        coords = vec3(742.5, 1196.2, 348.5),
        lookAt = vec3(-75.0, -818.0, 120.0),
        fov = 45.0,
    },
    {
        coords = vec3(-1814.5, -1208.0, 58.0),
        lookAt = vec3(-1080.0, -1350.0, 22.0),
        fov = 46.0,
    },
    {
        coords = vec3(234.0, -764.0, 130.0),
        lookAt = vec3(-400.0, -900.0, 60.0),
        fov = 50.0,
    },
}
