CREATE TABLE IF NOT EXISTS `amc_prescriptions` (
    `id` varchar(64) NOT NULL,
    `doctor_identifier` varchar(64) NOT NULL,
    `doctor_name` varchar(100) NOT NULL,
    `doctor_source` int unsigned NOT NULL DEFAULT 0,
    `patient_identifier` varchar(64) NOT NULL,
    `patient_name` varchar(100) NOT NULL,
    `patient_source` int unsigned NOT NULL DEFAULT 0,
    `medicine` varchar(64) NOT NULL,
    `medicine_label` varchar(100) NOT NULL,
    `quantity` int unsigned NOT NULL DEFAULT 1,
    `issued_at` int unsigned NOT NULL,
    `expires_at` int unsigned DEFAULT NULL,
    `status` enum('issued', 'redeemed', 'expired') NOT NULL DEFAULT 'issued',
    `redeemed_at` int unsigned DEFAULT NULL,
    `redeemed_by_identifier` varchar(64) DEFAULT NULL,
    `redeemed_by_name` varchar(100) DEFAULT NULL,
    `redeemed_source` int unsigned DEFAULT NULL,
    `redeemed_pharmacy` varchar(64) DEFAULT NULL,
    `reward_item` varchar(64) DEFAULT NULL,
    `reward_count` int unsigned DEFAULT NULL,
    `created_at` timestamp NOT NULL DEFAULT current_timestamp(),
    `updated_at` timestamp NOT NULL DEFAULT current_timestamp() ON UPDATE current_timestamp(),
    PRIMARY KEY (`id`),
    KEY `idx_patient_status` (`patient_identifier`, `status`),
    KEY `idx_expiry_status` (`status`, `expires_at`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- This is the expiry check the resource also runs automatically.
UPDATE `amc_prescriptions`
SET `status` = 'expired'
WHERE `status` = 'issued'
  AND `expires_at` IS NOT NULL
  AND `expires_at` > 0
  AND `expires_at` <= UNIX_TIMESTAMP();
