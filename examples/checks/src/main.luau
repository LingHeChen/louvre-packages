--!strict
local ui,task=require("ui"),require("task")
local t,query,forms=require("testkit"),require("query"),require("forms")
local log=t.spy()
local f=forms.new({title=""},{title=forms.required()})
local total=t.run({
    {name="required",run=function()
        t.equal(f:validate(),false)
        f:set("title","示例")
        t.equal(f:validate(),true)
        t.same(f:values(),{title="示例"})
    end},
    {name="schema",run=function()
        t.raises(function() f:set("unknown",0) end,"unknown field")
        t.raises(function() t.same({a=1},{a=2}) end,"structures differ")
    end},
    {name="spy",run=function()
        log.record("写作台",nil)
        t.equal(log.calls[1].n,2)
        log.reset()
        t.equal(#log.calls,0)
    end},
})
local status=ui.state(tostring(total).." 项通过")
local q=query.new(function(key:string,_attempt:number)
    return task.defer(function() log.record(key); return key end)
end)
return ui.Column{
    ui.Text{id="result",text=status},
    ui.Button{id="run",text="验证异步查询",onClick=function()
        async(function()
            log.reset()
            q:invalidate()
            local a=q:fetch("订单")
            t.equal(a,q:fetch("订单"))
            t.eventually(function() return q.result:get().status=="success" end)
            t.equal(q.result:get().data,"订单")
            t.equal(#log.calls,1)
            status:set("4 项通过")
        end)
    end},
}
