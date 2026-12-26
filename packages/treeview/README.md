# treeview

按需加载的目录树。每个条目提供稳定的 key 和 label，可展开的条目设置 branch=true。

```luau
local ui = require("ui")
local treeview = require("treeview")
local model = treeview.new({
    roots={{key="root", label="项目", branch=true}},
    load=function(_entry)
        return async(function(): {treeview.Entry}
            return {{key="file", label="文件"}}
        end)
    end,
})
return ui.component{
    key="example",
    onUnmount=function() model:dispose() end,
    render=function() return treeview.View{id="project", model=model} end,
}
```

重复展开合并请求，收起时取消未完成加载，已读内容缓存到下次 reset。收起包含选中项的目录会先选中该目录，重新展开时恢复可见的原选中项。切换数据源时调用 reset，组件卸载时调用 dispose。

单树最多缓存 8192 个条目，深度上限 128。支持 `ui.rows` 时，可见条目超过 32 项会自动使用 VirtualList，每页默认 512 项、最多 1024 项，GPUI 只绘制滚动视口内的行。用 `virtual=true` 让小目录也走虚拟列表，`labelWidth` 设置名称列宽。旧版 CLI 或 `virtual=false` 使用可滚动按钮，每页默认 40 项、最多 128 项。
