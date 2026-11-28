
data:extend(
{
    {
        type = "int-setting",
        name = "noflush_allowed-flushable-amount",
        setting_type="runtime-global",
        minimum_value=0,
        default_value=1000,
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
        default_value=true,
        order = "c"
    },
    
    {
        type = "string-setting",
        name = "noflush_non-flushable-fluids",
        setting_type="runtime-global",
        default_value="water,heavy-oil,light-oil,lubricant",
        order = "d"
    },
    {
        type = "string-setting",
        name = "noflush_flushable-fluids",
        setting_type="runtime-global",
        default_value="water,steam",
        order = "e"
    },
    {
        type = "bool-setting",
        name = "noflush_pyhm_block_steam_water",
        setting_type="runtime-global",
        default_value=true,
        order = "f"
    }
}
)