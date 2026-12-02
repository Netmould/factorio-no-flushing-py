
data:extend({
    -- PyHM original startup settings
    {
        type = "bool-setting",
        name = "pyhm-decrease-containers-inventory-size",
        default_value = true,
        setting_type = "startup"
    },
    {
        type = "bool-setting",
        name = "pyhm-replace-sinkhole-with-outfall",
        default_value = true,
        setting_type = "startup"
    },
    {
        type = "bool-setting",
        name = "pyhm-resource-rocks-disallow-building-over",
        default_value = true,
        setting_type = "startup"
    },
    {
        type = "bool-setting",
        name = "pyhm-resource-rocks-infinite",
        default_value = true,
        setting_type = "startup"
    },
    {
        type = "bool-setting",
        name = "pyhm-require-all-techs",
        default_value = true,
        setting_type = "startup"
    },
    -- PyHM No-Flush Integration settings (runtime-global)
    {
        type = "bool-setting",
        name = "pyhm-noflush-enabled",
        default_value = true,
        description = "Enable/disable global flushing control",
        setting_type = "runtime-global"
    },
    {
        type = "int-setting",
        name = "pyhm-noflush-allowed-flushable-amount",
        default_value = 1000,
        minimum_value = 0,
        setting_type = "runtime-global"
    },
    {
        type = "bool-setting",
        name = "pyhm-noflush-block-steam-water",
        default_value = false,
        setting_type = "runtime-global"
    },
    {
        type = "bool-setting",
        name = "pyhm-noflush-prevent-deconstruction",
        default_value = false,
        setting_type = "runtime-global"
    }
})