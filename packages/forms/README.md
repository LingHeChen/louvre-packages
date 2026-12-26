# forms

一个表单实例持有初始值、已保存快照、字段状态和验证结果。字段支持字符串、布尔值和数字。校验函数应是纯函数，可读取整份只读快照并返回错误信息或 nil。任何字段变化都会重新验证关联字段。

```luau
local ui = require("ui")
local forms = require("forms")
local f = forms.new({name="",confirm=""},{
    name=forms.required(), confirm=forms.matches("name")
})
return ui.Column{
    ui.Input{id="name", label="名称", model=f:field("name")},
    ui.Input{id="confirm", label="再次输入", model=f:field("confirm")},
    ui.Text{id="error", text=ui.binding(function() return f:error("confirm") or "" end)},
    ui.Button{id="save", text="保存",disabled=f.submitting,onClick=function()
        f:submit(function(values) assert(values.name==values.confirm) end)
    end},
}
```

`f:field(name)` 直接绑定控件 model。`f:error(name)` 在首次编辑或 `f:validate()` 后显示。用 `valid`、`dirty` 和 `submitting` 绑定状态。`f:values()` 只读，脚本用 `f:set(name,value)` 更新。

`f:submit(save)` 在无效或重复提交时返回 nil，正常返回 Task<boolean>。save 内可 await，失败请抛出错误，错误文本保存在 `f.failure`。仅成功提交的快照成为新基线。等待期间的编辑仍属未保存内容。`f:reset()` 取消等待并回到基线，`f:cancel()` 仅取消等待。无外部依赖或权限。
