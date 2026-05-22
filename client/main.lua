local ESX = exports['es_extended']:getSharedObject()

local spawnedPeds = {}

local function notify(data)
    if not data then
        return
    end

    data.title = data.title or Config.NotifyTitle
    data.position = data.position or Config.NotifyPosition
    lib.notify(data)
end

local function trim(value)
    value = tostring(value or '')
    return value:match('^%s*(.-)%s*$') or ''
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

local function hasAllowedJob(allowedJobs)
    local job = ESX.PlayerData and ESX.PlayerData.job

    if type(job) ~= 'table' or trim(job.name) == '' then
        return false
    end

    local requiredGrade = getRequiredGrade(allowedJobs, job.name)

    if requiredGrade == nil then
        return false
    end

    return (tonumber(job.grade) or 0) >= requiredGrade
end

local function getConfiguredMaxQuantity()
    local prescriptionConfig = type(Config.Prescription) == 'table' and Config.Prescription or {}
    return tonumber(prescriptionConfig.MaxQuantity or Config.MaxPrescriptionQuantity) or 5
end

local function buildMedicineOptions()
    local options = {}

    for medicineKey, medicineData in pairs(Config.Medicines or {}) do
        options[#options + 1] = {
            value = medicineKey,
            label = medicineData.label or medicineKey,
        }
    end

    table.sort(options, function(left, right)
        return left.label < right.label
    end)

    return options
end

local function registerMetadataDisplay()
    exports.ox_inventory:displayMetadata({
        { doctor = 'Doctor' },
        { patient = 'Patient' },
        { patient_id = 'Patient ID' },
        { medicine = 'Medicine' },
        { quantity = 'Quantity' },
        { issued_at = 'Issued At' },
        { expires_at = 'Expires At' },
        { prescription_id = 'Prescription ID' },
    })
end

local function openPrescriptionDialog()
    if not hasAllowedJob(Config.AllowedJobs) then
        return notify({
            type = 'error',
            description = 'Only medical staff can issue prescriptions.',
        })
    end

    local input = lib.inputDialog('Issue Prescription', {
        {
            type = 'number',
            label = 'Patient ID',
            description = 'Server ID of the patient who should receive the note.',
            icon = 'hashtag',
            required = true,
            min = 1,
        },
        {
            type = 'select',
            label = 'Medicine',
            description = 'Select the prescribed medicine.',
            icon = 'pills',
            required = true,
            options = buildMedicineOptions(),
        },
        {
            type = 'number',
            label = 'Quantity',
            description = 'Defaults to 1 if left empty.',
            icon = 'boxes-stacked',
            required = false,
            min = 1,
            max = getConfiguredMaxQuantity(),
            default = 1,
        },
    })

    if not input then
        return
    end

    local response = lib.callback.await('amc_prescription:issuePrescription', false, {
        patientId = input[1],
        medicine = input[2],
        quantity = input[3],
    })

    if not response then
        return notify({
            type = 'error',
            description = 'Prescription issuance failed unexpectedly.',
        })
    end

    notify({
        type = response.success and 'success' or 'error',
        description = response.message or 'Unable to issue prescription.',
    })
end

local function openRedeemDialog(pharmacyId)
    local response = lib.callback.await('amc_prescription:getRedeemablePrescriptions', false)

    if not response or not response.success then
        return notify({
            type = 'error',
            description = response and response.message or 'Unable to check your prescriptions.',
        })
    end

    if not response.options or #response.options == 0 then
        return notify({
            type = 'error',
            description = 'You do not have any valid prescriptions to redeem.',
        })
    end

    local selected = lib.inputDialog('Submit Prescription', {
        {
            type = 'select',
            label = 'Prescription',
            description = 'Choose the prescription note to hand over.',
            icon = 'file-prescription',
            required = true,
            options = response.options,
        },
    })

    if not selected then
        return
    end

    local redeemResponse = lib.callback.await('amc_prescription:redeemPrescription', false, tonumber(selected[1]), pharmacyId)

    if not redeemResponse then
        return notify({
            type = 'error',
            description = 'Prescription redemption failed unexpectedly.',
        })
    end

    notify({
        type = redeemResponse.success and 'success' or 'error',
        description = redeemResponse.message or 'Unable to redeem prescription.',
    })
end

local function loadModel(model)
    local modelHash = type(model) == 'string' and joaat(model) or model

    if not modelHash or not IsModelInCdimage(modelHash) then
        return nil
    end

    RequestModel(modelHash)

    while not HasModelLoaded(modelHash) do
        Wait(0)
    end

    return modelHash
end

local function spawnPharmacyPed(pharmacy)
    if type(pharmacy) ~= 'table' or type(pharmacy.ped) ~= 'table' then
        return
    end

    local pedConfig = pharmacy.ped
    local coords = pedConfig.coords

    if type(coords) ~= 'vector4' then
        return
    end

    local modelHash = loadModel(pedConfig.model)

    if not modelHash then
        return
    end

    local ped = CreatePed(0, modelHash, coords.x, coords.y, coords.z - 1.0, coords.w, false, false)

    SetModelAsNoLongerNeeded(modelHash)

    if not ped or ped == 0 then
        return
    end

    SetEntityInvincible(ped, true)
    FreezeEntityPosition(ped, true)
    SetBlockingOfNonTemporaryEvents(ped, true)
    SetEntityAsMissionEntity(ped, true, true)

    if pedConfig.scenario then
        TaskStartScenarioInPlace(ped, pedConfig.scenario, 0, true)
    end

    local optionName = ('amc_prescription:redeem:%s'):format(pharmacy.id or tostring(#spawnedPeds + 1))

    exports.ox_target:addLocalEntity(ped, {
        {
            name = optionName,
            icon = (pharmacy.target and pharmacy.target.icon) or 'fas fa-file-prescription',
            label = (pharmacy.target and pharmacy.target.label) or 'Submit Prescription',
            distance = (pharmacy.target and pharmacy.target.distance) or 2.0,
            onSelect = function()
                openRedeemDialog(pharmacy.id)
            end,
        },
    })

    spawnedPeds[#spawnedPeds + 1] = {
        entity = ped,
        targetName = optionName,
    }
end

local function spawnPharmacies()
    for index = 1, #(Config.Pharmacies or {}) do
        spawnPharmacyPed(Config.Pharmacies[index])
    end
end

RegisterCommand(Config.CommandName, openPrescriptionDialog, false)

RegisterNetEvent('esx:playerLoaded', function(xPlayer)
    ESX.PlayerData = xPlayer
end)

RegisterNetEvent('esx:setJob', function(job)
    ESX.PlayerData = ESX.PlayerData or {}
    ESX.PlayerData.job = job
end)

RegisterNetEvent('esx:onPlayerLogout', function()
    ESX.PlayerData = {}
end)

CreateThread(function()
    ESX.PlayerData = ESX.GetPlayerData()
    registerMetadataDisplay()
    spawnPharmacies()
end)

AddEventHandler('onResourceStop', function(resourceName)
    if resourceName ~= GetCurrentResourceName() then
        return
    end

    for index = 1, #spawnedPeds do
        local pedData = spawnedPeds[index]

        if pedData and pedData.entity and DoesEntityExist(pedData.entity) then
            exports.ox_target:removeLocalEntity(pedData.entity, { pedData.targetName })
            DeletePed(pedData.entity)
        end
    end
end)
