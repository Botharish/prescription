local ESX = exports['es_extended']:getSharedObject()
local ResourceName = GetCurrentResourceName()
local NoteItemName = Config.NoteItem or 'prescription_note'

local CachedPrescriptions = {}
local RedemptionLocks = {}
local NextPrescriptionId = 1
local DatabaseReady = false
local DatabaseTable = nil

local function debugPrint(message)
    if not Config.Debug then
        return
    end

    print(('[%s] %s'):format(ResourceName, message))
end

local function notify(source, description, notifyType, title)
    source = tonumber(source)

    if not source or source <= 0 then
        return
    end

    lib.notify(source, {
        title = title or Config.NotifyTitle,
        description = description,
        type = notifyType or 'inform',
        position = Config.NotifyPosition,
    })
end

local function trim(value)
    value = tostring(value or '')
    return value:match('^%s*(.-)%s*$') or ''
end

local function normalizeMedicineKey(value)
    value = trim(value):lower()
    return (value:gsub('[^%w_]', ''))
end

local function formatTimestamp(value)
    value = tonumber(value)

    if not value or value <= 0 then
        return 'N/A'
    end

    return os.date('%Y-%m-%d %H:%M:%S', value)
end

local function isoTimestamp()
    return os.date('!%Y-%m-%dT%H:%M:%SZ')
end

local function getPrescriptionConfig()
    return type(Config.Prescription) == 'table' and Config.Prescription or {}
end

local function getConfiguredExpiryHours()
    local prescriptionConfig = getPrescriptionConfig()
    return tonumber(prescriptionConfig.ExpiryHours or Config.ExpiryHours) or 12
end

local function getConfiguredMaxQuantity()
    local prescriptionConfig = getPrescriptionConfig()
    return tonumber(prescriptionConfig.MaxQuantity or Config.MaxPrescriptionQuantity) or 1
end

local function getDatabaseConfig()
    return type(Config.Database) == 'table' and Config.Database or {}
end

local function getDatabaseTableName()
    local tableName = trim(getDatabaseConfig().Table or 'amc_prescriptions')

    if tableName == '' or not tableName:match('^[%w_]+$') then
        return 'amc_prescriptions'
    end

    return tableName
end

local function getPharmacy(pharmacyId)
    pharmacyId = trim(pharmacyId)

    if pharmacyId == '' then
        return nil
    end

    for index = 1, #(Config.Pharmacies or {}) do
        local pharmacy = Config.Pharmacies[index]

        if type(pharmacy) == 'table' and trim(pharmacy.id) == pharmacyId then
            return pharmacy
        end
    end
end

local function getDistanceBetweenCoords(left, right)
    if not left or not right then
        return nil
    end

    local dx = (tonumber(left.x) or 0.0) - (tonumber(right.x) or 0.0)
    local dy = (tonumber(left.y) or 0.0) - (tonumber(right.y) or 0.0)
    local dz = (tonumber(left.z) or 0.0) - (tonumber(right.z) or 0.0)

    return math.sqrt((dx * dx) + (dy * dy) + (dz * dz))
end

local function validatePharmacyAccess(source, pharmacyId)
    local pharmacy = getPharmacy(pharmacyId)

    if not pharmacy then
        return false, 'Invalid pharmacy selected.'
    end

    local pedConfig = type(pharmacy.ped) == 'table' and pharmacy.ped or {}
    local pharmacyCoords = pedConfig.coords

    if not pharmacyCoords or not pharmacyCoords.x or not pharmacyCoords.y or not pharmacyCoords.z then
        return false, 'This pharmacy is missing location data.'
    end

    local playerPed = GetPlayerPed(source)

    if not playerPed or playerPed == 0 then
        return false, 'Unable to verify your pharmacy location.'
    end

    local distance = getDistanceBetweenCoords(GetEntityCoords(playerPed), pharmacyCoords)
    local targetDistance = pharmacy.target and tonumber(pharmacy.target.distance) or 2.0
    local maximumDistance = math.max(4.0, targetDistance + 2.0)

    if not distance or distance > maximumDistance then
        return false, 'You need to be at the pharmacy to submit this prescription.'
    end

    return true, pharmacy
end

local function getPlayer(source)
    return ESX.GetPlayerFromId(source)
