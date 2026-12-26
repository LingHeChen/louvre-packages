# archive

创建、列出并解压 ZIP。只接受绝对文件路径。解压目录和输出 ZIP 都必须是新路径，父目录须已存在。

```luau
local zip = require("archive")
async(function()
    await(zip.create(zipPath, {{path=filePath,name="资料/说明.txt"}}))
    local page = await(zip.list(zipPath,{limit=50}))
    await(zip.extract(zipPath,newFolder,{page.entries[1].name}))
end)
```

第三个参数是选中成员的完整名称，省略时提取全部，传空数组会报错。文件按 64 KiB 分块读写，目录只在完整提取后发布。拒绝加密成员、路径越界、保留设备名、链接及文件重名。最多 1 万项，每项 256 MiB，压缩包大小及解压总量分别限 512 MiB。
