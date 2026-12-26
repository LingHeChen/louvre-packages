# 打样复核

在同一窗口的样品清单和详情页之间共享筛选条件、当前选中项、复核状态和中文备注。示例数据为虚构记录，手动选择“保存进度”后写入当前应用的本地存储。

从开发包或仓库根目录执行以下命令。开发包中可将 `louvre` 替换成 `./louvre`，Windows PowerShell 使用 `.\louvre.exe`。

```sh
louvre sync examples/shared --offline --locked
louvre run examples/shared
```

1. 切换到“华东”，打开 A-102，输入复核备注，打开“已完成复核”。
2. 返回清单。仍停留在华东，已复核数量变为 2 / 3，A-102 显示为最近查看。
3. 保存进度。点“重置”恢复初值，或退出后再次启动。点“恢复进度”取回本机快照。
4. 执行 `louvre run test --project examples/shared` 可在支持 `inspect --replay` 的开发版 CLI 上回放上述操作。

[业务模型](src/samples.luau) 用 `statekit.define` 声明字段、校验函数、派生值与操作。[入口](src/main.luau) 在路由外创建 `statekit.scope("review")`，把它放入 `ui.app.data`。两个页面在 `setup` 中各自调用 `useSamples(ctx.data.workspace)`，获得相同的实例。

`router` 只管理页面和参数。`statekit` 管理当前窗口内的响应式数据。`store` 管理本地快照。多个进程或窗口之间无需共享同一个 Luau 表。若两个窗口同时编辑，需要另行设计同步和冲突处理。开发项目与独立成品各有自己的存储目录。
