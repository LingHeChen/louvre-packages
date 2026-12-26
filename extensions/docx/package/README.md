# docx

读取 Word 正文段落，返回样式名称、段落是否位于表格内、表格总数。只替换 document.xml 内的正文和表格文字，保留未修改的页眉和页脚。

请使用绝对路径。`inputPath` 是已有的 DOCX，`outputPath` 是待生成的副本。以下任务将正文中的“上季度”替换为“本季度”。

```luau
local docx=require("docx")
local work = async(function()
    local page = await(docx.read(inputPath,{offset=0,limit=10}))
    print(page.total)
    local changes = await(docx.replace(inputPath, outputPath, {find="上季度",text="本季度"}))
    print(changes.matches)
end)
```

用 `await(work)` 在异步作用域中等待任务完成，失败时可通过 `pcall` 显示错误。

路径必须是绝对路径。offset 从零开始，返回的 index 从 1 开始。单次最多 500 个段落，响应上限 1 MiB。输入文件上限 256 MiB。只处理未加密的标准 DOCX 文件。匹配区分大小写，可以跨同一段连续的格式片段，替换文字继承第一个片段的格式。不会跨段、制表符或换行匹配。不改写原文件，目标已存在或没有匹配时会报错。该包只提供结构化内容访问，不提供排版或播放引擎。
