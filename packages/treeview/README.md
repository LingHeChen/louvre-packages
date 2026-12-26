# treeview

按需加载的目录树。每个条目提供稳定的 key 和 label，可展开的条目设置 branch=true。

```luau
local treeview = require("treeview")
local model = treeview.new({
    roots={{key="root",label="项目",branch=true}},
    load=function(entry)
        return async(function() return {{key="file",label="文件"}} end)
    end,
})
return treeview.View{id="project",model=model}
```

重复展开合并请求，收起时取消未完成加载，已读内容缓存到下次 reset。单树最多缓存 8192 个条目，深度上限 128，界面每页最多绘制 128 项。切换数据源时调用 reset，组件卸载时调用 dispose。
