--!strict
-- A query owns a single result slot. Each instance lives in one task scope.
local task=require("@sdk/task")
local state=require("@sdk/state")
type Record = {key:string, value:any}
type Flight = {key:string, handle:task.Task<any>?}

local function whole(value:number, limit:number): number
    assert(value>=0 and value<=limit and value%1==0, "invalid query limit")
    return value
end

local function new(load:(string,number)->task.Task<any>, options:any?)
    assert(type(load)=="function","query.new expects a Task loader")
    local opt=options or {}
    local limit=whole(opt.maxEntries or 32,1024)
    local retries=whole(opt.retries or 0,8)
    local delay=whole(opt.retryDelayMs or 100,60000)
    local cache=state.new({} :: {Record})
    local active=state.new(nil :: Flight?)
    local closed=state.new(false)
    local result=state.new({status="idle"} :: any)
    local q={result=result}

    local function forget(key:string?): Record?
        local entries=cache:get()
        if not key then cache:set({}); return nil end
        for i,row in ipairs(entries) do
            if row.key==key then
                local copy=table.clone(entries)
                table.remove(copy,i)
                cache:set(copy)
                return row
            end
        end
        return nil
    end

    local function remember(key:string,value:any)
        if limit==0 then return end
        forget(key)
        local nextCache=table.clone(cache:get())
        if #nextCache>=limit then table.remove(nextCache,1) end
        table.insert(nextCache,{key=key,value=value})
        cache:set(nextCache)
    end

    function q:cancel(): boolean
        local old=active:get()
        if not old then return false end
        if old.handle then task.cancel(old.handle) end
        if active:get()==old then
            active:set(nil)
            result:set({key=old.key,status="cancelled"})
        end
        return true
    end

    local function request(key:string, force:boolean): task.Task<any>
        assert(not closed:get(),"query disposed")
        assert(type(key)=="string" and #key>0,"non-empty query key required")
        local old=active:get()
        if old and old.key==key and not force and old.handle and task.status(old.handle)=="pending" then
            return old.handle
        end
        q:cancel()
        if not force then
            local hit=forget(key)
            if hit then
                remember(key,hit.value)
                local snapshot={key=key,status="success",data=hit.value,cached=true}
                result:set(snapshot)
                return async(function() return snapshot end)
            end
        end
        local flight: Flight={key=key}
        active:set(flight)
        result:set({key=key,status="loading",attempt=1})
        local handle=async(function()
            task.onCancel(function()
                if active:get()==flight then
                    active:set(nil)
                    result:set({key=key,status="cancelled"})
                end
            end)
            for attempt=1,retries+1 do
                if attempt>1 then
                    if delay>0 then await(task.sleep(delay)) end
                    if active:get()~=flight then return nil end
                    result:set({key=key,status="loading",attempt=attempt})
                end
                local ok,value=pcall(function() return await(load(key,attempt)) end)
                if active:get()~=flight or task.cancelled() then return nil end
                if ok or attempt>retries then
                    active:set(nil)
                    if ok then remember(key,value) end
                    local snapshot: any={key=key,status=if ok then "success" else "error",attempt=attempt}
                    if ok then snapshot.data=value else snapshot.error=tostring(value) end
                    result:set(snapshot)
                    return snapshot
                end
            end
            return nil
        end)
        flight.handle=handle
        return handle
    end

    function q:fetch(key:string) return request(key,false) end
    function q:refresh()
        local key=result:get().key
        assert(key,"fetch a key before refreshing")
        return request(key,true)
    end
    function q:invalidate(key:string?)
        if not key or result:get().key==key then
            q:cancel()
            result:set({status="idle",key=result:get().key})
        end
        forget(key)
    end
    function q:dispose()
        if closed:get() then return end
        q:cancel()
        closed:set(true)
        cache:set({})
        result:set({status="idle"})
    end
    return table.freeze(q)
end

return {new=new}
