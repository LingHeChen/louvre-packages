--!strict
local ui = require("ui")
local http = require("http")
local env = require("env")
local query = require("query")
local task = require("task")
local app = require("app")

local api = assert(env.get("API_URL"))
local search = query.new(function(key: string, _attempt: number)
    return async(function(): string
        local response = await(http.get(api .. "/items", {query={key=key},timeout=10000}))
        assert(response.ok, "HTTP " .. response.status)
        return response.text
    end)
end, {maxEntries=8,retries=1,retryDelayMs=10})

local state = ui.state("待验证")
local function exercise()
    local first = search:fetch("old")
    assert(first == search:fetch("old"))
    -- The fixture releases "old" only after sending the newer response.
    assert(await(http.get(api .. "/ready", {timeout=8000})).ok)
    local current = await(search:fetch("current"))
    assert(current.data == "current-1" and task.status(first) == "cancelled")
    assert(await(http.get(api .. "/sent", {timeout=8000})).ok)
    assert(search.result:get().data == "current-1")
    assert(await(search:fetch("current")).cached)
    assert(await(search:refresh()).data == "current-2")
    search:invalidate("current")
    assert(await(search:fetch("current")).data == "current-3")
    local retry = await(search:fetch("retry"))
    assert(retry.attempt == 2 and retry.data == "retry-2")
    state:set("验证通过")
    assert(await(http.get(api .. "/done", {timeout=5000})).ok)
end

local function verify()
    async(function()
        local ok, problem = pcall(exercise)
        if not ok then print(tostring(problem)) end
        app.quit()
    end)
end

return ui.component{
    key="http-query",
    onMount=verify,
    onUnmount=function() search:dispose() end,
    render=function()
        return ui.Text{id="status", text=state}
    end,
}
