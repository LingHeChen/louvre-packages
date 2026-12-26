--!strict
local state = require("@sdk/state")
local task = require("@sdk/task")

-- Values are immutable snapshots or native version handles. Undo and redo
-- may await I/O. Publish the new cursor only after restoration succeeds.
local function new(first:any, options:any?)
    local o = options or {}
    local capacity = o.limit or 50
    local dispose:((any)->())? = o.release
    local restore:((any)->())? = o.restore
    assert(capacity>=1 and capacity<=10000 and capacity%1==0, "invalid history limit")
    local frames:{any}={{value=first}}
    local at=1
    local saved=frames[1]
    local busy=state.new(false)
    local tick=state.new(0)
    local closed=false
    local function assertIdle()
        assert(not closed,"history is closed")
        assert(not busy:get(),"history is restoring")
    end
    local function update()
        tick:set(tick:get()+1)
    end
    local function release(frame:any)
        if dispose then dispose(frame.value) end
    end
    local h={
        current=state.computed(function() tick:get(); return if closed then nil else frames[at].value end),
        dirty=state.computed(function() tick:get(); return not closed and frames[at]~=saved end),
        canUndo=state.computed(function() tick:get(); return not closed and not busy:get() and at>1 end),
        canRedo=state.computed(function() tick:get(); return not closed and not busy:get() and at<#frames end),
        busy=busy,
    }
    function h:push(value:any, group:string?)
        assertIdle()
        if value==frames[at].value then return false end
        local discarded:{any}={}
        local merge = group~=nil and at>1 and at==#frames and frames[at].group==group and saved~=frames[at]
        if merge then at-=1 end
        while #frames>at do
            local old = table.remove(frames)
            if old==saved then saved=nil end
            table.insert(discarded,old)
        end
        at+=1
        table.insert(frames,{value=value,group=group})
        if at>capacity+1 then
            local old=table.remove(frames,1)
            if old==saved then saved=nil end
            table.insert(discarded,old)
            at-=1
        end
        update()
        for _,old in ipairs(discarded) do release(old) end
        return true
    end
    local function travel(delta:number)
        assertIdle()
        local index=at+delta
        return async(function():boolean
            if not frames[index] then return false end
            busy:set(true)
            task.onCancel(function() busy:set(false) end)
            local ok, problem=pcall(function()
                if restore then restore(frames[index].value) end
            end)
            state.batch(function()
                if ok then
                    at=index
                    frames[at].group=nil
                    update()
                end
                busy:set(false)
            end)
            if not ok then error(tostring(problem),0) end
            return true
        end)
    end
    function h:undo() return travel(-1) end
    function h:redo() return travel(1) end
    function h:markSaved()
        assertIdle()
        saved=frames[at]
        update()
    end
    function h:dispose()
        if closed then return end
        assertIdle()
        closed=true
        local old=frames
        frames={}
        saved=nil
        update()
        for _,frame in ipairs(old) do release(frame) end
    end
    return table.freeze(h)
end
return {new=new}
