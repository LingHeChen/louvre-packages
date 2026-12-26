--!strict
-- This worker retains session state. Only short RPC frames cross the UI thread.
local host = require("@sdk/host")
local task = require("@sdk/task")
return function(params: any, progress: ((number) -> ())?)
    return async(function(): any
        local job = host.call("native.call", { package = "filekit", method = "start", params = params })
        local function cancel()
            host.call("native.call", { package = "filekit", method = "cancel", params = { id = job.id } })
        end
        task.onCancel(function() pcall(cancel) end)
        local ok, result = pcall(function(): any
            local last = -1
            while true do
                local reply = await(task.run("native.task", {
                    package = "filekit", method = "poll", params = { id = job.id },
                }))
                if reply.status == "done" then return reply.result end
                if reply.status == "error" then error(reply.error, 0) end
                local notify = progress
                if notify and reply.progress ~= last then
                    last = reply.progress
                    notify(last)
                end
                await(task.sleep(16))
            end
        end)
        if not ok then
            pcall(cancel)
            error(tostring(result), 0)
        end
        return result
    end)
end
