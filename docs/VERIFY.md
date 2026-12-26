# 安装、构建与复验

面向使用开发版 CLI 的应用开发者和包维护者。只想运行现有示例可以看[离线开发包说明](START.md)。本次使用 [CLI 421d404](https://github.com/LingHeChen/louvre-ui/tree/421d404ebd711990ac96a5540f1dad78749a4db1) 与 [Louvre Packages 4cc837a](https://github.com/LingHeChen/louvre-packages/tree/4cc837a5257cad17c3cfd3c53895798401415b6a)。后者使用 [Rust SDK 48df55a](https://github.com/LingHeChen/louvre-ui/tree/48df55a9a1689454e07f453e4bfdc69448583f3c)。从 SDK 对应提交到该 CLI，只有 CLI 打包逻辑和文档发生变化。开发版 CLI 的版本号可能与旧版相同。请以开发包内 `BUILD.json` 的提交号为准，也可以用 `louvre help` 确认 `inspect` 提供 `--replay`。

已用 [v0.5.0 正式版](https://github.com/LingHeChen/louvre-ui/releases/tag/v0.5.0) 在 Apple Silicon Mac 上分别用 arm64 原生程序和 Rosetta 运行的 x64 程序验证过离线安装 16 个包、检查类型、构建 7 个示例并启动成品自检。两种架构都运行了 `statekit` 的窗口热更新测试和四次独立启动的持久化测试。正式版没有 `inspect --replay`。没有 `ui.rows` 时，数据表和树形视图会使用分页的滚动列表。要复现实测数据和事件回放，请使用开发包内的 CLI。

## 本次验证记录

在[原生包流水线](https://github.com/LingHeChen/louvre-packages/actions/runs/51992414535)中，每个平台通过 40 项测试，其中 7 项覆盖 `statekit`。5 个扩展各编译 4 份，合成一套通用索引。[应用流水线](https://github.com/LingHeChen/louvre-packages/actions/runs/51996895623)用它离线安装并执行了全部 16 个包的 README 示例，打包运行了 7 个项目。源码路径还重新编译了 5 个原生包，分别验证订单、文档、文件和跨页状态应用。

表内时间是 50,000 行订单工作簿的 42 步事件回放用时，先测离线包，再测源码包。两条路径都检出 1,000 组重复项，导出 12,250 条记录，合计 3,301,644,500 元。各配置只测一次，耗时包含本机文件操作，仅供复验时参考。

| 平台 | 原生包日志 | 应用日志 | 离线包回放 | 源码包回放 | 下载 |
| --- | --- | --- | ---: | ---: | --- |
| macOS arm64 | [40 项](https://github.com/LingHeChen/louvre-packages/actions/runs/51992414535/job/160753485617) | [7 个示例](https://github.com/LingHeChen/louvre-packages/actions/runs/51996895623/job/160779124993) | 4.45 s | 3.31 s | [开发包](https://github.com/LingHeChen/louvre-packages/actions/runs/51996895623/artifacts/17933330625) |
| macOS x64 | [40 项](https://github.com/LingHeChen/louvre-packages/actions/runs/51992414535/job/160753485429) | [7 个示例](https://github.com/LingHeChen/louvre-packages/actions/runs/51996895623/job/160779162197) | 10.04 s | 7.13 s | [开发包](https://github.com/LingHeChen/louvre-packages/actions/runs/51996895623/artifacts/17931443551) |
| Windows x64 | [40 项](https://github.com/LingHeChen/louvre-packages/actions/runs/51992414535/job/160753485456) | [7 个示例](https://github.com/LingHeChen/louvre-packages/actions/runs/51996895623/job/160779127833) | 3.24 s | 3.28 s | [开发包](https://github.com/LingHeChen/louvre-packages/actions/runs/51996895623/artifacts/17931732256) |
| Linux x64 | [40 项](https://github.com/LingHeChen/louvre-packages/actions/runs/51992414535/job/160753485209) | [7 个示例](https://github.com/LingHeChen/louvre-packages/actions/runs/51996895623/job/160779126674) | 2.94 s | 2.87 s | [开发包](https://github.com/LingHeChen/louvre-packages/actions/runs/51996895623/artifacts/17931870773) |

Windows 和 Linux 任务另有真实窗口、热更新、本地 HTTP 和持久化测试。macOS 的托管任务在无窗口模式执行，自检并核对签名结构。另将两个 macOS 开发包下载至 Apple Silicon Mac，分别以原生模式和 Rosetta 运行，复验真实窗口、热更新、HTTP 与跨进程恢复。各平台的构建体积见[原始数据与对比](SIZES.md)。

Actions 构件需登录 GitHub 下载。本批通用索引和开发包预计于 2027-01-09 到期，实际保留期以 GitHub 为准。开发包没有发行签名或 Apple 公证。下面以 Apple Silicon 为例，其他平台下载时把名称中的 `macos-arm64` 换成 `macos-x64`、`windows-x64` 或 `linux-x64`。

```sh
gh run download 51996895623 -R LingHeChen/louvre-packages -n louvre-packages-dev-macos-arm64 -D downloads
cd downloads
shasum -a 256 -c louvre-packages-dev-4cc837a-macos-arm64.tar.gz.sha256
tar -xzf louvre-packages-dev-4cc837a-macos-arm64.tar.gz
cd louvre-packages-dev-4cc837a-macos-arm64
./louvre sync examples/shared --offline --locked
./louvre run examples/shared
```

Windows 下载的是 ZIP，使用 `Get-FileHash -Algorithm SHA256` 对照旁边的 `.sha256` 文件。Linux 可用 `sha256sum -c`。解压后的开发包内含 CLI 与示例，详见[离线开发包使用说明](START.md)。

## 从 GitHub 获取包

| 手边的内容 | 推荐做法 | 额外工具 |
| --- | --- | --- |
| [Desktop consumers](https://github.com/LingHeChen/louvre-packages/actions/workflows/desktop.yml) 的平台开发包 | 完整解压，从根目录运行 `./louvre sync examples/orders --allow-native --offline --locked` | 无 |
| 已有匹配的 CLI | 从 [Native packages](https://github.com/LingHeChen/louvre-packages/actions/workflows/packages.yml) 下载 `louvre-packages-universal`，解压到仓库根目录的 `dist/` | 无 |
| 克隆仓库，只使用纯 Luau 包 | 添加目录依赖，如 `louvre add kit --path ../louvre-packages/packages/kit --offline` | 无 |
| 只想从 GitHub 拉取单个包 | 使用[主页的固定提交命令](../README.md#装进自己的项目)，提交 `louvre.toml` 与 `louvre.lock` | 原生源码模式需要 Cargo 和该平台的链接器 |

Actions 产物需要登录 GitHub 下载。平台开发包包含当前平台 CLI 以及通用包索引，下载后无需网络。通用包索引含同一组包和校验文件，应用只携带目标平台实际引用的程序。本阶段没有提供 GitHub Release 的 `--prebuilt` 资产。直接使用 Actions 产物时，请走 `--registry` 或 `--path`。

使用 GitHub CLI 下载本次通用索引的例子为

```sh
gh run download 51992414535 -R LingHeChen/louvre-packages -n louvre-packages-universal -D dist
louvre sync examples/orders --offline --allow-native
louvre inspect examples/orders --replay examples/orders/replay.json --json
louvre build examples/orders
```

开发包将每个示例的锁文件一并生成。源码仓库只提交纯 Luau 示例和内置 SQLite 示例的锁文件。依赖本地 `.lvpk` 的示例首次同步时生成锁文件。换用另一套原生构建产物时，先比对 `dist/SHA256SUMS` 和来源，再用 `louvre update --project examples/orders --offline --allow-native` 刷新锁定。没有改变依赖的情况下，请用 `sync --locked` 保持版本与哈希固定。相对路径按包含 `louvre.toml` 的项目目录解析。

从 GitHub 直接添加依赖时，锁文件中记录提交和校验值，包内容留在项目的 `.louvre` 缓存中。换到新目录后，首次运行 `louvre sync --locked` 需要联网。缓存完整时才可以加 `--offline`。若第一次安装就要离线，请把通用索引和相邻的 `.lvpk` 放在一起使用，或直接解压整套开发包。

## 按示例验收

在仓库根目录运行。以下表格中的每个示例都可以先执行 `louvre sync examples/目录 --offline`，再执行 `louvre inspect examples/目录 --replay examples/目录/replay.json --json`。原生项目首次使用需授权。回放会触发真实处理函数，写作台会保存测试草稿。日常开发请使用独立的 `LOUVRE_HOME` 测试目录，或直接运行下方自动创建隔离目录的验证脚本。

| 目录 | 覆盖包 | 主要断言 |
| --- | --- | --- |
| [studio](../examples/studio) | kit、icons、forms、query | 必填校验、中文多行、字符数、深色主题、保存和重置 |
| [shared](../examples/shared) | statekit、kit、icons、内置 router 与 store | 28 步跨页回放，筛选、选中、中文备注、复核状态、重置与本地恢复 |
| [checks](../examples/checks) | testkit、query、forms | 断言、记录参数数量、同键请求合并、异步完成 |
| [grid](../examples/grid) | datagrid、kit、内置 sqlite | 真正的 50,000 条 SQLite 记录，分页后清空失效选择，华东 12,500 条，排序首行 ORD-50000 |
| [orders](../examples/orders) | xlsx、history、charts、datagrid、kit、icons | 去重预览、撤销重做、恢复页码和选择、金额汇总、导出 |
| [documents](../examples/documents) | docx、pptx、forms、kit、icons | 正文、表格、备注、保存前校验、另存副本 |
| [files](../examples/files) | filekit、archive、treeview、jobs、datagrid、charts、kit、icons | 扫描、取消和重试、按名称查找、切换目录、创建与解压 ZIP |

`orders`、`documents` 和 `files` 的内置事件文件仅使用初始数据。下面的集成测试会生成真实格式的文件，写入临时目录并由独立解析器重新打开。

## 复测预编译消费路径

维护脚本使用 Python 3.11 及以上版本。用户运行开发包无需安装 Python。将下列命令中的 `python3` 换为自己的虚拟环境解释器，确保 `louvre` 在 PATH 中，或用环境变量 `LOUVRE` 指向 CLI 绝对路径。

```sh
python3 -m pip install -r scripts/requirements.txt
python3 -B scripts/readmes.py
REQUIRE_REPLAY=1 VERIFY_FILES=1 python3 -B scripts/verify.py
python3 -B scripts/measure.py
```

Windows PowerShell 的等效命令为

```powershell
python -m pip install -r scripts/requirements.txt
python -B scripts/readmes.py
$env:REQUIRE_REPLAY = "1"
$env:VERIFY_FILES = "1"
python -B scripts/verify.py
python -B scripts/measure.py
```

[readmes.py](../scripts/readmes.py) 从每个包的 README 原样提取 Luau 示例，在独立的临时项目中安装对应的一个包。纯 Luau 示例直接作为入口，原生示例由测试程序传入临时文件路径并等待任务完成。所有示例都需要输出可直接解析的 JSON 帧。涉及写文件的用例会用独立的库重新读取副本。

[verify.py](../scripts/verify.py) 复制 CLI 和注册表，隔离开发工具，逐个安装依赖，删除项目的 `.louvre` 后锁定重装。完成检查、回放、分析和打包后再移除临时开发目录，用全新的配置目录检查各平台成品和依赖许可。配置 `LUAU_ANALYZE` 绝对路径后，两个脚本也会逐个检查示例类型。

- [orders.py](../scripts/orders.py) 生成有两张工作表的 Excel 文件，记录源文件哈希。42 步输入、点击及断言覆盖 50,000 行订单。最终以 openpyxl 核对表头及 12,250 条数据的每一列和排序，金额为 3,301,644,500 元。
- [document_app.py](../scripts/document_app.py) 用 python-docx 和 python-pptx 生成并复读 Word、PowerPoint 文件。26 步操作验证跨格式片段替换、演讲者备注和副本。对比 ZIP 各成员解压后的字节，只有预期的正文 XML 会变更。
- [file_app.py](../scripts/file_app.py) 运行 29 步，取消正在扫描的目录并切换到另一目录，验证旧结果不会覆盖新扫描。通过 Python zipfile 和原始文件逐字节核对压缩、解压结果。
- [state_storage.py](../scripts/state_storage.py) 只需可用的图形桌面和本地索引，运行 `python3 -B scripts/state_storage.py`。脚本从索引安装 `statekit`，使用打样复核模型，打包并删除项目。启动独立应用四次，核对保存、恢复、清除和清除后重启。校验时直接读取隔离目录的存储文件，确认没有写入未选择的字段。测试还覆盖[事务回滚、订阅释放、热更新和异步冲突](../tests/runtime/src/statekit.rs)。
- [desktop.py](../scripts/desktop.py) 在有图形桌面的主机上用 `louvre dev` 启动真实窗口，写入数量 100 与中文备注，再依次保存一份错误脚本、上限改为 9 的脚本和上限恢复到 100 的脚本。后两次挂载都断言备注保留、数量为初值 1，且窗口进程未更换。最后移除项目和两个包的目录，单独打开打包应用。
- [HTTP 请求](http/query.luau) 演示 `async`、`await` 与 `query` 一起使用。运行 `python3 -B docs/http/check.py` 启动仅监听回环地址的临时服务，分别通过 `louvre run` 与独立成品验证同键合并、旧响应、缓存、刷新和 503 重试。此项需要图形桌面和本地索引。预览模式禁用网络请求。
- [measure.py](../scripts/measure.py) 执行 [21 组对比](SIZES.md)，包括空白基线、16 个单包应用和 4 个完整示例。每组都运行 `none` 与 `auto` 两次构建。单包探针会核对成品的节点标识、文本和种类，完整示例会核对 16 项声明中保留下来的依赖及原生程序，再启动每份成品自检。需要完整通用索引。
- [imports.py](measurements/imports.py) 仅需 CLI 和 Python 标准库。运行 `python3 -B docs/measurements/imports.py --cli /path/to/louvre` 比较 7 种导入和查找方式。加 `--require-compact` 会检查同一个文本组件作为本地模块和独立包时是否都保留紧凑运行时。

## 从仓库构建包

仓库的 Cargo 工作区锁定到框架 Git 提交。维护者使用 Rust 1.97.0，提交 `Cargo.lock`。只打纯 Luau 包可单独运行 `python3 -B scripts/pack.py --out target/luau-only`。

```sh
cargo fmt --all --check
cargo clippy --workspace --all-targets --locked -- -D warnings
cargo test --workspace --locked
cargo build --release --locked -p louvre-xlsx -p louvre-docx -p louvre-pptx -p louvre-filekit -p louvre-archive
python3 -B scripts/documents.py
python3 -B scripts/workbooks.py
python3 -B scripts/files.py
python3 -B scripts/pack.py --workers target/release
python3 -B scripts/notices.py --check
```

上述 `pack.py` 只创建当前主机的包，会更新 `dist` 内同名文件。若需保留通用索引，请使用 `--out target/local-registry`。在本地安装了与框架匹配的 `luau-analyze` 后运行 `python3 -B scripts/check_types.py` 检查 39 个实现及接口文件。

要验证从 GitHub 拉取并编译五个扩展的全过程，请先检查目标提交，再运行以下命令。脚本一次安装全部 16 个包，确认五个本地扩展均已构建，再隔离 Cargo，进行锁定重装并对四个应用逐一回放和打包。

```sh
python3 -B scripts/github_source.py 4cc837a5257cad17c3cfd3c53895798401415b6a
```

## 同时使用多个原生包

常规打包使用预编译的独立扩展，无需 Rust。若应用确实需要同时处理 Word 和 PowerPoint，可以在有 Rust 工具链的构建机上从同一提交安装两个扩展的源码。安装前请先审阅该提交及构建脚本。以下命令适用于已在入口引用 `docx` 和 `pptx`、尚未添加这两个依赖的项目。

```sh
louvre add github.com/LingHeChen/louvre-packages/extensions/docx --source --native --rev 4cc837a5257cad17c3cfd3c53895798401415b6a
louvre add github.com/LingHeChen/louvre-packages/extensions/pptx --source --native --rev 4cc837a5257cad17c3cfd3c53895798401415b6a
louvre analyze --optimize=size --link-native docx --link-native pptx --json
louvre build --optimize=size --link-native docx --link-native pptx
```

检查 `linked_workers` 列表会看到两个扩展。运行时通过同一个可执行文件启动独立的子进程。构建时，Cargo 可以复用它们共享的 OOXML 库。只有仓库、固定提交和源码树摘要一致时才共享源码目录，每个包仍单独授权。已有预编译依赖的项目可以保留原有的默认打包方式。

在生态包仓库中，以下命令会安装全部 16 个源码包，将[同一应用](measurements/linked.luau)按默认、`size`、`size` 加五个 `--link-native` 三种方式分别打包。此项需要 Rust 和完整的桌面编译环境。

```sh
python3 -B scripts/github_source.py 4cc837a5257cad17c3cfd3c53895798401415b6a --links target/linked.json --gui
```

[复验脚本](measurements/linked.py)在移除项目和编译缓存后启动三个成品自检，通过合并后的可执行文件直接调用五个扩展，复核 50,000 行工作簿、跨格式段落、隐藏幻灯片及演讲者备注、目录和 ZIP 内容。有桌面时，`--gui` 还会逐一启动三个窗口，检查每个应用生成的 ZIP 和解压文件。无图形环境可省略该参数。

## 权限与边界

- 纯 Luau 包无需原生授权。写作台用自己的存储目录保存内容。SQLite 示例仅使用内存数据库。表格、文档和文件示例声明 `dialog`，文件示例还声明 `shell` 用于定位文件。
- 扩展是独立进程，使用当前用户的系统权限。`--native` 和 `--allow-native` 表示信任本机代码，不能替代审查。原生源码模式还会运行 Cargo 构建脚本。
- 扩展使用短请求启动、轮询和取消作业。原生端同一进程按顺序处理，最多 16 个待领取作业，单帧小于 1 MiB。大表和大目录留在 Rust，Luau 只取当前页。释放不再使用的工作簿和目录句柄。取消在后台检查点生效，已写入的副本不会自动删除。
- 表格清洗和高亮的限制见 [xlsx](../extensions/xlsx/package)。[文件透视](../examples/files) 按文件长度统计，不能据此推断实际可回收空间。ZIP 解压需要全新的目录。文档扩展处理未加密的标准 OOXML，暂不覆盖完整 Office 编辑器能力。

## 工作流

[Native packages](../.github/workflows/packages.yml) 在四个原生主机跑 Rust、文件和无窗口测试，收集通过测试的原生扩展，验证平台文件头、包声明和逐个二进制字节，再组装通用索引。该流程中的无窗口 CLI 仅供组装和验收。

[Desktop consumers](../.github/workflows/desktop.yml) 接收一次已成功的 Native packages 主分支运行编号。它检查索引的来源仓库、分支、工作流和工作区文件，按工作流的 `LOUVRE_CLI_REVISION` 在四个平台独立构建开发版 CLI。只有同一框架提交、目标和工具链的 CLI 归档会复用缓存。每端都执行离线安装、回放、打包、体积测试和开发包解压复测。Windows 和 Linux 另开窗口验证热更新和 HTTP。托管的 macOS 环境不保证有 Metal 显示设备，采用无窗口运行和签名结构检查。

启用 `verify_sources` 还会通过 GitHub 源码模式拉取并编译五个原生扩展。`verify_links` 包含源码模式，并增加三种构建的体积和功能对比。以下命令适用于有权限的仓库维护者。将编号替换为保留期内对应提交的 Native packages 运行编号。

```sh
gh workflow run desktop.yml --ref main -f package_run=51992414535 -f verify_links=true
```

工作流均不创建标签或发布版本。开发包只保留在 Actions 临时构件中，下载后请核对同目录的 `.sha256` 文件。
