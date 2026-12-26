--!strict
local state=require("@sdk/state")
local task=require("@sdk/task")
local function integer(n:number,min:number,max:number):number
    assert(n%1==0 and n>=min and n<=max,"invalid job limit")
    return n
end
local function new(options:any?)
    local config=options or {}
    local capacity=integer(config.capacity or 64,1,1024)
    local limit=integer(config.concurrency or math.min(2,capacity),1,math.min(capacity,32))
    local closed=false
    local queue:{any}={}
    -- At most 32 running jobs, kept in start order for deterministic disposal.
    local running:{any}={}
    local active=state.new(0)
    local waiting=state.new(0)
    local serial=0
    local pumping=false
    local q={active=active,waiting=waiting}
    local pump:()->()

    local function publish(job:any,phase:string,value:any?,problem:string?)
        local snap:any={id=job.id,label=job.label,status=phase,attempt=job.attempt,
            progress=job.percent,data=value,error=problem}
        job.state:set(table.freeze(snap))
    end
    local function finish(job:any,phase:string,value:any?,problem:string?)
        if job.done then return end
        job.done=true
        job.work=nil
        job.handle=nil
        local index=table.find(running,job)
        if index then
            table.remove(running,index)
            active:set(#running)
        else
            index=table.find(queue,job)
            if index then table.remove(queue,index); waiting:set(#queue) end
        end
        if phase=="success" then job.percent=100 end
        publish(job,phase,value,problem)
        local observers:{(any)->()}=job.observers
        job.observers={}
        for _,notify in ipairs(observers) do notify(job.state:get()) end
        pump()
    end

    local function start(job:any)
        table.insert(running,job)
        active:set(#running)
        local handle=async(function()
            task.onCancel(function() finish(job,"cancelled",nil,nil) end)
            for attempt=1,job.retries+1 do
                if job.done then return end
                job.attempt=attempt
                job.percent=0
                publish(job,"running",nil,nil)
                local function report(n:number)
                    if job.done or job.attempt~=attempt then return end
                    assert(n>=0 and n<=100,"progress must be between 0 and 100")
                    if n>job.percent then
                        job.percent=n
                        publish(job,"running",nil,nil)
                    end
                end
                local ok,value=pcall(job.work,report,attempt)
                if job.done then return end
                if ok then
                    finish(job,"success",value,nil)
                    return
                end
                if attempt>job.retries then
                    finish(job,"error",nil,tostring(value))
                    return
                end
                publish(job,"retrying",nil,tostring(value))
                await(task.sleep(math.max(1,job.delay)))
            end
        end)
        if not job.done then job.handle=handle end
    end
    pump=function()
        if pumping or closed then return end
        pumping=true
        while not closed and #queue>0 and active:get()<limit do
            local job=table.remove(queue,1)
            waiting:set(#queue)
            start(job)
        end
        pumping=false
    end
    local function stop(job:any):boolean
        if job.done then return false end
        if job.handle then task.cancel(job.handle) end
        finish(job,"cancelled",nil,nil)
        return true
    end
    function q:submit(label:string,work:any,opts:any?)
        assert(not closed,"queue closed")
        assert(type(work)=="function" and #label>0,"named function required")
        assert(active:get()+#queue<capacity,"queue is full")
        local o=opts or {}
        serial+=1
        local job:any={id=serial,label=label,work=work,attempt=0,percent=0,done=false,
            retries=integer(o.retries or 0,0,8),delay=integer(o.delayMs or 100,0,60000),
            state=state.new(nil::any),observers={}}
        publish(job,"queued",nil,nil)
        local ref={state=job.state}
        function ref:cancel() return stop(job) end
        function ref:wait()
            return task.fromCallback(function(_,notify)
                if job.done then notify(job.state:get(),nil)
                else table.insert(job.observers,notify) end
            end)
        end
        table.insert(queue,job)
        waiting:set(#queue)
        pump()
        return table.freeze(ref)
    end
    function q:dispose()
        if closed then return end
        closed=true
        local all=table.clone(queue)
        for _,job in ipairs(running) do table.insert(all,job) end
        for _,job in ipairs(all) do stop(job) end
    end
    return table.freeze(q)
end
return {new=new}
