# pptx

按演示文稿的实际页序读取标题、文本段落、隐藏状态和演讲者备注。没有标题占位符时返回第一个非空段落。替换默认只改幻灯片正文，传入 slide 可限定到某页，includeNotes 开启备注替换。

请使用绝对路径。`inputPath` 是已有的 PPTX，`outputPath` 是待生成的副本。以下任务将正文中的“上季度”替换为“本季度”。

```luau
local pptx=require("pptx")
local work = async(function()
    local page = await(pptx.read(inputPath,{offset=0,limit=10}))
    print(page.total)
    local changes = await(pptx.replace(inputPath, outputPath, {find="上季度",text="本季度"}))
    print(changes.matches)
end)
```

用 `await(work)` 在异步作用域中等待任务完成，失败时可通过 `pcall` 显示错误。

路径必须是绝对路径。offset 从零开始，返回的 index 从 1 开始。单次最多 100 页，响应上限 1 MiB。输入文件上限 256 MiB。只处理未加密的标准 PPTX 文件。匹配区分大小写，可以跨同一段连续的格式片段，替换文字继承第一个片段的格式。不会跨段、制表符或换行匹配。不改写原文件，目标已存在或没有匹配时会报错。该包只提供结构化内容访问，不提供排版或播放引擎。
