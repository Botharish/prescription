Config = {}

Config.Debug = false

Config.NotifyTitle = 'Prescription'
Config.NotifyPosition = 'top-right'
Config.CommandName = 'prescription'
Config.NoteItem = 'prescription_note'

Config.Prescription = {
    -- Change this value to control how long a prescription stays valid.
    -- Example: 12 = twelve hours, 24 = one day, 0 = no expiry.
    ExpiryHours = 12,
    MaxQuantity = 5,
}

Config.Database = {
    Table = 'amc_prescriptions',
    AutoCreate = true,
    ExpirySweepMinutes = 15,
}

Config.AllowedJobs = {
    ambulance = 0,
    doctor = 0,
}

Config.MaterialAllowedJobs = {
    ambulance = 0,
    doctor = 0,
}

Config.Medicines = {
    paracetamol = {
        label = 'Paracetamol',
        maxQuantity = 5,
        output = {
            item = 'painkiller_pack',
            count = 1,
        },
    },
    antibiotics = {
        label = 'Antibiotics',
        maxQuantity = 5,
        output = {
            item = 'antibiotic_capsules',
            count = 1,
        },
    },
    painkillers = {
        label = 'Painkillers',
        maxQuantity = 5,
        output = {
            item = 'painkiller_pack',
            count = 1,
        },
    },
    iv_fluids = {
        label = 'IV Fluids',
        maxQuantity = 3,
        output = {
            item = 'saline_bag',
            count = 1,
        },
    },
    syringe_kit = {
        label = 'Syringe Kit',
        maxQuantity = 3,
        output = {
            item = 'medical_kit',
            count = 1,
        },
    },
}

Config.MaterialItems = {
    painkiller_pack = {
        label = 'Painkiller Pack',
        useMessage = 'Painkiller pack prepared.',
    },
    antibiotic_capsules = {
        label = 'Antibiotic Capsules',
        useMessage = 'Antibiotics prepared.',
    },
    saline_bag = {
        label = 'Saline Bag',
        useMessage = 'Saline bag prepared.',
    },
    medical_kit = {
        label = 'Medical Kit',
        useMessage = 'Medical kit prepared.',
    },
}

Config.Pharmacies = {
    {
        id = 'pillbox_pharmacy',
        label = 'Pillbox Pharmacy',
        ped = {
            model = 's_m_m_doctor_01',
            coords = vec4(2520.0603, -388.1540, 92.9928, 223.0594),
            scenario = 'WORLD_HUMAN_CLIPBOARD',
        },
        target = {
            icon = 'fas fa-file-prescription',
            label = 'Submit Prescription',
            distance = 2.0,
        },
    },
    {
        id = 'sandy_pharmacy',
        label = 'Sandy Pharmacy',
        ped = {
            model = 's_m_m_doctor_01',
            coords = vec4(1839.39, 3672.91, 34.28, 210.0),
            scenario = 'WORLD_HUMAN_CLIPBOARD',
        },
        target = {
            icon = 'fas fa-file-prescription',
            label = 'Submit Prescription',
            distance = 2.0,
        },
    },
}

Config.Webhooks = {
    issued = 'https://discord.com/api/webhooks/1503421137684795472/R7Q4VA_0xZL_05nKZwKKayyCBXanf_MwFiv8f15kUA_IHRIk8Rmy-4nYS1bpAC22CnYH',
    redeemed = 'https://discord.com/api/webhooks/1503427672393388292/aREHaCUnQ1l6MF3rjFariQuWdQKEyZafyaKZl7hrTZhPrm4APwFBcNR64ph3l0zEjfYS',
}
