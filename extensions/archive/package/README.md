# archive

创建、列出并解压 ZIP。只接受绝对文件路径。解压目录和输出 ZIP 都必须是新路径，父目录须已存在。

`filePath` 指向已有文件，`zipPath` 和 `newFolder` 分别指向待创建的 ZIP 和目录，均使用绝对路径。

```luau
local zip = require("archive")
local work = async(function()
    await(zip.create(zipPath, {{path=filePath,name="资料/说明.txt"}}))
    local page = await(zip.list(zipPath,{limit=50}))
    await(zip.extract(zipPath,newFolder,{page.entries[1].name}))
end)
```

用 `await(work)` 在异步作用域中等待任务完成，失败时可通过 `pcall` 显示错误。

第三个参数是选中成员的完整名称，省略时提取全部，传空数组会报错。文件按 64 KiB 分块读写，目录只在完整提取后发布。拒绝加密成员、路径越界、保留设备名、链接及文件重名。最多 1 万项，每项 256 MiB，压缩包大小及解压总量分别限 512 MiB。
