# Louvre Packages

[![Native packages](https://github.com/LingHeChen/louvre-packages/actions/workflows/packages.yml/badge.svg)](https://github.com/LingHeChen/louvre-packages/actions/workflows/packages.yml)
[![Desktop consumers](https://github.com/LingHeChen/louvre-packages/actions/workflows/desktop.yml/badge.svg)](https://github.com/LingHeChen/louvre-packages/actions/workflows/desktop.yml)

给 [Louvre UI](https://github.com/LingHeChen/louvre-ui) 桌面应用用的 **11 个纯 Luau 包、5 个独立 Rust 扩展和 7 个可编辑示例**。可以只安装需要的包。预编译方式无需 Rust。

[离线开发包使用说明](docs/START.md) · [安装与复验](docs/VERIFY.md) · [包体实测](docs/SIZES.md) · [MITNC-1.0](LICENSE)

![订单核对台，含金额趋势、分页、去重和撤销](docs/orders.png)

## 先跑一个应用

登录 GitHub，打开[四平台验证记录与下载入口](docs/VERIFY.md#本次验证记录)，或从[本次应用构建](https://github.com/LingHeChen/louvre-packages/actions/runs/51996895623)的 Artifacts 中选 `louvre-packages-dev-平台`，解开里面的 `tar.gz` 或 `zip`。提供 macOS arm64、macOS x64、Windows x64 和 Linux x64。进入解压后的目录，在 Windows PowerShell 中将 `./louvre` 换成 `.\louvre.exe`。

```sh
./louvre sync examples/studio --locked --offline
./louvre run examples/studio
```

`./louvre dev examples/studio` 可以热更新。`./louvre build examples/studio` 可以在当前平台生成独立应用。写作台只有纯 Luau 依赖，使用支持这些 API 的 CLI 时，克隆仓库即可运行。

试试更大的数据量。先确认信任原生扩展，再运行以下命令，打开随附的 `samples/年末订单.xlsx`。

```sh
./louvre sync examples/orders --allow-native --locked --offline
./louvre run examples/orders
```

[真实工作簿截图](docs/orders-50k.png)中的 50,000 行由 Python 生成。按第一列预览去重会发现 1,000 组重复项。确认后剩 49,000 行，筛选“华东”得到 12,250 行。示例支持翻页、选中、排序、撤销、重做和导出，输出到一个新文件。

> 当前为开发快照，未打正式版标签。Actions 产物有保留期限。仓库源码不包含原生二进制和生成的样例文件。只克隆源码时，请按[构建与验证指南](docs/VERIFY.md)准备 `dist`。[开发版 CLI 421d404](https://github.com/LingHeChen/louvre-ui/commit/421d404ebd711990ac96a5540f1dad78749a4db1) 包含 `ui.rows`、`inspect --replay` 和同仓库多个原生包的共享依赖链接修复。

## 装进自己的项目

下列命令假设当前目录为离线开发包根目录。在已有项目中安装时，`--registry` 相对于项目根目录解析。

```sh
./louvre new demo
./louvre add kit --project demo --registry ../dist/registry.toml --offline
./louvre add icons --project demo --registry ../dist/registry.toml --offline
```

将 `demo/src/main.luau` 替换为以下代码，执行 `./louvre dev demo`。图标按导出名称引用，默认打包可以移除未使用的绘制函数。

```luau
--!strict
local ui = require("ui")
local kit = require("kit")
local icons = require("icons")
local count = ui.state(0, "count")

return ui.app {
    title = "收件箱", width = 480, height = 260,
    root = kit.Section {
        title = "待办事项",
        ui.Text {
            id = "count",
            text = ui.binding(function() return "已添加 " .. count:get() .. " 项" end),
        },
        kit.Button {
            id = "add", icon = icons.plus { color = "$onAccent" },
            text = "添加任务",
            onClick = function() count:set(count:get() + 1) end,
        },
    },
}
```

也可以直接从 GitHub 添加固定提交的源码。纯 Luau 包只需 CLI。原生源码模式需要 Rust、Cargo 和本平台的构建环境。首次从 GitHub 安装需联网，缓存齐全后可离线同步。

```sh
louvre add github.com/LingHeChen/louvre-packages/packages/kit --source --rev 4cc837a5257cad17c3cfd3c53895798401415b6a
louvre add github.com/LingHeChen/louvre-packages/extensions/xlsx --source --native --rev 4cc837a5257cad17c3cfd3c53895798401415b6a
louvre tree
louvre sync --locked --offline
```

同时使用多个 Rust 扩展时，可以选择[将它们链接到同一份运行时](docs/VERIFY.md#同时使用多个原生包)。该构建方式需要原生包源码和 Rust。各扩展仍在独立进程中运行。

## 在多个页面共享状态

Louvre 内置的 `router` 管理导航，`state` 提供响应式字段和派生值，`store` 负责本地读写。可以使用纯 Luau 包 [statekit](packages/statekit) 定义在页面之间复用的业务状态。把定义放在模块顶层，按窗口或工作区获取实例。可选择持久化哪些字段。

```sh
louvre add github.com/LingHeChen/louvre-packages/packages/statekit --source --rev 4cc837a5257cad17c3cfd3c53895798401415b6a
```

查看[打样复核的业务模型](examples/shared/src/samples.luau)和[两个页面如何取用它](examples/shared/src/main.luau)。在仓库根目录执行 `louvre sync examples/shared --locked --offline` 和 `louvre run examples/shared`。进入详情页勾选“已复核”，返回后能看到相同的筛选条件和新的复核数量。

## 包目录

每个链接都包含接口说明、`types.luau`、源码和许可证。安装对应的包后，纯 Luau 示例可以直接粘贴到 `src/main.luau`。原生示例接收应用提供的绝对路径，用 `work` 保存任务句柄。[示例测试](scripts/readmes.py) 会从各包 README 中提取代码并实际运行。

纯 Luau 包不会自行申请文件或网络权限。传入的加载函数使用应用已有的能力。

| 纯 Luau | 功能 | 运行示例 |
| --- | --- | --- |
| [kit](packages/kit) | 按钮、侧栏、工具栏、设置、提示、加载和空状态 | [白页写作台](examples/studio) |
| [icons](packages/icons) | 40 个原创 Canvas 图标，支持按名字裁剪和动态主题色 | [白页写作台](examples/studio) |
| [query](packages/query) | 合并同键请求、失效重取、取消、重试、有界缓存 | [白页写作台](examples/studio) · [HTTP](docs/http/query.luau) |
| [statekit](packages/statekit) | 共享状态、工作区隔离、派生值、操作、批量校验更新、订阅与可选持久化 | [打样复核](examples/shared) |
| [forms](packages/forms) | 绑定、字段联动、脏状态、校验、重复提交保护 | [文档校对台](examples/documents) |
| [testkit](packages/testkit) | 断言、调用记录、异步条件等待和测试结果 | [行为测试](examples/checks) |
| [datagrid](packages/datagrid) | 虚拟行、分页、排序、筛选、稳定选择键、视图恢复 | [SQLite 浏览器](examples/grid) |
| [charts](packages/charts) | 柱状图、折线图、迷你趋势图，支持负值和空数据 | [订单核对台](examples/orders) |
| [history](packages/history) | 限量快照、合并连续编辑、撤销、重做和异步恢复 | [订单核对台](examples/orders) |
| [jobs](packages/jobs) | 并发与容量限制、队列、进度、重试和取消 | [文件透视](examples/files) |
| [treeview](packages/treeview) | 懒加载、合并展开请求、折叠恢复、长列表虚拟化 | [文件透视](examples/files) |

| 独立原生扩展 | 功能 | 运行示例 |
| --- | --- | --- |
| [xlsx](extensions/xlsx/package) | XLSX 与 CSV 读写、分页、汇总、分列、去重、重复项高亮、另存和导出 | [订单核对台](examples/orders) |
| [docx](extensions/docx/package) | Word 段落和表格文字、跨格式片段查找替换、另存副本 | [文档校对台](examples/documents) |
| [pptx](extensions/pptx/package) | 按页序读取标题、正文、隐藏状态和备注，支持按页替换 | [文档校对台](examples/documents) |
| [filekit](extensions/filekit/package) | 只读扫描、子树统计、最大文件、目录分页和取消 | [文件透视](examples/files) |
| [archive](extensions/archive/package) | ZIP 清单、创建归档、按成员解压到新目录 | [文件透视](examples/files) |

`xlsx.clean` 和工作簿共用进程。表格引擎取自[轻办的可移植子集](vendor/qingban-sheet)。`docx` 和 `pptx` 提供结构化文本操作，暂不提供排版、动画或播放。`filekit` 不会删除文件，文件定位由示例调用带授权的 `shell.reveal`。原生包在本地独立进程执行，依然拥有当前账户的系统权限。请仅授权可信代码，源码模式还会执行依赖中的构建脚本。

## 示例画面

下图为 macOS 原生窗口，使用生成的示例数据。

| [白页写作台](examples/studio) | [文档校对台](examples/documents) |
| --- | --- |
| ![白页写作台](docs/studio.png) | ![校对 PowerPoint 正文和备注](docs/documents.png) |

| [文件透视](examples/files) | [打样复核](examples/shared) |
| --- | --- |
| ![目录扫描、按大小排序与 ZIP 归档](docs/files.png) | ![跨页面共享筛选、复核状态与进度](docs/shared.png) |

## 验证与许可

[Native packages](.github/workflows/packages.yml) 在四个平台分别运行原生扩展及 Luau 测试，合并成功的二进制并校验每个目标。手动触发的 [Desktop consumers](.github/workflows/desktop.yml) 从锁定的框架提交构建开发版 CLI，通过同一份通用索引做离线安装、事件回放、独立打包和体积对比，可选编译 GitHub 源码。两条流程均不会创建 Release。

本项目采用 [MIT + NO CLAUDE（MITNC-1.0）](LICENSE)。各第三方依赖保留自己的许可证，原生包附带相关声明。
