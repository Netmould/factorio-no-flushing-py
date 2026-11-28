local function str_is_in_comma_sep_str(inputstr, comma_sep_str)
    local t = {}
    for str in string.gmatch(comma_sep_str, "([^\\,]+)") do
        if str == inputstr then
            return true
        end
    end
    return false
end

local function is_nonflushable_fluid(fluid_str)
    return not str_is_in_comma_sep_str(fluid_str, settings.global["noflush_flushable-fluids"].value)
end

local function lifetime_flushes_remaining()
    if settings.global["noflush_max-lifetime-flushes"].value == 0 then return true end
    return storage["lifetime_flushes"] <= settings.global["noflush_max-lifetime-flushes"].value
end
local function is_flushing_disallowed(fluid_str, amount)
    local fluid_is_nonflushable = is_nonflushable_fluid(fluid_str)
    if settings.global["noflush_pyhm_block_steam_water"] then
        if fluid_str == "steam" or fluid_str == "water" then
            fluid_is_nonflushable = true
        end
    end
    return fluid_is_nonflushable
        and (amount > settings.global["noflush_allowed-flushable-amount"].value
            or (amount > 10 and not lifetime_flushes_remaining()))
end

local function increment_lifetime_flushes()
    if settings.global["noflush_max-lifetime-flushes"].value == 0 then return end
    if not storage["lifetime_flushes"] then
        storage["lifetime_flushes"] = 1
    else
        storage["lifetime_flushes"] = storage["lifetime_flushes"] + 1
    end
    if storage["lifetime_flushes"] == math.floor(settings.global["noflush_max-lifetime-flushes"].value / 2) then
        game.print("You've used half your lifetime flushes... Be careful.", { color = { 1, 0, 0, 1 } })
    end
end

script.on_init(function ()
    storage["lifetime_flushes"] = 0
end)

script.on_event(defines.events.on_player_flushed_fluid, function (event)
    if is_flushing_disallowed(event.fluid, event.amount) then
        local remaining_amount = event.amount
        local fluid_temperature = event.entity.get_fluid_temperature()
        remaining_amount = event.entity.insert_fluid({ name = event.fluid, amount = remaining_amount })
        if event.entity.set_fluid_temperature then
            event.entity.set_fluid_temperature(fluid_temperature)
        end
        game.print("Sorry, you can't flush " ..math.floor(event.amount) .." " .. event.fluid.. "! You must consume the fluid in the game.")
    else
        if event.amount > 10 then
            increment_lifetime_flushes()
        end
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
            if entity.type == "storage-tank" then
                local remaining_capacity = get_remaining_fluid_segment_capacity(entity, fluid, amount)
                if remaining_capacity > amount then
                    -- fluid will drain to other storage, so this is OK
                    return
                end
                game.print(
                    "Sorry, you can't delete " .. serpent.block(entity) .. " when "..math.floor(amount).." ".. fluid
                        .. "  would be destroyed by doing so. You must consume the fluid in the game."
                )
                entity.cancel_deconstruction(entity.force, entity.last_user)
                if not is_robot_mining then
                    entity.clone({ position = entity.position })
                end
            end
        else
            if amount > 10 then
                increment_lifetime_flushes()
            end
        end
    end
    return true
end

script.on_event(defines.events.on_pre_player_mined_item, function (event)
    handle_pre_mine_event(event.entity, false)
end)

script.on_event(defines.events.on_robot_pre_mined, function (event)
    handle_pre_mine_event(event.entity, true)
end)

script.on_event(defines.events.on_space_platform_pre_mined, function (event)
    handle_pre_mine_event(event.entity, false)
end)
