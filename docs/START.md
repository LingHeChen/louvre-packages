# Louvre Packages 离线开发包

解压整个目录，从终端进入本文件所在目录。这里包含当前平台的开发版 Louvre CLI、16 个独立包、7 个可编辑示例和一组生成的测试文件。无需安装 Rust、Python 或 Luau。请保留目录结构，示例使用相对路径。

以下命令适用于 macOS 和 Linux。Windows PowerShell 请将命令开头的 `./louvre` 换成 `.\louvre.exe`。文件名可包含中文和空格。

## 写作台

```sh
./louvre sync examples/studio --offline --locked
./louvre run examples/studio
```

运行 `./louvre dev examples/studio` 后修改 `examples/studio/src/main.luau`，可以在同一个窗口里看见更改。写作台通过 Louvre 的本地存储保留草稿。删除缓存前请先备份有用的内容。

## 5 万行订单

原生包会以当前用户的权限启动本机进程。请先确认信任包和出处。`--allow-native` 允许当前依赖图里的原生扩展执行，锁定文件记录每个包的校验值。

```sh
./louvre sync examples/orders --offline --locked --allow-native
./louvre run examples/orders
```

选取 `samples/年末订单.xlsx`。按订单编号预览和确认去重，50,000 行会变为 49,000 行。试试撤销和重做，再筛选“华东”，点击“金额”按降序排列，导出到一个新文件。预期 12,250 行，合计 3,301,644,500 元。原件不会被改写。选择自己的文件时，请按订单编号、区域、商品、金额的顺序放置前四列，第一行为表头。

## 跨页共享状态

```sh
./louvre sync examples/shared --offline --locked
./louvre run examples/shared
```

在打样复核里选择“华东”，打开 A-102，填写中文备注，勾选“已完成复核”。返回清单后应保持原有筛选，进度变为 2 / 3。保存后关闭窗口，再次启动并点“恢复进度”。`examples/shared/src/samples.luau` 是业务模型，路由与存储入口在 `examples/shared/src/main.luau`。在自己的项目中可以只添加 `statekit`，无需 Rust。

## 其余示例

| 目录 | 使用方式 |
| --- | --- |
| `examples/documents` | 打开 samples 中的 Word 或 PowerPoint 文件，将“去年预算”改为“本期预算”，另存新副本 |
| `examples/files` | 扫描 samples 目录，选中文件后创建 ZIP，在新的目录解压 |
| `examples/grid` | 在本地 SQLite 中生成和浏览 50,000 条订单，无需外部数据库 |
| `examples/checks` | 运行表单和异步状态断言，打开窗口查看结果 |

将上面的 `examples/orders` 换成表中目录即可使用。打包和事件回放示例为

```sh
./louvre inspect examples/orders --replay examples/orders/replay.json --json
./louvre analyze examples/orders --json
./louvre build examples/orders
```

## 在自己的项目里安装包

在当前目录创建一个新项目，使用本地索引。已有项目请按实际位置调整路径。

```sh
./louvre new demo
./louvre add kit --project demo --registry ../dist/registry.toml --offline
./louvre add icons --project demo --registry ../dist/registry.toml --offline
./louvre add xlsx --project demo --registry ../dist/registry.toml --native --offline
./louvre tree demo
```

包接口和示例见 `packages/` 与 `extensions/*/package/`。开发包来自 Actions，未经发行签名或 Apple 公证。各组件的许可证随包附带。框架声明在 `licenses/framework/`。在 `BUILD.json` 中，`packages` 对应包源码，`framework` 对应打包用的 CLI，`sdk` 对应 Rust 扩展构建时的框架版本。还可以核对 CLI 和索引的 SHA-256。

[包仓库](https://github.com/LingHeChen/louvre-packages) · [框架仓库](https://github.com/LingHeChen/louvre-ui)
