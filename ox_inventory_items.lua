-- Paste these entries into:
-- resources/[OX]/ox_inventory/data/items.lua
-- Insert them before the final closing "}" in that file.

['prescription_note'] = {
    label = 'Prescription Note',
    weight = 5,
    stack = false,
    close = true,
    description = 'Doctor-issued note for redeeming medical supplies.',
    client = {
        image = 'paperbag.png'
    }
},

['painkiller_pack'] = {
    label = 'Painkiller Pack',
    weight = 150,
    stack = true,
    close = true,
    consume = 0,
    description = 'Medical material for staff use or prescribed patients.',
    client = {
        image = 'bandage.png',
        scenario = 'WORLD_HUMAN_CLIPBOARD',
        usetime = 2500,
        disable = { move = true, car = true, combat = true },
        notification = 'Painkiller pack prepared.'
    },
    server = {
        export = 'amc_prescription.medicalMaterial'
    }
},

['antibiotic_capsules'] = {
    label = 'Antibiotic Capsules',
    weight = 120,
    stack = true,
    close = true,
    consume = 0,
    description = 'Medical material for staff use or prescribed patients.',
    client = {
        image = 'bandage.png',
        scenario = 'WORLD_HUMAN_CLIPBOARD',
        usetime = 2500,
        disable = { move = true, car = true, combat = true },
        notification = 'Antibiotics prepared.'
    },
    server = {
        export = 'amc_prescription.medicalMaterial'
    }
},

['saline_bag'] = {
    label = 'Saline Bag',
    weight = 500,
    stack = true,
    close = true,
    consume = 0,
    description = 'Medical material for staff use or prescribed patients.',
    client = {
        image = 'water.png',
        scenario = 'WORLD_HUMAN_CLIPBOARD',
        usetime = 2500,
        disable = { move = true, car = true, combat = true },
        notification = 'Saline bag prepared.'
    },
    server = {
        export = 'amc_prescription.medicalMaterial'
    }
},

['medical_kit'] = {
    label = 'Medical Kit',
    weight = 700,
    stack = true,
    close = true,
    consume = 0,
    description = 'Medical material for staff use or prescribed patients.',
    client = {
        image = 'medikit.png',
        scenario = 'WORLD_HUMAN_CLIPBOARD',
        usetime = 2500,
        disable = { move = true, car = true, combat = true },
        notification = 'Medical kit prepared.'
    },
    server = {
        export = 'amc_prescription.medicalMaterial'
    }
},