end

local function getPlayerIdentifier(xPlayer)
    if not xPlayer then
        return nil
    end

    if xPlayer.getIdentifier then
        return xPlayer.getIdentifier()
    end

    return xPlayer.identifier
end

local function getPlayerNameValue(xPlayer, source)
    if xPlayer then
        if xPlayer.getName then
            return xPlayer.getName()
        end

        if xPlayer.name then
            return xPlayer.name
        end
    end

    return GetPlayerName(source) or ('Player %s'):format(source)
end

local function getPlayerSnapshot(xPlayer, source)
    return {
        source = tonumber(source) or 0,
        identifier = getPlayerIdentifier(xPlayer),
        name = getPlayerNameValue(xPlayer, source),
    }
end

local function getRequiredGrade(allowedJobs, jobName)
    if type(allowedJobs) ~= 'table' or trim(jobName) == '' then
        return nil
    end

    local directMatch = allowedJobs[jobName]

    if directMatch ~= nil then
        return tonumber(directMatch) or 0
    end

    for _, entry in pairs(allowedJobs) do
        if entry == jobName then
            return 0
        end

        if type(entry) == 'table' and entry.name == jobName then
            return tonumber(entry.grade) or 0
        end
    end
end

local function hasAllowedJob(xPlayer, allowedJobs)
    local job = xPlayer and xPlayer.job

    if type(job) ~= 'table' or trim(job.name) == '' then
        return false
    end

    local requiredGrade = getRequiredGrade(allowedJobs, job.name)

    if requiredGrade == nil then
        return false
    end

    return (tonumber(job.grade) or 0) >= requiredGrade
end

local function getMedicine(medicineKey)
    medicineKey = normalizeMedicineKey(medicineKey)
    return Config.Medicines and Config.Medicines[medicineKey], medicineKey
end

local function getQuantityLimit(medicineData)
    local limit = math.max(1, math.floor(getConfiguredMaxQuantity()))

    if type(medicineData) == 'table' and tonumber(medicineData.maxQuantity) then
        limit = math.min(limit, math.max(1, math.floor(tonumber(medicineData.maxQuantity) or limit)))
    end

    return limit
end

local function calculateExpiry(issuedAt)
    local expiryHours = getConfiguredExpiryHours()

    if not expiryHours or expiryHours <= 0 then
        return nil
    end

    return issuedAt + math.floor(expiryHours * 3600)
end

local function getItemLabel(itemName)
    local itemData = exports.ox_inventory:Items(itemName)
    return itemData and itemData.label or itemName
end

local function generatePrescriptionId()
    local prescriptionId = ('RX-%s-%s'):format(os.time(), NextPrescriptionId)
    NextPrescriptionId = NextPrescriptionId + 1
    return prescriptionId
end

local function cachePrescription(record)
    if not record or record.id == nil then
        return record
    end

    CachedPrescriptions[tostring(record.id)] = record
    return record
end

local function removeCachedPrescription(recordId)
    CachedPrescriptions[tostring(recordId or '')] = nil
end

local function getQueryTable()
    DatabaseTable = DatabaseTable or getDatabaseTableName()
    return DatabaseTable
end

local function runDatabaseQuery(method, query, params)
    local ok, result = pcall(method, query, params or {})

    if not ok then
        debugPrint(result)
        return nil, false
    end

    return result, true
end

local function rowToPrescriptionRecord(row)
    if type(row) ~= 'table' then
        return nil
    end

    return {
        id = row.id,
        doctorIdentifier = row.doctor_identifier,
        doctorName = row.doctor_name,
        doctorSource = tonumber(row.doctor_source) or 0,
        patientIdentifier = row.patient_identifier,
        patientName = row.patient_name,
        patientSource = tonumber(row.patient_source) or 0,
        medicine = row.medicine,
        medicineLabel = row.medicine_label,
        quantity = tonumber(row.quantity) or 1,
        issuedAt = tonumber(row.issued_at) or 0,
        expiresAt = tonumber(row.expires_at),
        status = row.status or 'issued',
        redeemedAt = tonumber(row.redeemed_at),
        redeemedByIdentifier = row.redeemed_by_identifier,
        redeemedByName = row.redeemed_by_name,
        redeemedSource = tonumber(row.redeemed_source),
        redeemedPharmacy = row.redeemed_pharmacy,
        rewardItem = row.reward_item,
        rewardCount = tonumber(row.reward_count),
    }
