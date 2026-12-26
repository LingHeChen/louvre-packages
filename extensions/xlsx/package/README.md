# xlsx

异步打开、编辑和另存 XLSX 或 CSV。CSV 不支持样式高亮，另存时保留原格式，导出时生成 XLSX。使用轻办的工作簿和数据清洗引擎。需要显式安装原生扩展。

`inputPath` 指向已有工作簿，`outputPath` 指向新的副本，均为绝对路径。这里仅自动提交不需额外确认的去重结果。

```luau
local xlsx = require("xlsx")
local work = async(function()
    local book = await(xlsx.open(inputPath))
    local view = await(book:page({header=true, filter={column=2, value="华东"}, totalColumn=4}))
    print(view.total, view.summary)
    local preview = await(xlsx.clean.preview(book, {operation="deduplicate", keys={1}}))
    if preview.affected > 0 and not preview.needsConfirmation then
        await(xlsx.clean.apply(book, preview.token))
        await(book:saveAs(outputPath))
    end
    await(book:close())
end)
```

用 `await(work)` 在异步作用域中等待任务完成，失败时可通过 `pcall` 显示错误。

路径使用绝对路径。工作簿最多同时打开 8 个。sheet、行和列从 1 开始，分页 offset 从 0 开始，默认首行是表头。页上限 1,024 行、256 列、一次消息 1 MiB。一次写入最多十万个单元格，字符串保留原文，数值写入数字。用空字符串清空内容。

`book:export(path, view)` 将当前筛选和排序结果按值写入新工作簿，限 200 万格。公式、日期格式和样式需要用 `saveAs` 另存整本。两种方式都拒绝覆盖文件。

清洗针对指定工作表全体数据行，独立于分页与筛选。默认使用首列去重、按行高亮，分列默认追加。预览后使用 `apply` 提交或 `discard` 丢弃。覆盖数据或影响公式时需要显式传入第三个参数 true。新预览、写入或提交会让旧令牌失效。任务取消在后台检查点生效，已提交的更改不会回滚。

`await(book:snapshot())` 保存 Rust 端版本并返回编号。使用 `await(book:restore(version))` 恢复，`await(book:forget(version))` 释放。每本限 8 个版本，关闭工作簿会释放其全部版本。应用可像 [订单核对台](../../../examples/orders) 一样使用 history 管理编号。
