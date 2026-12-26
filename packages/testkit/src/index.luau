--!strict
-- An assertion never prints application data. Pass a test name for context.
local task=require("@sdk/task")
type Step={name:string,run:()->()}

local function equal(left:any,right:any,message:string?)
    if left~=right then error(message or "values differ",2) end
end

local function same(left:any,right:any,message:string?)
    local visited: any={}
    local function matches(a:any,b:any): boolean
        if rawequal(a,b) then return true end
        if type(a)~="table" or type(b)~="table" then return false end
        if visited[a] and visited[a][b] then return true end
        if not visited[a] then visited[a]={} end
        visited[a][b]=true
        for key,value in pairs(a) do
            if not matches(value,rawget(b,key)) then return false end
        end
        for key in pairs(b) do if rawget(a,key)==nil then return false end end
        return true
    end
    if not matches(left,right) then error(message or "structures differ",2) end
end

local function raises(fn:()->(),fragment:string?)
    local ok,reason=pcall(fn)
    if ok then error("expected a failure",2) end
    if fragment and not string.find(tostring(reason),fragment,1,true) then
        error("unexpected error message",2)
    end
end

local function spy()
    local calls: {any}={}
    return {
        calls=calls,
        record=function(...:any) table.insert(calls,table.pack(...)) end,
        reset=function() table.clear(calls) end,
    }
end

local function run(steps:{Step})
    assert(#steps>0,"empty test suite")
    for _,step in ipairs(steps) do
        local ok,reason=pcall(step.run)
        if not ok then error(step.name..": "..tostring(reason),2) end
    end
    return #steps
end

local function eventually(test:()->boolean,attempts:number?,interval:number?)
    local count,ms=attempts or 40,interval or 10
    assert(count>=1 and count%1==0 and count<=1000 and ms>=1 and ms<=1000,"invalid polling limits")
    for i=1,count do
        if test() then return end
        if i<count then await(task.sleep(ms)) end
    end
    error("condition did not become true",2)
end

return {equal=equal,same=same,raises=raises,spy=spy,run=run,eventually=eventually}
