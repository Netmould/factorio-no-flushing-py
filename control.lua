require "scripts.composite-entity"

local function init()
    storage.composite_entities = storage.composite_entities or {}
    storage.coal_plants = storage.coal_plants or {}
    storage.tank_fluid_temps = storage.tank_fluid_temps or {}
    for _, force in pairs(game.forces) do
        force.manual_crafting_speed_modifier = 2
    end
    --remote.call("undeletable-fluids", "add_deletable_fluid", "water")
    --remote.call("undeletable-fluids", "add_deletable_fluid", "steam")

    -- create wiki pages
    remote.call("pywiki", "add_section", "hardmode")

    remote.call("pywiki", "add_page", {
        name = "heat",
        section = "hardmode",
        text_only = true
    })
end

script.on_init(function()
    if remote.interfaces["freeplay"] and not script.active_mods.PyBlock then
        remote.call("freeplay", "set_created_items", {})
        if script.active_mods["configurable-valves"] then
            remote.call("freeplay", "set_ship_items", {
                ["burner-mining-drill"] = 10,
                ["configurable-valve"] = 6,
                ["offshore-pump"] = 1
            })
        else
            remote.call("freeplay", "set_ship_items", {
                ["burner-mining-drill"] = 10,
                ["py-overflow-valve"] = 3,
                ["py-underflow-valve"] = 3,
                ["offshore-pump"] = 1
            })
        end
    end
    init()
end)
script.on_configuration_changed(init)

script.on_event(defines.events.on_technology_effects_reset, function(event)
    local force = event["force"]
    if(force.name == "player") then
        force.manual_crafting_speed_modifier = force.manual_crafting_speed_modifier + 2
    end
end)

script.on_nth_tick(87, function(event)
    for unit_number, entities in pairs(storage.coal_plants) do
        local coal_plant, picture = entities[1], entities[2]
        if not coal_plant.valid or not picture.valid then
            if coal_plant.valid then
                coal_plant.destroy()
            elseif picture.valid then
                picture.destroy()
            end
            storage.coal_plants[unit_number] = nil
        elseif coal_plant.energy ~= 0 then
            picture.destroy()
            local animation = coal_plant.surface.create_entity {
                name = coal_plant.name .. "-animation",
                position = coal_plant.position,
                force = coal_plant.force_index
            }
            animation.destructible = false
            storage.composite_entities[unit_number] = {animation}
            storage.coal_plants[unit_number] = nil
        end
    end
end)

-- Cache storage tank fluid temperature when the player opens its GUI.
-- on_player_flushed_fluid fires after Factorio already removed the fluid,
-- so we need to remember the temperature from before the flush.
-- We only cache tanks the player actually looks at (no full-world scan).
script.on_event(defines.events.on_gui_opened, function(event)
    if event.gui_type ~= defines.gui_type.entity then return end
    local entity = event.entity
    if not entity or not entity.valid then return end
    if not entity.unit_number then return end

    -- Ensure storage table exists (init() may not have run yet for this save)
    storage.tank_fluid_temps = storage.tank_fluid_temps or {}

    if entity.type ~= "storage-tank" then return end

    -- Try all Factorio 2.1 temperature APIs silently; cache result if found
    local temp = nil
    local api_tried = {}

    local function try_temp(fn)
        table.insert(api_tried, tostring(fn))
        local ok, val = pcall(fn)
        if ok and val ~= nil then
            temp = val
            return true
        end
        return false
    end

    -- Factorio 2.1 segment API
    try_temp(function() return entity.get_fluid_segment_temperature(1) end)
    try_temp(function() return entity.get_fluid_segment_temperature() end)
    -- Factorio 2.1 segment contents (may include temperature field)
    try_temp(function()
        local contents = entity.get_fluid_segment_contents(1)
        if contents and type(contents) == "table" then
            return contents.temperature
        end
        return nil
    end)
    -- Simple entity methods
    try_temp(function() return entity.get_fluid_temperature(1) end)
    try_temp(function() return entity.get_fluid_temperature() end)
    -- Direct properties
    try_temp(function() return entity.fluid_temperature end)
    try_temp(function() return entity.temperature end)
    -- Fluidbox fallbacks
    if temp == nil then
        local fb = nil
        local ok3, fb_result = pcall(function() return entity.fluidbox end)
        if ok3 and fb_result then fb = fb_result end
        if fb == nil then
            local ok4, fb_result2 = pcall(function() return entity.get_fluidbox(1) end)
            if ok4 and fb_result2 then fb = fb_result2 end
        end
        if fb then
            try_temp(function() return fb.get_temperature(1) end)
            try_temp(function() return fb.temperature end)
        end
    end

    -- Cache result (no debug spam in production)
    if temp ~= nil then
        storage.tank_fluid_temps[entity.unit_number] = temp
    else
        storage.tank_fluid_temps[entity.unit_number] = nil
    end
end)
script.on_event(defines.events.on_entity_died, function(event)
    local entity = event.entity
    if not entity.valid or not entity.unit_number then return end
    local inventory = entity.get_inventory(defines.inventory.chest)
    if not inventory then return end
    for i = 1, #inventory do
        local stack = inventory[i]
        if stack.valid_for_read then
            entity.surface.spill_item_stack{
                position = entity.position,
                stack = stack,
                enable_looted = true,
                force = entity.force_index,
                allow_belts = false,
                use_start_position_on_failure = true,
            }
        end
    end
    inventory.clear()
end)

