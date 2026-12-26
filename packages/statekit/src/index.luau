--!strict
local state = require("@sdk/state")
local data = require("./data")
local persist = require("./persist")
type Values = {[string]: any}
type Field = { signal: state.State<any>, initial: any, prepare: (any) -> any }

local function checkName(name: string)
    assert(type(name) == "string" and name:find("%S") and not name:find(":", 1, true),
        "expected a non-empty name without ':'")
end

type Signal = (string, any, ((any) -> boolean)?) -> state.State<any>

local function make(scope: any, setup: (any) -> any, signal: Signal, remove: () -> ())
    local fields: {[string]: Field} = {}
    local live, serial = state.new(true), state.new(0)
    local building = true
    local function active()
        assert(live:get(), "disposed store")
    end
    local function write(changes: Values, reset: boolean)
        active()
        local changed = false
        state.batch(function()
            for name, value in pairs(changes) do
                local target = fields[name].signal
                if not rawequal(target:get(), value) then
                    target:set(value)
                    changed = true
                end
            end
            if changed or reset then serial:set(serial:get() + 1) end
        end)
    end

    local ctx = { scope = scope }
    function ctx:state(name: string, value: any, validate: ((any) -> boolean)?)
        assert(building, "declare fields during setup")
        checkName(name)
        assert(not fields[name], "duplicate field: " .. name)
        local expected = type(value)
        local function prepare(nextValue: any)
            assert(type(nextValue) == expected, "incorrect field type: " .. name)
            local frozen = data(nextValue)
            if validate then assert(validate(frozen) == true, "invalid field: " .. name) end
            return frozen
        end
        local initial = prepare(value)
        local source = signal(name, initial, validate)
        fields[name] = { signal = source, initial = initial, prepare = prepare }
        return table.freeze({
            get = function()
                active()
                return source:get()
            end,
            set = function(_: any, nextValue: any)
                active()
                if not rawequal(nextValue, source:get()) then
                    write({ [name] = prepare(nextValue) }, false)
                end
            end,
        })
    end
    function ctx:computed(fn: () -> any)
        assert(building and type(fn) == "function", "declare getters during setup")
        return state.computed(function()
            active()
            return fn()
        end)
    end

    local exports = setup(table.freeze(ctx))
    building = false
    assert(type(exports) == "table" and getmetatable(exports) == nil, "setup must return a plain table")
    local snapshot = state.computed(function()
        local result: Values = {}
        for name, field in pairs(fields) do result[name] = field.signal:get() end
        return table.freeze(result)
    end)
    local model: any = {}
    function model:active() return live:get() end
    function model:revision() active(); return serial:get() end
    function model:snapshot() active(); return snapshot:get() end
    function model:patch(changes: Values)
        active()
        assert(type(changes) == "table" and getmetatable(changes) == nil, "expected a patch table")
        local prepared: Values = {}
        -- Validate the entire patch before committing any field, even if
        -- the caller catches a validation error inside an event.
        for name, nextValue in pairs(changes) do
            local field = assert(fields[name], "unknown field: " .. tostring(name))
            if not rawequal(nextValue, field.signal:get()) then
                prepared[name] = field.prepare(nextValue)
            end
        end
        write(prepared, false)
    end
    function model:reset()
        local defaults: Values = {}
        for name, field in pairs(fields) do defaults[name] = field.initial end
        write(defaults, true)
    end
    function model:subscribe(fn: (Values, Values?) -> (), immediate: boolean?)
        active()
        assert(type(fn) == "function", "expected a subscriber")
        -- The VM owns this watcher in the caller's component scope. Avoid a
        -- store-wide strong list that would keep departed pages alive.
        local stop: () -> ()
        stop = state.watch(function(): any
            if live:get() then return snapshot:get() end
            return nil
        end, function(nextValue: any, previous: any)
            if nextValue == nil then stop(); return end
            -- Rollback or a change undone in the same transaction can
            -- rematerialize an equivalent snapshot. Compare the immutable
            -- field values before invoking a user's persistence or effect.
            if previous then
                for name, value in pairs(nextValue) do
                    if not rawequal(value, previous[name]) then
                        fn(nextValue, previous)
                        return
                    end
                end
            else
                fn(nextValue, nil)
            end
        end, immediate)
        return stop
    end
    function model:dispose()
        if not live:get() then return end
        -- A named scalar remains registered with the VM for hot reload.
        -- A disposed model must not revive its old values on the next edit.
        model:reset()
        live:set(false)
        remove()
    end
    for key, value in pairs(exports) do
        assert(type(key) == "string" and model[key] == nil, "reserved or invalid store member: " .. tostring(key))
        model[key] = value
    end
    return table.freeze(model)
