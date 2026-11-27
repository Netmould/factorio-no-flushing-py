
data:extend(
{
    {
        type = "int-setting",
        name = "noflush_allowed-flushable-amount",
        setting_type="runtime-global",
        minimum_value=0,
        default_value=200,
        order = "a"
    },
    {
        type = "int-setting",
        name = "noflush_max-lifetime-flushes",
        setting_type="runtime-global",
        minimum_value=0,
        default_value=50,
        order = "b"

    },
    {
        type = "bool-setting",
        name = "noflush_use-blocklist",
        setting_type="runtime-global",
        default_value=false,
        order = "c"
    },
    {
        type = "string-setting",
        name = "noflush_non-flushable-fluids",
        setting_type="runtime-global",
        default_value="water,heavy-oil,light-oil,lubricant,chlorine,coal-gas,flue-gas,refined-natural-gas,anthracene-oil,residual-oil,naphtha,gasoline,wastewater,muddy-sludge",
        order = "d"
    },
    {
        type = "string-setting",
        name = "noflush_flushable-fluids",
        setting_type="runtime-global",
        default_value="steam",
        order = "e"
    },
}
)