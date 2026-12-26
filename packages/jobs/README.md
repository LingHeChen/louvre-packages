# jobs

有界、先进先出的异步工作队列。一个组件使用一条队列，在 onUnmount 中 dispose。任务函数由队列放入 async 内执行，可直接 await。成功、失败和取消都返回终态快照。

```luau
local ui = require("ui")
local task = require("task")
local jobs = require("jobs")
local queue = jobs.new({concurrency=2})
local status = ui.state("准备中")
return ui.component{
    key="example",
    onMount=function()
        local work = queue:submit("分批处理", function(report)
            for i=1,4 do
                await(task.sleep(10))
                report(i * 25)
            end
            return "已完成"
        end)
        async(function()
            local result = await(work:wait())
            status:set(result.data or result.status)
        end)
    end,
    onUnmount=function() queue:dispose() end,
    render=function() return ui.Text{id="status", text=status} end,
}
```

默认并发 2，容量 64（包括运行中的任务）。work:cancel() 支持排队中和执行中取消。每次尝试的进度只增不减。重试默认关闭，只推荐对可安全重复的操作指定 retries 和 delayMs。取消不会撤销已经完成的文件写入。