end

local function scope(namespace: string?)
    if namespace ~= nil then checkName(namespace) end
    local registry = state.new({} :: Values)
    local hot = state.new({} :: Values)
    local alive = state.new(true)
    local building: {[string]: boolean} = {}
    local owner: any = {}
    -- The VM imports named scalars after setup and before it runs startup
    -- tasks. Recheck just the imported values against the new code once,
    -- before the first render, without keeping a permanent watcher.
    local restore: {[string]: () -> ()}? = nil
    if namespace then
        restore = {}
        async(function()
            local checks = restore
            restore = nil
            if checks and alive:get() then
                for _, check in pairs(checks) do check() end
            end
        end)
    end
    local function lookup()
        assert(alive:get(), "disposed scope")
        return registry:get()
    end
    function owner:_use(id: string, token: {}, setup: (any) -> any)
        local entries = state.untrack(lookup)
        if entries[id] then
            assert(entries[id].token == token, "duplicate store id: " .. id)
            return entries[id].model
        end
        assert(not building[id], "circular store setup: " .. id)
        local function signal(name: string, initial: any, validate: ((any) -> boolean)?): state.State<any>
            if not namespace or type(initial) == "table" then return state.new(initial) end
            local key = "statekit:" .. namespace .. ":" .. id .. ":" .. name
            local all = hot:get()
            local cell = all[key]
            if cell then
                cell:set(initial)
            else
                cell = state.new(initial, key)
                local nextHot = table.clone(all)
                nextHot[key] = cell
                hot:set(nextHot)
            end
            local checks = restore
            if checks and validate then
                local check = validate
                checks[key] = function()
                    local current = cell:get()
                    if current == initial then return end
                    local ok, allowed = pcall(check, current)
                    if not ok or allowed ~= true then cell:set(initial) end
                end
            elseif checks then
                checks[key] = nil
            end
            return cell
        end
        local function remove()
            local nextEntries = table.clone(lookup())
            nextEntries[id] = nil
            registry:set(nextEntries)
        end
        building[id] = true
        local ok, model = pcall(make, owner, setup, signal, remove)
        building[id] = nil
        if not ok then error(model, 0) end
        -- A setup can instantiate another definition in the same scope.
        local nextEntries = table.clone(lookup())
        nextEntries[id] = {token = token, model = model}
        registry:set(nextEntries)
        return model
    end
    function owner:reset()
        state.batch(function()
            for _, entry in pairs(lookup()) do entry.model:reset() end
        end)
    end
    function owner:dispose()
        if not alive:get() then return end
        for _, entry in pairs(lookup()) do entry.model:dispose() end
        alive:set(false)
    end
    return table.freeze(owner)
end

-- One module instance per Louvre VM. Tests, documents and nested workspaces
-- can request an independent scope and pass it to every use function.
local root = scope()
local function define(id: string, setup: (any) -> any)
    checkName(id)
    assert(type(setup) == "function", "expected a store setup")
    local token = {}
    return function(owner: any?)
        return (owner or root):_use(id, token, setup)
    end
end

return table.freeze({ scope = scope, define = define, persist = persist })
