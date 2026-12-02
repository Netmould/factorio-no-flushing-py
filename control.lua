local serpent = require("serpent")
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
-- The flush event fires after the fluid is already removed, so we must
-- remember the temperature from before the flush. Only tanks the player
-- actually opens are cached (no full-world scan).
script.on_event(defines.events.on_gui_opened, function(event)
    if event.gui_type ~= defines.gui_type.entity then return end
    local entity = event.entity
    if not entity or not entity.valid then return end
    if not entity.unit_number then return end

    storage.tank_fluid_temps = storage.tank_fluid_temps or {}

    if entity.type ~= "storage-tank" then return end

    storage.tank_fluid_temps[entity.unit_number] = read_tank_heat(entity)
    local cached = storage.tank_fluid_temps[entity.unit_number]
    game.print("[pyHM] Cached temp=" .. tostring(cached) .. " for unit=" .. tostring(entity.unit_number))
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

-- Fluid retention system for pyHM.
-- Prevents destruction of certain fluids via flushing or tank mining,
-- and attempts to preserve fluid temperature when restoration occurs.
-- Uses pyHM runtime settings for configuration.

local function fluid_name_in_list(name, list_str)
    for item in string.gmatch(list_str, "([^,]+)") do
        if item == name then
            return true
        end
    end
    return false
end

local ALLOWED_FLUID_LIST = "water,steam"

local function fluid_is_protected(fluid_name)
    local block_common = settings.global["pyhm-noflush-block-steam-water"].value
    if block_common and (fluid_name == "steam" or fluid_name == "water") then
        return true
    end
    return not fluid_name_in_list(fluid_name, ALLOWED_FLUID_LIST)
end

local function block_fluid_operation(fluid_name, amount)
    if not fluid_is_protected(fluid_name) then
        return false
    end
    local limit = settings.global["pyhm-noflush-allowed-flushable-amount"].value
    return amount > limit
end

local function read_tank_heat(entity)
    -- Debug: bracket access LuaFluidBox[1]
    local ok_idx, idx_val = pcall(function()
        local fb = entity.fluidbox
        if fb and fb[1] then
            game.print("[pyHM] fluidbox[1]=" .. serpent.block(fb[1]))
            return fb[1].temperature
        end
        return nil
    end)
    if ok_idx and idx_val ~= nil then
        game.print("[pyHM] HOT: fluidbox[1].temperature=" .. tostring(idx_val))
        return idx_val
    end

    local fetchers = {
        function() return entity.get_fluid_segment_temperature(1) end,
        function() return entity.get_fluid_segment_temperature() end,
        function()
            local data = entity.get_fluid_segment_contents(1)
            if type(data) == "table" then return data.temperature end
            return nil
        end,
        function() return entity.get_fluid_temperature(1) end,
        function() return entity.get_fluid_temperature() end,
        function() return entity.fluid_temperature end,
        function() return entity.temperature end,
    }

    for _, fetch in ipairs(fetchers) do
        local ok, value = pcall(fetch)
        if ok and value ~= nil then
            game.print("[pyHM] HOT: found via API=" .. tostring(fetch))
            return value
        end
    end

    local box = nil
    local ok_box, box_result = pcall(function()
        local ok_fb, fb = pcall(function() return entity.fluidbox end)
        if ok_fb and fb then return fb end
        local ok_gfb, gfb = pcall(function() return entity.get_fluidbox(1) end)
        if ok_gfb and gfb then return gfb end
        return nil
    end)
    if ok_box and box_result then box = box_result end

    if box then
        local ok_t, t_val = pcall(function() return box.get_temperature(1) end)
        if ok_t and t_val ~= nil then
            game.print("[pyHM] HOT: fluidbox.get_temperature(1)=" .. tostring(t_val))
            return t_val
        end
        local ok_prop, t_prop = pcall(function() return box.temperature end)
        if ok_prop and t_prop ~= nil then
            game.print("[pyHM] HOT: fluidbox.temperature=" .. tostring(t_prop))
            return t_prop
        end
    end

    game.print("[pyHM] COLD: no temperature API returned a value for unit=" .. tostring(entity.unit_number))
    return nil
end
script.on_event(defines.events.on_player_flushed_fluid, function(event)
    if not block_fluid_operation(event.fluid, event.amount) then return end

    local heat = nil
    local heat_source = "none"
    if event.temperature then
        heat = event.temperature
        heat_source = "event"
    end
    if not heat and event.entity and event.entity.unit_number then
        heat = storage.tank_fluid_temps and storage.tank_fluid_temps[event.entity.unit_number]
        if heat then heat_source = "cache" end
    end
    if not heat then
        heat = read_tank_heat(event.entity)
        if heat then heat_source = "direct" end
    end
    game.print("[pyHM] Flush: fluid=" .. event.fluid .. " amount=" .. math.floor(event.amount) .. " temp=" .. tostring(heat) .. " source=" .. heat_source)

    local insert_payload = { name = event.fluid, amount = event.amount }
    if heat then
        insert_payload.temperature = heat
    end
    pcall(function() event.entity.insert_fluid(insert_payload) end)

    if heat then
        local applied = false

        local ok_direct, _ = pcall(function()
            event.entity.set_fluid_temperature(heat)
            return true
        end)
        if ok_direct then applied = true end

        if not applied then
            local ok_seg, _ = pcall(function()
                event.entity.set_fluid_segment_temperature(1, heat)
                return true
            end)
            if ok_seg then applied = true end
        end

        if not applied then
            local ok_box_set, _ = pcall(function()
                event.entity.set_fluidbox(1, { name = event.fluid, amount = event.amount, temperature = heat })
                return true
            end)
            if ok_box_set then applied = true end
        end

        if not applied then
            local fb = nil
            local ok_fb, fb_result = pcall(function()
                local ok_x, x = pcall(function() return event.entity.fluidbox end)
                if ok_x and x then return x end
                local ok_y, y = pcall(function() return event.entity.get_fluidbox(1) end)
                if ok_y and y then return y end
                return nil
            end)
            if ok_fb and fb_result then fb = fb_result end

            if fb then
                if fb.set_temperature then
                    pcall(function() fb.set_temperature(1, heat) end)
                    applied = true
                elseif type(fb) == "table" then
                    pcall(function() fb.temperature = heat end)
                    applied = true
                end
            end
        end
    end

    game.print("Sorry, you can't flush " .. math.floor(event.amount) .. " " .. event.fluid
        .. "! You must consume the fluid in the game.")
end)
local function tank_free_space(entity, fluid_name, current_amount)
    for index = 1, entity.fluids_count do
        if entity.get_fluid_segment_fluid(index).name == fluid_name then
            local capacity = entity.get_fluid_segment_capacity(index)
            return capacity - current_amount - entity.get_fluid_capacity(index)
        end
    end
    return 0
end

local function prevent_tank_mining(entity, is_by_robot)
    local contents = entity.get_fluid_contents()
    for fluid_name, amount in pairs(contents) do
        if block_fluid_operation(fluid_name, amount) then
            if not settings.global["pyhm-noflush-prevent-deconstruction"].value then
                return
            end
            if entity.type == "storage-tank" then
                local free = tank_free_space(entity, fluid_name, amount)
                if free > amount then
                    return
                end
                game.print(
                    "Sorry, you can't delete this storage tank when " .. math.floor(amount) .. " " .. fluid_name
                    .. " would be destroyed by doing so. You must consume the fluid in the game."
                )
                entity.cancel_deconstruction(entity.force, entity.last_user)
                if not is_by_robot then
                    entity.clone({ position = entity.position })
                end
            end
        end
    end
end

script.on_event(defines.events.on_pre_player_mined_item, function(event)
    prevent_tank_mining(event.entity, false)
end)

script.on_event(defines.events.on_robot_pre_mined, function(event)
    prevent_tank_mining(event.entity, true)
end)

script.on_event(defines.events.on_space_platform_pre_mined, function(event)
    prevent_tank_mining(event.entity, false)
end)