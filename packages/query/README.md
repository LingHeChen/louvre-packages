# query

给一个搜索框或详情面板创建一个查询实例。加载函数按键接收参数，返回 Louvre 任务。可以使用 HTTP、SQL 或异步文件读取。查询本身不申请网络或文件权限。

```luau
local ui = require("ui")
local query = require("query")
local task = require("task")
local q = query.new(function(key, _attempt)
    return task.defer(function() return key:upper() end)
end, {maxEntries=12, retries=1, retryDelayMs=100})
return ui.component{
    key="example",
    onMount=function() q:fetch("louvre") end,
    onUnmount=function() q:dispose() end,
    render=function()
        return ui.Text{id="result", text=ui.binding(function()
            local result = q.result:get()
            return result.data or result.error or result.status
        end)}
    end,
}
```

- 用 `q.result:get()` 读取快照。状态为 idle、loading、success、error 或 cancelled。成功读 `data`，失败读 `error`。可直接在事件里发起请求，也可在 async 中用 `await(q:fetch(key))` 等待快照。取消的任务遵循 SDK 的 await 错误语义。
- 同键未完成请求共用句柄。换键时取消旧任务，令牌检查阻止过期响应覆盖结果。调用者负责把全部筛选条件和用户身份编码到键里。每个实例持有独立的最近使用缓存，默认 32 项，0 关闭。缓存值按引用保存，按只读使用。
- `q:refresh()` 强制重新加载当前键。`q:invalidate(key)` 清除该键及其进行中的加载，省略参数清空全部。`q:cancel()` 保留已完成缓存。仅对可安全重复的读取开启自动重试，默认不重试。
- 在同一个组件作用域内调用，卸载时执行 `q:dispose()`。取消可以停止等待，不保证撤销已经交给系统的外部操作。