end

local function ensurePrescriptionTable()
    if getDatabaseConfig().AutoCreate == false then
        return true
    end

    local _, success = runDatabaseQuery(MySQL.query.await, ([[
        CREATE TABLE IF NOT EXISTS `%s` (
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
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci
    ]]):format(getQueryTable()))

    return success
end

local function insertPrescriptionRecord(record)
    if not DatabaseReady or not record then
        return false
    end

    local _, success = runDatabaseQuery(MySQL.insert.await, ([[
        INSERT INTO `%s` (
            `id`, `doctor_identifier`, `doctor_name`, `doctor_source`,
            `patient_identifier`, `patient_name`, `patient_source`,
            `medicine`, `medicine_label`, `quantity`, `issued_at`, `expires_at`, `status`
        ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
    ]]):format(getQueryTable()), {
        record.id,
        record.doctorIdentifier,
        record.doctorName,
        tonumber(record.doctorSource) or 0,
        record.patientIdentifier,
        record.patientName,
        tonumber(record.patientSource) or 0,
        record.medicine,
        record.medicineLabel,
        tonumber(record.quantity) or 1,
        tonumber(record.issuedAt) or os.time(),
        tonumber(record.expiresAt),
        record.status or 'issued',
    })

    return success
end

local function deletePrescriptionRecord(recordId)
    recordId = tostring(recordId or '')

    if not DatabaseReady or recordId == '' then
        return false
    end

    local _, success = runDatabaseQuery(MySQL.update.await, ('DELETE FROM `%s` WHERE `id` = ?'):format(getQueryTable()), {
        recordId,
    })

    return success
end

local function loadPrescriptionFromDatabase(recordId)
    recordId = tostring(recordId or '')

    if not DatabaseReady or recordId == '' then
        return nil
    end

    local row, success = runDatabaseQuery(MySQL.single.await, ('SELECT * FROM `%s` WHERE `id` = ? LIMIT 1'):format(getQueryTable()), {
        recordId,
    })

    if not success then
        return nil
    end

    return cachePrescription(rowToPrescriptionRecord(row))
end

local function updatePrescriptionRecordInDatabase(record)
    if not DatabaseReady or not record then
        return false
    end

    local _, success = runDatabaseQuery(MySQL.update.await, ([[
        UPDATE `%s`
        SET `status` = ?,
            `redeemed_at` = ?,
            `redeemed_by_identifier` = ?,
            `redeemed_by_name` = ?,
            `redeemed_source` = ?,
            `redeemed_pharmacy` = ?,
            `reward_item` = ?,
            `reward_count` = ?
        WHERE `id` = ?
    ]]):format(getQueryTable()), {
        record.status,
        tonumber(record.redeemedAt),
        record.redeemedByIdentifier,
        record.redeemedByName,
        tonumber(record.redeemedSource),
        record.redeemedPharmacy,
        record.rewardItem,
        tonumber(record.rewardCount),
        record.id,
    })

    return success
end

local function expireOldPrescriptions()
    if not DatabaseReady then
        return false
    end

    local now = os.time()
    local _, success = runDatabaseQuery(MySQL.update.await, ([[
        UPDATE `%s`
        SET `status` = 'expired'
        WHERE `status` = 'issued'
          AND `expires_at` IS NOT NULL
          AND `expires_at` > 0
          AND `expires_at` <= ?
    ]]):format(getQueryTable()), {
        now,
    })

    if success then
        for _, record in pairs(CachedPrescriptions) do
            if record.status == 'issued' and record.expiresAt and record.expiresAt > 0 and record.expiresAt <= now then
                record.status = 'expired'
            end
        end
    end

    return success
end

local function loadIssuedPrescriptions()
    if not DatabaseReady then
        return
    end

    local rows, success = runDatabaseQuery(MySQL.query.await, ('SELECT * FROM `%s` WHERE `status` = ?'):format(getQueryTable()), {
        'issued',
    })

    if not success or type(rows) ~= 'table' then
        return
    end

    for index = 1, #rows do
        cachePrescription(rowToPrescriptionRecord(rows[index]))
    end
end

local function copyRecord(record)
    local copied = {}

    for key, value in pairs(record or {}) do
        copied[key] = value
    end

    return copied
end

local function fetchPrescriptionRecord(recordId)
    recordId = tostring(recordId or '')

    if recordId == '' then
        return nil
    end

    return CachedPrescriptions[recordId] or loadPrescriptionFromDatabase(recordId)
end

local function updatePrescriptionStatus(record, status, extraFields, clearFields)
    if not record then
        return false
    end

    local updatedRecord = copyRecord(record)
    updatedRecord.status = status or updatedRecord.status

    if type(extraFields) == 'table' then
        for key, value in pairs(extraFields) do
            updatedRecord[key] = value
        end
    end

    if type(clearFields) == 'table' then
        for index = 1, #clearFields do
            updatedRecord[clearFields[index]] = nil
        end
    end

    if not updatePrescriptionRecordInDatabase(updatedRecord) then
        return false
    end

    for key in pairs(record) do
        record[key] = nil
    end

    for key, value in pairs(updatedRecord) do
        record[key] = value
    end

    cachePrescription(record)
    return true
end

local function markPrescriptionExpired(record)
    if not record or record.status ~= 'issued' then
        return
    end

    updatePrescriptionStatus(record, 'expired')
end

local function canRedeemPrescription(record, patientIdentifier)
    if not record then
        return false, 'This prescription could not be verified.'
    end

    if record.status == 'redeemed' then
        return false, 'This prescription has already been redeemed.'
    end

    if record.status == 'expired' then
        return false, 'This prescription has expired.'
    end

    if record.status ~= 'issued' then
        return false, 'This prescription is not redeemable right now.'
    end

    if trim(record.patientIdentifier) == '' or record.patientIdentifier ~= patientIdentifier then
        return false, 'This prescription was issued to another patient.'
    end

    if record.expiresAt and record.expiresAt > 0 and os.time() > record.expiresAt then
        markPrescriptionExpired(record)
        return false, 'This prescription has expired.'
    end

    local medicineData = Config.Medicines and Config.Medicines[record.medicine]

    if type(medicineData) ~= 'table' or type(medicineData.output) ~= 'table' or trim(medicineData.output.item) == '' then
        return false, 'This prescription references an invalid medicine.'
    end

    return true
end

local function buildRewardMetadata(record, medicineData)
    local metadata = {}

    if type(medicineData.output.metadata) == 'table' then
        for key, value in pairs(medicineData.output.metadata) do
            metadata[key] = value
        end
    end

    metadata.prescription_material = true
    metadata.prescription_id = record.id
    metadata.prescribed_to = record.patientName
    metadata.prescribed_to_identifier = record.patientIdentifier
    metadata.medicine = record.medicineLabel
    metadata.quantity = record.quantity
    metadata.issued_at = formatTimestamp(record.issuedAt)

    if record.expiresAt and record.expiresAt > 0 then
        metadata.expires_at = formatTimestamp(record.expiresAt)
    end

    return metadata
end

local function getPrescriptionReward(record)
    local medicineData = Config.Medicines and Config.Medicines[record.medicine]

    if type(medicineData) ~= 'table' or type(medicineData.output) ~= 'table' then
        return nil
    end

    local outputItem = trim(medicineData.output.item)

    if outputItem == '' then
        return nil
    end

    local itemData = exports.ox_inventory:Items(outputItem)

    if not itemData then
        return nil, ('Reward item "%s" is missing in ox_inventory/data/items.lua.'):format(outputItem)
    end

    local unitCount = math.max(1, math.floor(tonumber(medicineData.output.count) or 1))

    return {
        item = outputItem,
        count = math.max(1, math.floor(record.quantity) * unitCount),
        metadata = buildRewardMetadata(record, medicineData),
        label = itemData.label or getItemLabel(outputItem),
    }
end

local function buildPrescriptionMetadata(record)
    local metadata = {
        label = ('Prescription: %s'):format(record.medicineLabel),
        description = ('Issued to %s for %sx %s'):format(record.patientName, record.quantity, record.medicineLabel),
        prescription_id = record.id,
        doctor = record.doctorName,
        patient = record.patientName,
        patient_id = record.patientSource,
        medicine = record.medicineLabel,
        quantity = record.quantity,
        issued_at = formatTimestamp(record.issuedAt),
    }

    if record.expiresAt and record.expiresAt > 0 then
        metadata.expires_at = formatTimestamp(record.expiresAt)
    end

    return metadata
end

local function buildWebhookFields(entries)
    local fields = {}

    for index = 1, #entries do
        local entry = entries[index]

        if type(entry) == 'table' and trim(entry.name) ~= '' then
            fields[#fields + 1] = {
                name = entry.name,
                value = trim(entry.value) ~= '' and tostring(entry.value) or 'N/A',
                inline = entry.inline == true,
            }
        end
    end

    return fields
end

local function sendWebhook(eventName, title, color, fields)
    local webhookUrl = Config.Webhooks and Config.Webhooks[eventName]

    if trim(webhookUrl) == '' then
        return
    end

    PerformHttpRequest(webhookUrl, function() end, 'POST', json.encode({
        username = ResourceName,
        embeds = {
            {
                title = title,
                color = color,
                fields = buildWebhookFields(fields),
                footer = {
                    text = ResourceName,
                },
                timestamp = isoTimestamp(),
            },
        },
    }), {
        ['Content-Type'] = 'application/json',
    })
end

local function createPrescriptionRecord(doctorSnapshot, patientSnapshot, medicineKey, quantity)
    local medicineData = Config.Medicines[medicineKey]
    local issuedAt = os.time()

    return cachePrescription({
        id = generatePrescriptionId(),
        doctorIdentifier = doctorSnapshot.identifier,
        doctorName = doctorSnapshot.name,
        doctorSource = doctorSnapshot.source,
        patientIdentifier = patientSnapshot.identifier,
        patientName = patientSnapshot.name,
        patientSource = patientSnapshot.source,
        medicine = medicineKey,
        medicineLabel = medicineData.label or medicineKey,
        quantity = quantity,
        issuedAt = issuedAt,
        expiresAt = calculateExpiry(issuedAt),
        status = 'issued',
    })
end

local function markPrescriptionRedeemed(record, redeemerSnapshot, pharmacyId, reward)
    local redeemedAt = os.time()

    return updatePrescriptionStatus(record, 'redeemed', {
        redeemedAt = redeemedAt,
        redeemedByIdentifier = redeemerSnapshot.identifier,
        redeemedByName = redeemerSnapshot.name,
        redeemedSource = redeemerSnapshot.source,
        redeemedPharmacy = pharmacyId,
        rewardItem = reward.item,
        rewardCount = reward.count,
    })
end

local function rollbackPrescriptionRedeemed(record)
    if not record or record.status ~= 'redeemed' then
        return
    end

    updatePrescriptionStatus(record, 'issued', nil, {
        'redeemedAt',
        'redeemedByIdentifier',
        'redeemedByName',
        'redeemedSource',
        'redeemedPharmacy',
        'rewardItem',
        'rewardCount',
    })
end

local function acquireRedemptionLock(recordId)
    recordId = tostring(recordId or '')

    if recordId == '' or RedemptionLocks[recordId] then
        return false
    end

    RedemptionLocks[recordId] = true
    return true
end

local function releaseRedemptionLock(recordId)
    RedemptionLocks[tostring(recordId or '')] = nil
end

MySQL.ready(function()
    DatabaseTable = getDatabaseTableName()

    if not ensurePrescriptionTable() then
        print(('[%s] Failed to prepare prescription database table "%s".'):format(ResourceName, DatabaseTable))
        return
    end

    DatabaseReady = true
    expireOldPrescriptions()
    loadIssuedPrescriptions()

    debugPrint(('Prescription database ready: %s'):format(DatabaseTable))
end)

CreateThread(function()
    local sweepMinutes = math.max(1, math.floor(tonumber(getDatabaseConfig().ExpirySweepMinutes) or 15))

    while true do
        Wait(sweepMinutes * 60000)

        if DatabaseReady then
            expireOldPrescriptions()
        end
    end
end)

lib.callback.register('amc_prescription:issuePrescription', function(source, payload)
    local xPlayer = getPlayer(source)

    if not xPlayer or not hasAllowedJob(xPlayer, Config.AllowedJobs) then
        return {
            success = false,
            message = 'Only medical staff can issue prescriptions.',
        }
    end

    if not DatabaseReady then
        return {
            success = false,
            message = 'Prescription database is still starting. Try again in a moment.',
        }
    end

    payload = type(payload) == 'table' and payload or {}

    local patientId = math.floor(tonumber(payload.patientId) or 0)
    local patientPlayer = patientId > 0 and getPlayer(patientId) or nil

    if not patientPlayer then
        return {
            success = false,
            message = 'That patient is not online.',
        }
    end

    local medicineData, medicineKey = getMedicine(payload.medicine)

    if type(medicineData) ~= 'table' then
        return {
            success = false,
            message = 'That medicine is not configured.',
        }
    end

    local quantity = math.max(1, math.floor(tonumber(payload.quantity) or 1))
    local quantityLimit = getQuantityLimit(medicineData)

    if quantity > quantityLimit then
        return {
            success = false,
            message = ('Maximum quantity for %s is %s.'):format(medicineData.label, quantityLimit),
        }
    end

    if not exports.ox_inventory:CanCarryItem(patientId, NoteItemName, 1) then
        return {
            success = false,
            message = 'The patient has no inventory space for the prescription note.',
        }
    end

    local doctorSnapshot = getPlayerSnapshot(xPlayer, source)
    local patientSnapshot = getPlayerSnapshot(patientPlayer, patientId)

    if trim(doctorSnapshot.identifier) == '' or trim(patientSnapshot.identifier) == '' then
        return {
            success = false,
            message = 'Unable to verify doctor or patient identifiers.',
        }
    end

    local record = createPrescriptionRecord(doctorSnapshot, patientSnapshot, medicineKey, quantity)

    if not insertPrescriptionRecord(record) then
        removeCachedPrescription(record.id)

        return {
            success = false,
            message = 'Failed to save the prescription in the database.',
        }
    end

    local addSuccess = exports.ox_inventory:AddItem(patientId, NoteItemName, 1, buildPrescriptionMetadata(record))

    if not addSuccess then
        deletePrescriptionRecord(record.id)
        removeCachedPrescription(record.id)

        return {
            success = false,
            message = 'Failed to add the prescription note to the patient inventory.',
        }
    end

    notify(source, ('Issued %sx %s to %s.'):format(quantity, record.medicineLabel, patientSnapshot.name), 'success')
    notify(patientId, ('Dr. %s issued you a prescription for %sx %s.'):format(doctorSnapshot.name, quantity, record.medicineLabel), 'success')

    sendWebhook('issued', 'Prescription Issued', 5763719, {
        { name = 'Prescription ID', value = record.id, inline = true },
        { name = 'Doctor', value = ('%s (%s)'):format(doctorSnapshot.name, doctorSnapshot.identifier), inline = false },
        { name = 'Patient', value = ('%s (%s)'):format(patientSnapshot.name, patientSnapshot.identifier), inline = false },
        { name = 'Medicine', value = record.medicineLabel, inline = true },
        { name = 'Quantity', value = record.quantity, inline = true },
        { name = 'Issued At', value = formatTimestamp(record.issuedAt), inline = false },
        { name = 'Expires At', value = record.expiresAt and formatTimestamp(record.expiresAt) or 'No expiry', inline = false },
    })

    return {
        success = true,
        message = ('Prescription issued to %s.'):format(patientSnapshot.name),
    }
end)

lib.callback.register('amc_prescription:getRedeemablePrescriptions', function(source)
    local xPlayer = getPlayer(source)

    if not xPlayer then
        return {
            success = false,
            message = 'Unable to read your character data.',
        }
    end

    local patientIdentifier = getPlayerIdentifier(xPlayer)

    if trim(patientIdentifier) == '' then
        return {
            success = false,
            message = 'Unable to verify your character identifier.',
        }
    end

    if not DatabaseReady then
        return {
            success = false,
            message = 'Prescription database is still starting. Try again in a moment.',
        }
    end

    expireOldPrescriptions()

    local slots = exports.ox_inventory:GetSlotsWithItem(source, NoteItemName) or {}
    local options = {}

    for index = 1, #slots do
        local slotData = slots[index]
        local metadata = slotData and slotData.metadata or {}
        local record = fetchPrescriptionRecord(metadata.prescription_id)
        local canRedeem = canRedeemPrescription(record, patientIdentifier)

        if canRedeem then
            options[#options + 1] = {
                value = slotData.slot,
                label = ('%s x%s'):format(record.medicineLabel, record.quantity),
                description = ('Issued by %s | Expires: %s'):format(
                    record.doctorName,
                    record.expiresAt and formatTimestamp(record.expiresAt) or 'No expiry'
                ),
                sortOrder = record.issuedAt or 0,
            }
        end
    end

    table.sort(options, function(left, right)
        return (left.sortOrder or 0) > (right.sortOrder or 0)
    end)

    for index = 1, #options do
        options[index].sortOrder = nil
    end

    return {
        success = true,
        options = options,
    }
end)

lib.callback.register('amc_prescription:redeemPrescription', function(source, slotId, pharmacyId)
    local xPlayer = getPlayer(source)

    if not xPlayer then
        return {
            success = false,
            message = 'Unable to read your character data.',
        }
    end

    if not DatabaseReady then
        return {
            success = false,
            message = 'Prescription database is still starting. Try again in a moment.',
        }
    end

    expireOldPrescriptions()

    slotId = math.floor(tonumber(slotId) or 0)

    if slotId <= 0 then
        return {
            success = false,
            message = 'Invalid prescription slot selected.',
        }
    end

    local pharmacyAllowed, pharmacyOrMessage = validatePharmacyAccess(source, pharmacyId)

    if not pharmacyAllowed then
        return {
            success = false,
            message = pharmacyOrMessage,
        }
    end

    local pharmacy = pharmacyOrMessage

    local slotData = exports.ox_inventory:GetSlot(source, slotId)

    if not slotData or slotData.name ~= NoteItemName then
        return {
            success = false,
            message = 'That prescription note no longer exists.',
        }
    end

    local metadata = slotData.metadata or {}
    local recordId = tostring(metadata.prescription_id or '')

    if recordId == '' then
        return {
            success = false,
            message = 'This prescription note has invalid metadata.',
        }
    end

    if not acquireRedemptionLock(recordId) then
        return {
            success = false,
            message = 'This prescription is already being processed.',
        }
    end

    local ok, response = pcall(function()
        local patientIdentifier = getPlayerIdentifier(xPlayer)

        if trim(patientIdentifier) == '' then
            return {
                success = false,
                message = 'Unable to verify your character identifier.',
            }
        end

        local record = fetchPrescriptionRecord(recordId)
        local canRedeem, redeemError = canRedeemPrescription(record, patientIdentifier)

        if not canRedeem then
            return {
                success = false,
                message = redeemError,
            }
        end

        local reward, rewardError = getPrescriptionReward(record)

        if not reward then
            return {
                success = false,
                message = rewardError or 'This prescription has no valid reward configured.',
            }
        end

        local removed = exports.ox_inventory:RemoveItem(source, NoteItemName, 1, metadata, slotId, nil, true)

        if not removed then
            return {
                success = false,
                message = 'Failed to hand over the prescription note.',
            }
        end

        if not exports.ox_inventory:CanCarryItem(source, reward.item, reward.count, reward.metadata) then
            exports.ox_inventory:AddItem(source, NoteItemName, 1, metadata)

            return {
                success = false,
                message = ('You do not have enough inventory space for %sx %s.'):format(reward.count, reward.label),
            }
        end

        local redeemerSnapshot = getPlayerSnapshot(xPlayer, source)

        if not markPrescriptionRedeemed(record, redeemerSnapshot, pharmacy.id, reward) then
            exports.ox_inventory:AddItem(source, NoteItemName, 1, metadata)

            return {
                success = false,
                message = 'Failed to mark the prescription as redeemed.',
            }
        end

        local addReward = exports.ox_inventory:AddItem(source, reward.item, reward.count, reward.metadata)

        if not addReward then
            rollbackPrescriptionRedeemed(record)
            exports.ox_inventory:AddItem(source, NoteItemName, 1, metadata)

            return {
                success = false,
                message = ('Failed to deliver %s.'):format(reward.label),
            }
        end

        notify(source, ('Received %sx %s from the pharmacy.'):format(reward.count, reward.label), 'success')

        sendWebhook('redeemed', 'Prescription Redeemed', 15844367, {
            { name = 'Prescription ID', value = record.id, inline = true },
            { name = 'Patient', value = ('%s (%s)'):format(redeemerSnapshot.name, redeemerSnapshot.identifier), inline = false },
            { name = 'Medicine', value = record.medicineLabel, inline = true },
            { name = 'Quantity', value = record.quantity, inline = true },
            { name = 'Reward', value = ('%sx %s'):format(reward.count, reward.label), inline = false },
            { name = 'Redeemed At', value = formatTimestamp(record.redeemedAt), inline = false },
            { name = 'Pharmacy', value = pharmacy.label or pharmacy.id, inline = false },
        })

        return {
            success = true,
            message = ('Prescription redeemed for %sx %s.'):format(reward.count, reward.label),
        }
    end)

    releaseRedemptionLock(recordId)

    if ok then
        return response
    end

    debugPrint(response)

    return {
        success = false,
        message = 'A server error occurred while redeeming the prescription.',
    }
end)

local function getMaterialItemName(item)
    if type(item) == 'table' then
        return trim(item.name)
    end

    return trim(item)
end

local function getSlotMetadata(inventory, slot, metadata)
    if type(metadata) == 'table' then
        return metadata
    end

    local slotData = inventory and inventory.items and inventory.items[slot]
    return type(slotData) == 'table' and slotData.metadata or {}
end

local function isPrescribedMaterialForPlayer(xPlayer, inventory, slot, metadata)
    metadata = getSlotMetadata(inventory, slot, metadata)

    if type(metadata) ~= 'table' or metadata.prescription_material ~= true then
        return false
    end

    local playerIdentifier = getPlayerIdentifier(xPlayer)
    return trim(playerIdentifier) ~= '' and metadata.prescribed_to_identifier == playerIdentifier
end

local function canUseMedicalMaterial(xPlayer, itemName, inventory, slot, metadata)
    if not Config.MaterialItems or not Config.MaterialItems[itemName] then
        return false
    end

    if hasAllowedJob(xPlayer, Config.MaterialAllowedJobs or Config.AllowedJobs) then
        return true
    end

    return isPrescribedMaterialForPlayer(xPlayer, inventory, slot, metadata)
end

local function normalizeMaterialExportArgs(first, second, third, fourth, fifth, sixth)
    if type(first) == 'string' then
        return first, second, third, fourth, fifth
    end

    return second, third, fourth, fifth, sixth
end

AddEventHandler('ox_inventory:usedItem', function(source, itemName, slot, metadata)
    source = tonumber(source)
    itemName = getMaterialItemName(itemName)

    if not source or itemName == '' or not Config.MaterialItems or not Config.MaterialItems[itemName] then
        return
    end

    local xPlayer = getPlayer(source)

    if not xPlayer or not canUseMedicalMaterial(xPlayer, itemName, nil, slot, metadata) then
        return
    end

    TriggerEvent('amc_prescription:materialUsed', source, itemName, slot, metadata)
end)

exports('medicalMaterial', function(first, second, third, fourth, fifth, sixth)
    local event, item, inventory, slot, data = normalizeMaterialExportArgs(first, second, third, fourth, fifth, sixth)

    if event ~= 'usingItem' and event ~= 'buying' and event ~= 'usedItem' then
        return
    end

    local source = tonumber(inventory and inventory.id)
    local xPlayer = source and getPlayer(source)

    if not xPlayer then
        return false
    end

    if event == 'usingItem' or event == 'buying' then
        local itemName = getMaterialItemName(item)

        if event == 'buying' and not hasAllowedJob(xPlayer, Config.MaterialAllowedJobs or Config.AllowedJobs) then
            notify(source, 'Only medical staff can buy this item.', 'error')
            return false
        end

        if event == 'usingItem' and not canUseMedicalMaterial(xPlayer, itemName, inventory, slot, data) then
            notify(source, 'Only medical staff or the prescribed patient can use this item.', 'error')
            return false
        end

        return
    end
end)