-- teleport player to cursor position when they are in map view & wearing a sweater
local armor_inventory = defines.inventory.character_armor
local render_mode = defines.render_mode.game
local controller_type = defines.controllers.character
script.on_event("open-gui", function(event)
    local player = game.get_player(event.player_index)
    if player.render_mode == render_mode then return end -- don't teleport in game view
    if event.selected_prototype then return end -- don't teleport when opening things remotely
    if player.physical_controller_type ~= controller_type then return end -- don't teleport players who don't have bodies

    local character = player.character
    if not character or not character.valid then return end
    local armor = character.get_inventory(armor_inventory)
    if not armor then return end

    local armor_slot = armor[1]
    if armor_slot.valid_for_read and armor_slot.name == "sweater" then
        character.teleport(event.cursor_position)
    end
end)

-- ============================================================
-- No-Flushing logic (integrated from the No-Flushing mod)
-- Prevents flushing/destroying fluids that pyHM considers
-- hard to dispose of, while preserving fluid temperature.
-- ============================================================

local function str_is_in_comma_sep_str(inputstr, comma_sep_str)
    for str in string.gmatch(comma_sep_str, "([^\\,]+)") do
        if str == inputstr then
            return true
        end
    end
    return false
end

local FLUSHABLE_FLUIDS = "water,steam"

local function is_flushable_fluid(fluid_name)
    if settings.global["pyhm-noflush-block-steam-water"].value then
        if fluid_name == "steam" or fluid_name == "water" then
            return false
        end
    end
    return str_is_in_comma_sep_str(fluid_name, FLUSHABLE_FLUIDS)
end

local function is_flushing_disallowed(fluid_name, amount)
    if is_flushable_fluid(fluid_name) then
        return false
    end
    return amount > settings.global["pyhm-noflush-allowed-flushable-amount"].value
