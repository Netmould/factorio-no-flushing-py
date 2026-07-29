local function str_is_in_comma_sep_str(inputstr, comma_sep_str)
    local t = {}
    for str in string.gmatch(comma_sep_str, "([^\\,]+)") do
        if str == inputstr then
            return true
        end
        -- game.print(serpent.block(t))
    end
    return false
end

local function is_nonflushable_fluid(fluid_str)
    if settings.global["noflush_use-blocklist"] then
        return not str_is_in_comma_sep_str(fluid_str, settings.global["noflush_flushable-fluids"].value)
    else
        return str_is_in_comma_sep_str(fluid_str, settings.global["noflush_nonflushable-fluids"].value)
    end
end

local function increment_lifetime_flushes()
    if storage.lifetime_flushes then
        storage.lifetime_flushes = storage.lifetime_flushes + 1
    else
        storage.lifetime_flushes = 1
    end
    if storage.lifetime_flushes == math.floor(settings.global["noflush_max-lifetime-flushes"].value / 2) then
        game.print("You've used half your lifetime flushes... Be careful.", { color = { 1, 0, 0, 1 } })
    end
end

script.on_init(function()
    storage["unmineable_entities"] = {}
end)

script.on_event(
    defines.events.on_player_flushed_fluid,
    function (event)
        if event.amount > settings.global["noflush_allowed-flushable-amount"].value
            and is_nonflushable_fluid(event.fluid) then
            local remaining_amount = event.amount
            local i = 1
            remaining_amount = event.entity.insert_fluid({ name = event.fluid, amount = remaining_amount })
            if remaining_amount > 0 then
                -- add_fluid_to_all_neighbors_recursively(event.entity, event.fluid, remaining_amount)
            end
            -- event.entity.get_fluid_box_linked_connection()
            game.print("Sorry, you can't flush that much " .. event.fluid .. "! Flushable amount: "..settings.global["noflush_allowed-flushable-amount"].value)
        else
            if event.amount > 10 then
                increment_lifetime_flushes()
            end
        end
    end
)

local function handle_pre_mine_event(entity) 
        local fluid_contents = entity.get_fluid_contents()
    local should_be_unmineable = false
    for fluid, amount in pairs(fluid_contents) do
        if amount > settings.global["noflush_allowed-flushable-amount"].value and is_nonflushable_fluid(fluid) then
            if entity.minable and entity.type == "storage-tank" then
                game.print("Sorry, you can't delete "..serpent.block(entity).." with that much " .. fluid .. " still in it.")
                local surface = entity.surface
                -- entity.cancel_deconstruction()

                surface.clone_entities({entities = {entity}, destination_offset={0,0}})
                
                -- assert(not entity.minable)
                should_be_unmineable = true
                storage["unmineable_entities"][entity.name] = true
            end
        else
            if amount > 10 then
                increment_lifetime_flushes()
            end
        end
    end
end

script.on_event(defines.events.on_pre_player_mined_item, function (event)
    local player = game.get_player(event.player_index)    
event.entity.cancel_deconstruction(event.entity.force, player)
    
handle_pre_mine_event(event.entity)
end)

script.on_event(defines.events.on_robot_pre_mined, function (event)
    event.entity.cancel_deconstruction(event.robot.force, event.robot.last_user)
    
handle_pre_mine_event(event.entity)
end)

script.on_event(defines.events.on_space_platform_pre_mined, function (event)
    event.entity.cancel_deconstruction(event.entity.force, event.entity.last_user)
    
handle_pre_mine_event(event.entity)

end)

