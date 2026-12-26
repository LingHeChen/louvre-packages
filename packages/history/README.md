# history

维护一条有界版本历史。用不可变值或独占的原生快照编号作为版本。可选的 restore 回调运行在异步任务内，允许 await。恢复失败时保留原位置。release 回调用来释放被移除的版本。

```luau
local ui = require("ui")
local history = require("history")
local edits = history.new("起点", {limit=30})
edits:push("第一个字", "输入")
edits:push("第一段话", "输入")
return ui.Column{
    ui.Text{id="current", text=ui.binding(function()
        return edits.current:get() or ""
    end)},
    ui.Button{id="undo", text="撤销", onClick=function() edits:undo() end},
    ui.Button{id="redo", text="重做", onClick=function() edits:redo() end},
}
```

同组连续写入会合并，保存点、撤销或新分支会打断合并。markSaved 标记当前保存点。停止使用后调用 dispose。
