--!strict
local state = require("@sdk/state")
local task = require("@sdk/task")
type Storage = {
    get: (string, any?) -> task.Task<any>,
    set: (string, any) -> task.Task<boolean>,
    delete: (string) -> task.Task<boolean>,
}
type Options = { key: string, fields: {string}?, version: number? }

-- The adapter is supplied explicitly. No implicit disk access, network service,
-- or shared pending task across components with different task owners.
return function(model: any, storage: Storage, options: Options)
    assert(type(storage.get) == "function" and type(storage.set) == "function"
        and type(storage.delete) == "function", "expected a storage adapter")
    local key, version = options.key, options.version or 1
    assert(type(key) == "string" and string.find(key, "%S"), "missing storage key")
    assert(type(version) == "number" and version > 0 and version % 1 == 0, "invalid schema version")
    local fields: {[string]: boolean} = {}
    local snapshot = model:snapshot()
    if options.fields ~= nil then
        local names = options.fields
        assert(type(names) == "table" and getmetatable(names) == nil, "expected a field list")
        local n = 0
        for index, name in pairs(names) do
            assert(type(index) == "number" and index >= 1 and index % 1 == 0 and index <= #names, "invalid field list")
            assert(type(name) == "string" and snapshot[name] ~= nil and not fields[name], "unknown or duplicate field")
            fields[name] = true
            n += 1
        end
        assert(n > 0 and n == #names, "expected a non-empty field list")
    else
        for name in pairs(snapshot) do fields[name] = true end
    end

    local pending = state.new(false)
    local function perform(work: () -> boolean)
        assert(model:active(), "disposed store")
        assert(not pending:get(), "persistence is busy")
        pending:set(true)
        return async(function()
            task.onCancel(function() pending:set(false) end)
            local ok, value = pcall(work)
            pending:set(false)
            if not ok then error(value, 0) end
            return value
        end)
    end
    local actions = { busy = state.computed(function() return pending:get() end) }
    function actions:save()
        local data = model:snapshot()
        local values: {[string]: any} = {}
        for name in pairs(fields) do values[name] = data[name] end
        return perform(function()
            return await(storage.set(key, { version = version, values = values }))
        end)
    end
    function actions:clear()
        return perform(function()
            return await(storage.delete(key))
        end)
    end
    function actions:load()
        local revision = model:revision()
        return perform(function()
            local data: any = await(storage.get(key))
            if data == nil or not model:active() or model:revision() ~= revision then return false end
            assert(type(data) == "table" and data.version == version and type(data.values) == "table",
                "unsupported store snapshot")
            local values: {[string]: any} = data.values
            local patch: {[string]: any} = {}
            for name in pairs(fields) do
                assert(values[name] ~= nil, "missing stored field: " .. name)
                patch[name] = values[name]
            end
            model:patch(patch)
            return true
        end)
    end
    return table.freeze(actions)
end
