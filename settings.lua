
data:extend({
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
        default_value = 2000,
        minimum_value = 0,
        setting_type = "runtime-global"
    },
    {
        type = "bool-setting",
        name = "pyhm-noflush-block-steam-water",
        default_value = true,
        setting_type = "runtime-global"
    },
    {
        type = "bool-setting",
        name = "pyhm-noflush-prevent-deconstruction",
        default_value = false,
        setting_type = "runtime-global"
    }
})