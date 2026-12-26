# filekit

只读扫描目录，按文件长度汇总逻辑大小。跳过链接、特殊文件和无权限的子目录，同一个文件的多个硬链接按目录项分别计数。统计结果不等于实际磁盘占用量。

下面的 `directory` 是用户已选定的目录绝对路径。

```luau
local files = require("filekit")
local work = async(function()
    local scan = await(files.scan(directory,{maxEntries=100000}))
    local first = await(scan:children(scan.root.key,{limit=40}))
    print(files.size(scan.root.bytes), first.total, scan.truncated)
    await(scan:close())
end)
```

用 `await(work)` 在异步作用域中等待任务完成，失败时可通过 `pcall` 显示错误。

使用用户选定的绝对路径。默认最多检查 10 万个目录项和 64 层，最高分别为 25 万和 128 层。includeHidden 默认为 false。遇到数量、路径存储或深度限制时 truncated 为 true。skipped 记录读取失败或不支持的条目，links 记录跳过的链接。进度按扫描上限估算。children 对一级目录分页，largest 对所有文件按大小降序分页。offset 从 0 开始，limit 最大 500。键只在本次扫描内有效，最多保留 4 份扫描，结束后请关闭。
