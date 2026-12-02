require "scripts.composite-entity"

local function init()
    storage.composite_entities = storage.composite_entities or {}
    storage.pyhm_restore_tanks = storage.pyhm_restore_tanks or {}
    storage.coal_plants = storage.coal_plants or {}
    storage.pyhm_temps = storage.pyhm_temps or {}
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

-- BFS snapshot of the entire connected fluid system temperature when a player
-- opens any entity GUI. Factorio 2.1 stores fluid temperature per-segment,
-- so we crawl get_fluid_connections to map every connected entity's fluids
-- and temperatures before the flush event removes them.
-- Snapshot connected fluid entities when a player opens any fluid GUI.
-- Uses get_fluid_box_pipe_connections and stays strictly within matching fluids
-- so it doesn't cross through multi-fluid machines into the entire base.
local function snapshot_fluid_system(player_index, start_entity)
    if not (start_entity and start_entity.valid) then return end

    storage.pyhm_temps = storage.pyhm_temps or {}
    storage.pyhm_temps[player_index] = {
        by_unit = {},
        fallback = {},
        snapshots = {},
    }

    local data = storage.pyhm_temps[player_index]
    local visited = {}
    local queue = { start_entity }
    local head = 1

    if start_entity.unit_number then
        visited[start_entity.unit_number] = true
    end

    local target_fluids = {}
    for i = 1, (start_entity.fluids_count or 0) do
        local ok, f = pcall(function() return start_entity.get_fluid(i) end)
        if ok and f and f.name then
            target_fluids[f.name] = true
        end
    end

    while not (head > #queue) and not (head > 25000) do
        local curr = queue[head]
        head = head + 1

        if curr and curr.valid then
            local count = curr.fluids_count or 0
            local unit_temps = {}
            local has_target_fluid = (curr == start_entity)
            local has_foreign_fluid = false

            for i = 1, count do
                local ok, f = pcall(function() return curr.get_fluid(i) end)
                if ok and f and f.name then
                    if not next(target_fluids) or target_fluids[f.name] then
                        has_target_fluid = true
                        if f.temperature then
                            unit_temps[f.name] = f.temperature
                            if not data.fallback[f.name] then
                                data.fallback[f.name] = f.temperature
                            end
                        end
                        if f.amount and f.amount > 0 then
                            data.snapshots[#data.snapshots + 1] = {
                                entity = curr,
                                name = f.name,
                                amount = f.amount,
                                temperature = f.temperature,
                            }
                        end
                    else
                        has_foreign_fluid = true
                    end
                end
            end

            if curr.unit_number and next(unit_temps) then
                data.by_unit[curr.unit_number] = unit_temps
            end

            if has_target_fluid or not has_foreign_fluid then
                for i = 1, count do
                    local ok_conns, conns = pcall(function() return curr.get_fluid_box_pipe_connections(i) end)
                    if ok_conns and conns then
                        for _, conn in pairs(conns) do
                            local neighbor = conn.target
                            if neighbor and neighbor.valid then
                                local uid = neighbor.unit_number
                                if uid and not visited[uid] then
                                    visited[uid] = true
                                    queue[#queue + 1] = neighbor
                                end
                            end
                        end
                    end
                end
            end
        end
    end
end



-- Cache storage tank fluid temperature when the player opens its GUI.
-- The flush event fires after the fluid is already removed, so we must
-- remember the temperature from before the flush. Only tanks the player
-- actually opens are cached (no full-world scan).
script.on_event(defines.events.on_gui_opened, function(event)
    if not settings.global["pyhm-noflush-enabled"].value then return end
    if event.gui_type ~= defines.gui_type.entity then return end
    local entity = event.entity
    if not entity or not entity.valid then return end
    if not entity.unit_number then return end
    if (entity.fluids_count or 0) == 0 then return end

    snapshot_fluid_system(event.player_index, entity)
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

local ALLOWED_FLUIDS = {
    water = true,
    steam = true,
}

local function fluid_is_protected(fluid_name)
    local block_common = settings.global["pyhm-noflush-block-steam-water"].value
    if block_common and ALLOWED_FLUIDS[fluid_name] then
        return true
    end
    return not ALLOWED_FLUIDS[fluid_name]
end

local function block_fluid_operation(fluid_name, amount)
    if not fluid_is_protected(fluid_name) then
        return false
    end
    local limit = settings.global["pyhm-noflush-allowed-flushable-amount"].value
    return amount > limit
end

script.on_event(defines.events.on_player_flushed_fluid, function(event)
    if not settings.global["pyhm-noflush-enabled"].value then return end
    if not block_fluid_operation(event.fluid, event.amount) then return end

    local entity = event.entity
    if not (entity and entity.valid) then return end

    local cache = storage.pyhm_temps and storage.pyhm_temps[event.player_index]
    local fallback_heat = cache and cache.fallback and cache.fallback[event.fluid]

    -- 1. Restore exact pre-flush amounts & temperatures from the snapshot for any entity that is now empty/lower
    if cache and cache.snapshots then
        for _, snap in ipairs(cache.snapshots) do
            if snap.name == event.fluid and snap.entity and snap.entity.valid then
                local current = snap.entity.get_fluid_count(event.fluid)
                local missing = snap.amount - current
                if missing > 0.1 then
                    local payload = { name = event.fluid, amount = missing }
                    if snap.temperature then
                        payload.temperature = snap.temperature
                    end
                    pcall(function() snap.entity.insert_fluid(payload) end)
                end
            end
        end
    end

    -- 2. Fallback: if the clicked entity is still missing fluid (e.g., flushed without snapshot), insert directly
    if entity.get_fluid_count(event.fluid) < 0.1 then
        local heat = fallback_heat
        if cache and entity.unit_number and cache.by_unit[entity.unit_number] then
            heat = cache.by_unit[entity.unit_number][event.fluid] or fallback_heat
        end
        local payload = { name = event.fluid, amount = event.amount }
        if heat then
            payload.temperature = heat
        end
        pcall(function() entity.insert_fluid(payload) end)
    end

    local player = game.get_player(event.player_index)
    if player then
        player.print("Sorry, you can't flush " .. math.floor(event.amount) .. " " .. event.fluid
            .. "! You must consume the fluid in the game.")
    end
end)



local function tank_free_space(entity, fluid_name, current_amount)
    for index = 1, (entity.fluids_count or 0) do
        local seg_fluid = entity.get_fluid_segment_fluid(index)
        if seg_fluid and seg_fluid.name == fluid_name then
            local capacity = entity.get_fluid_segment_capacity(index)
            return capacity - current_amount - entity.get_fluid_capacity(index)
        end
    end
    return 0
end

local function capture_entity_fluids(entity)
    local saved = {}
    for i = 1, (entity.fluids_count or 0) do
        local ok, f = pcall(function() return entity.get_fluid(i) end)
        if ok and f and f.name and f.amount and f.amount > 0 then
            saved[#saved + 1] = {
                name = f.name,
                amount = f.amount,
                temperature = f.temperature,
            }
        end
    end
    return saved
end

local function prevent_tank_mining(entity, player_index, is_by_robot)
    if not (entity and entity.valid and entity.type == "storage-tank") then return end
    if not settings.global["pyhm-noflush-prevent-deconstruction"].value then return end

    local contents = entity.get_fluid_contents()
    local blocked_fluid = nil
    local blocked_amount = 0

    for fluid_name, amount in pairs(contents) do
        if block_fluid_operation(fluid_name, amount) then
            local free = tank_free_space(entity, fluid_name, amount)
            if not (free > amount) then
                blocked_fluid = fluid_name
                blocked_amount = amount
                break
            end
        end
    end

    if not blocked_fluid then return end

    if is_by_robot then
        entity.cancel_deconstruction(entity.force, entity.last_user)
        return
    end

    local player = player_index and game.get_player(player_index)
    if player then
        player.print(
            "Sorry, you can't delete this storage tank when " .. math.floor(blocked_amount) .. " " .. blocked_fluid
            .. " would be destroyed by doing so. You must consume the fluid in the game."
        )
    end

    storage.pyhm_restore_tanks = storage.pyhm_restore_tanks or {}
    storage.pyhm_restore_tanks[#storage.pyhm_restore_tanks + 1] = {
        surface = entity.surface,
        name = entity.name,
        position = entity.position,
        direction = entity.direction,
        force = entity.force,
        quality = entity.quality,
        fluids = capture_entity_fluids(entity),
        player_index = player_index,
    }
end

script.on_event(defines.events.on_tick, function()
    local queue = storage.pyhm_restore_tanks
    if not queue then return end
    if #queue == 0 then return end

    storage.pyhm_restore_tanks = {}
    for _, data in ipairs(queue) do
        if data.surface and data.surface.valid then
            local player = data.player_index and game.get_player(data.player_index)
            if player and player.valid then
                local removed = player.remove_item({
                    name = data.name,
                    count = 1,
                    quality = data.quality,
                })
                if removed == 0 and player.cursor_stack and player.cursor_stack.valid_for_read
                    and player.cursor_stack.name == data.name then
                    player.cursor_stack.count = player.cursor_stack.count - 1
                end
            end

            local restored = data.surface.create_entity({
                name = data.name,
                position = data.position,
                direction = data.direction,
                force = data.force,
                quality = data.quality,
                create_build_effect_smoke = false,
            })

            if restored and restored.valid then
                for _, fluid in ipairs(data.fluids) do
                    pcall(function() restored.insert_fluid(fluid) end)
                end
            end
        end
    end
end)

script.on_event(defines.events.on_pre_player_mined_item, function(event)
    if not settings.global["pyhm-noflush-enabled"].value then return end
    prevent_tank_mining(event.entity, event.player_index, false)
end)

script.on_event(defines.events.on_robot_pre_mined, function(event)
    if not settings.global["pyhm-noflush-enabled"].value then return end
    prevent_tank_mining(event.entity, nil, true)
end)

script.on_event(defines.events.on_space_platform_pre_mined, function(event)
    if not settings.global["pyhm-noflush-enabled"].value then return end
    prevent_tank_mining(event.entity, nil, true)
end)