end
script.on_event(defines.events.on_player_flushed_fluid, function(event)
    if is_flushing_disallowed(event.fluid, event.amount) then
        local fluid_temperature = nil
        if event.temperature then
            fluid_temperature = event.temperature
        end
        if not fluid_temperature and event.entity and event.entity.unit_number then
            fluid_temperature = storage.tank_fluid_temps and storage.tank_fluid_temps[event.entity.unit_number]
        end
        if fluid_temperature == nil then
            local fluidbox = nil
            local function try_read_temp(fn)
                local ok, val = pcall(fn)
                if ok and val ~= nil then return val end
                return nil
            end
            fluid_temperature = try_read_temp(function() return event.entity.get_fluid_segment_temperature(1) end)
            if fluid_temperature == nil then
                fluid_temperature = try_read_temp(function() return event.entity.get_fluid_segment_temperature() end)
            end
            if fluid_temperature == nil then
                fluid_temperature = try_read_temp(function()
                    local contents = event.entity.get_fluid_segment_contents(1)
                    if contents and type(contents) == "table" then
                        return contents.temperature
                    end
                    return nil
                end)
            end
            if fluid_temperature == nil then
                fluid_temperature = try_read_temp(function() return event.entity.get_fluid_temperature(1) end)
            end
            if fluid_temperature == nil then
                fluid_temperature = try_read_temp(function() return event.entity.get_fluid_temperature() end)
            end
            if fluid_temperature == nil then
                fluid_temperature = try_read_temp(function() return event.entity.fluid_temperature end)
            end
            if fluid_temperature == nil then
                fluid_temperature = try_read_temp(function() return event.entity.temperature end)
            end
            if fluid_temperature == nil then
                local ok, result = pcall(function()
                    local ok_fb, fb_result = pcall(function() return event.entity.fluidbox end)
                    if ok_fb and fb_result then return fb_result end
                    local ok_gfb, gfb_result = pcall(function() return event.entity.get_fluidbox(1) end)
                    if ok_gfb and gfb_result then return gfb_result end
                    return nil
                end)
                if ok and result then fluidbox = result end
                if fluidbox then
                    fluid_temperature = try_read_temp(function() return fluidbox.get_temperature(1) end)
                    if fluid_temperature == nil then
                        fluid_temperature = try_read_temp(function() return fluidbox.temperature end)
                    end
                end
            end
        end

        local insert_data = { name = event.fluid, amount = event.amount }
        if fluid_temperature ~= nil then
            insert_data.temperature = fluid_temperature
        end
        ok = pcall(function() event.entity.insert_fluid(insert_data) end)

        if fluid_temperature ~= nil then
            local temp_set = false
            local ok0, _ = pcall(function()
                event.entity.set_fluid_temperature(fluid_temperature)
                return true
            end)
            if ok0 then temp_set = true end
            if not temp_set then
            local ok_s, _ = pcall(function()
                event.entity.set_fluid_segment_temperature(1, fluid_temperature)
                return true
            end)
            if ok_s then temp_set = true end
            end
            if not temp_set then
            local ok3, result3 = pcall(function()
                event.entity.set_fluidbox(1, { name = event.fluid, amount = event.amount, temperature = fluid_temperature })
                return true
            end)
            if ok3 then temp_set = true end
            end
            local function get_entity_fluidbox(ent)
                local ok, result = pcall(function()
                    local ok_fb, fb_result = pcall(function() return ent.fluidbox end)
                    if ok_fb and fb_result then return fb_result end
                    local ok_gfb, gfb_result = pcall(function() return ent.get_fluidbox(1) end)
                    if ok_gfb and gfb_result then return gfb_result end
                    return nil
                end)
                if ok then return result end
                return nil
            end
            if not temp_set then
                local fb = get_entity_fluidbox(event.entity)
                if fb and fb.set_temperature then
                    pcall(function() fb.set_temperature(1, fluid_temperature) end)
                    temp_set = true
                end
            end
            if not temp_set then
                local fb = get_entity_fluidbox(event.entity)
                if fb and type(fb) == "table" then
                    pcall(function() fb.temperature = fluid_temperature end)
                    temp_set = true
                end
            end
        end

        game.print("Sorry, you can't flush " .. math.floor(event.amount) .. " " .. event.fluid
            .. "! You must consume the fluid in the game.")
    end
end)
local function get_remaining_fluid_segment_capacity(entity, fluid, current_amount)
    for i = 1, entity.fluids_count do
        if entity.get_fluid_segment_fluid(i).name == fluid then
            local capacity = entity.get_fluid_segment_capacity(i)
            return capacity - current_amount - entity.get_fluid_capacity(i)
        end
    end
end

local function handle_pre_mine_event(entity, is_robot_mining)
    local fluid_contents = entity.get_fluid_contents()
    for fluid, amount in pairs(fluid_contents) do
        if is_flushing_disallowed(fluid, amount) then
            if not settings.global["pyhm-noflush-prevent-deconstruction"].value then
                return
            end
            if entity.type == "storage-tank" then
                local remaining_capacity = get_remaining_fluid_segment_capacity(entity, fluid, amount)
                if remaining_capacity > amount then
                    return
                end
                game.print(
                    "Sorry, you can't delete this storage tank when " .. math.floor(amount) .. " " .. fluid
                    .. " would be destroyed by doing so. You must consume the fluid in the game."
                )
                entity.cancel_deconstruction(entity.force, entity.last_user)
                if not is_robot_mining then
                    entity.clone({ position = entity.position })
                end
            end
        end
    end
    return true
end

script.on_event(defines.events.on_pre_player_mined_item, function(event)
    handle_pre_mine_event(event.entity, false)
end)

script.on_event(defines.events.on_robot_pre_mined, function(event)
    handle_pre_mine_event(event.entity, true)
end)

script.on_event(defines.events.on_space_platform_pre_mined, function(event)
    handle_pre_mine_event(event.entity, false)
end)