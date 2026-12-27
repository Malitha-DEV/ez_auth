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

CREATE TABLE IF NOT EXISTS `ez_auth_bypass` (
    `discord_id` VARCHAR(40) NOT NULL,
    `label` VARCHAR(80) NULL,
    `skip_auth_screen` TINYINT(1) NOT NULL DEFAULT 0,
    `added_by` VARCHAR(80) NULL,
    `created_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (`discord_id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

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
