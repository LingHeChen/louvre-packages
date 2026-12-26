# datagrid

表格管理分页、筛选参数、异步切换和选中项。程序只需提供 `load(spec)`，返回包含 `{total,rows,summary?}` 的 Task。每行是 `{key="业务主键",cells={"显示文本",...}}`。动态数据源必须维护跨页唯一的稳定键，同一行排序后不可改变 key。

```luau
local ui = require("ui")
local grid = require("datagrid")
local rows: {grid.Row} = {
    {key="A", cells={"A", "华东"}},
    {key="B", cells={"B", "西部"}},
    {key="C", cells={"C", "华北"}},
}
local model = grid.new{
    columns={{title="订单"}, {title="区域"}}, pageSize=2,
    load=function(spec)
        return async(function() return grid.localPage(rows, spec) end)
    end,
}
return ui.component{
    key="example",
    onMount=function() model:refresh() end,
    onUnmount=function() model:cancel() end,
    render=function() return grid.View{id="orders", model=model} end,
}
```

- `spec.offset` 从 0 起，`limit` 默认 64、最大 1024，`sort` 为从 1 起的列号或 nil，另有 filter 字符串和 descending 布尔值。对小数组可用 `localPage` 做字面子串匹配、按显示字符串排序。大表由异步提供方在数据端执行查询。
- `grid:refresh()` 首次拉取；`grid:go(2)`、`grid:search("华东")`、`grid:sort(3,true)` 发起新请求。返回 Task<boolean>，失败保留旧页并给出 failure。切换查询会取消旧任务。用同一组件作用域启动请求和调用 cancel。
- 页面加载后按 key 恢复选中项，不在当前页则清空。selected 为当前页行号，0 表示未选中。selection 为稳定键或 nil。可用 `grid:select(key)` 和 `grid:select(nil)` 操作。新工作簿或不同数据集先 reset。
- 支持 ui.rows 的 CLI 会把当前页交给 GPUI Table，只绘制可见行。旧版 CLI 使用当前页的可滚动按钮列表，建议限制单页大小。页数据首次复制到独立快照，绘制不会访问数据源。
- `grid:bookmark()` 保存页码、筛选、排序和选中键，不持有当前行或原生句柄。恢复数据版本后调用 `await(grid:restore(saved))`，一次请求即可恢复视图。末页消失时会自动退到最后一页。向 View 的 `disabled` 传递布尔状态或计算状态，可在写入期间暂停翻页和行选择。
