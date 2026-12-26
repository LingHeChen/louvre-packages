--!strict
local task=require("@sdk/task")
local state=require("@sdk/state")
type Values={[string]:any}
type Rule=(any,Values)->string?

local function new(initial:Values,rules:{[string]:Rule}?)
    local schema: {[string]:Rule}=table.freeze(table.clone(rules or {}))
    local defaults=table.freeze(table.clone(initial))
    local base=state.new(defaults)
    local current=state.new(defaults)
    local touched=state.new({} :: {[string]:boolean})
    local pending=state.new(nil :: any)
    local failure=state.new(nil :: string?)
    local models: Values={}

    for key,rule in pairs(schema) do
        assert(defaults[key]~=nil and type(rule)=="function","invalid field validator: "..key)
    end
    local problems=state.computed(function()
        local values=current:get()
        local errors: {[string]:string}={}
        for name,rule in pairs(schema) do
            local errorText=rule(values[name],values)
            if errorText then
                assert(type(errorText)=="string" and #errorText>0,"expected a validation message")
                errors[name]=errorText
            end
        end
        return table.freeze(errors)
    end)
    local dirty=state.computed(function()
        local saved=base:get()
        for name,value in pairs(current:get()) do
            if saved[name]~=value then return true end
        end
        return false
    end)
    local form={
        dirty=dirty,submitting=state.computed(function() return pending:get()~=nil end),
        failure=failure, valid=state.computed(function() return next(problems:get())==nil end),
    }
    function form:values() return current:get() end
    function form:set(name:string,value:any)
        assert(defaults[name]~=nil and type(defaults[name])==type(value),"unknown field or wrong value type: "..name)
        local copy=table.clone(current:get())
        copy[name]=value
        local changed=table.clone(touched:get())
        changed[name]=true
        state.batch(function()
            current:set(table.freeze(copy))
            touched:set(changed)
            failure:set(nil)
        end)
    end
    for name,value in pairs(defaults) do
        assert(type(name)=="string" and #name>0,"invalid field key")
        assert(type(value)=="string" or type(value)=="number" or type(value)=="boolean","expected scalar form values")
        models[name]=table.freeze({
            get=function() return current:get()[name] end,
            set=function(_:any,item:any) form:set(name,item) end,
        })
    end
    function form:field(name:string)
        assert(models[name],"unknown field: "..name)
        return models[name]
    end
    function form:error(name:string): string?
        assert(models[name],"unknown field: "..name)
        return if touched:get()[name] then problems:get()[name] else nil
    end
    function form:validate(): boolean
        local all: {[string]:boolean}={}
        for name in pairs(models) do all[name]=true end
        touched:set(all)
        return next(problems:get())==nil
    end
    function form:cancel()
        local active=pending:get()
        if active then
            if active.handle then task.cancel(active.handle) end
            pending:set(nil)
        end
    end
    function form:reset()
        form:cancel()
        state.batch(function()
            current:set(base:get())
            touched:set({})
            failure:set(nil)
        end)
    end
    -- The submission callback runs in an async scope and may await. Only
    -- acknowledge its snapshot, never an edit that arrived during the save.
    function form:submit(save:(Values)->()):task.Task<boolean>?
        if pending:get() or not form:validate() then return nil end
        local snapshot=current:get()
        local job: any={}
        pending:set(job)
        failure:set(nil)
        job.handle=async(function()
            task.onCancel(function()
                if pending:get()==job then pending:set(nil) end
            end)
            local ok,problem=pcall(save,snapshot)
            if pending:get()~=job or task.cancelled() then return false end
            if ok then base:set(snapshot) else failure:set(tostring(problem)) end
            pending:set(nil)
            return ok
        end)
        return job.handle
    end
    return table.freeze(form)
end

local function required(message:string?): Rule
    return function(value:any,_:Values)
        if type(value)=="string" and not string.find(value,"%S") then return message or "请填写此项" end
        return nil
    end
end

local function matches(other:string,message:string?): Rule
    return function(value:any,values:Values)
        assert(values[other]~=nil,"unknown comparison field: "..other)
        if value~=values[other] then return message or "两次输入不一致" end
        return nil
    end
end

return {new=new,required=required,matches=matches}
