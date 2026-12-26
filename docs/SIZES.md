# 安装一个包会带来多大的应用？

以下结果来自[四平台桌面流水线](https://github.com/LingHeChen/louvre-packages/actions/runs/51996895623)。使用 [Louvre UI 421d404](https://github.com/LingHeChen/louvre-ui/tree/421d404ebd711990ac96a5540f1dad78749a4db1) 与[包含 16 个包的通用索引](https://github.com/LingHeChen/louvre-packages/actions/runs/51992414535)。所有体积均为字节，按成品内普通文件长度相加。平台、系统工具链和压缩内容都会影响结果。

## 只改变导入方式

同一个纯 Luau 模块分别作为相对路径模块和项目包使用。模块导出 32 个返回文本的函数，入口静态调用两个。两种构建均裁掉 30 个函数，剩余模块字节码均为 322 B。导入方式是每行对比中唯一的变量。

| 平台与 CLI | 相对路径模块 | 项目包 | 增加 | 运行时模板 |
| --- | ---: | ---: | ---: | --- |
| macOS arm64 · [b3e37b8](https://github.com/LingHeChen/louvre-ui/tree/b3e37b8687d19c925260caadb439ca496baa1a54) | 4,883,431 | 6,420,270 | 1,536,839 | compact → core |
| [macOS arm64 · v0.5.0](measurements/imports-v050-macos-arm64.json) | 4,883,447 | 6,420,302 | 1,536,855 | compact → core |
| [macOS arm64 · 421d404](measurements/imports-macos-arm64.json) | 4,963,191 | 4,963,230 | 39 | 均为 compact |
| [macOS x64 · 421d404](measurements/imports-macos-x64.json) | 5,737,223 | 5,737,262 | 39 | 均为 compact |
| [Windows x64 · 421d404](measurements/imports-windows-x64.json) | 8,465,645 | 8,465,684 | 39 | 均为 compact |
| [Linux x64 · 421d404](measurements/imports-linux-x64.json) | 12,457,541 | 12,457,580 | 39 | 均为 compact |

[运行时选择修复](https://github.com/LingHeChen/louvre-ui/commit/dbe8a69)允许经静态分析确认只需要基础能力的纯 Luau 包继续使用紧凑模板。旧版本额外的 1.47 MiB 来自一次模板切换。当前差值只代表这个例子，不能用它估计每个包的固定成本。

[导入对比脚本](measurements/imports.py)另测了直接写在入口、Canvas 和动态查找等共 7 种用例。删掉测试项目、CLI 和安装缓存后，逐例复核独立运行时节点。动态查找整张图标表时保留全部函数，先映射到两个名称再查找时移除其余 30 个。

## 四个完整应用

每个示例都在测试清单里声明全部 16 个包，其中包含 5 个原生扩展。两次使用同一份示例源码、应用名和输入包。`none` 关闭裁剪。`auto` 只带实际引用的包及当前平台的原生程序。每次构建后启动成品执行 `--louvre-check`，并从分析报告核对保留的依赖名。

| 平台 | 示例 | none | auto | 减少 | 保留的包数 | 原生程序 |
| --- | --- | ---: | ---: | ---: | ---: | --- |
| macOS arm64 | [订单核对台](../examples/orders) | 10,738,151 | 8,491,278 | 20.9% | 6 | xlsx |
| macOS arm64 | [文档校对台](../examples/documents) | 10,735,934 | 8,505,228 | 20.8% | 5 | docx、pptx |
| macOS arm64 | [文件透视](../examples/files) | 10,739,030 | 8,223,252 | 23.4% | 8 | archive、filekit |
| macOS arm64 | [打样复核](../examples/shared) | 10,737,633 | 6,945,363 | 35.3% | 3 | 无 |
| macOS x64 | [订单核对台](../examples/orders) | 12,043,254 | 9,817,308 | 18.5% | 6 | xlsx |
| macOS x64 | [文档校对台](../examples/documents) | 12,041,037 | 9,815,208 | 18.5% | 5 | docx、pptx |
| macOS x64 | [文件透视](../examples/files) | 12,044,133 | 9,548,665 | 20.7% | 8 | archive、filekit |
| macOS x64 | [打样复核](../examples/shared) | 12,042,736 | 8,208,227 | 31.8% | 3 | 无 |
| Windows x64 | [订单核对台](../examples/orders) | 13,262,749 | 11,263,434 | 15.1% | 6 | xlsx |
| Windows x64 | [文档校对台](../examples/documents) | 13,260,532 | 11,206,793 | 15.5% | 5 | docx、pptx |
| Windows x64 | [文件透视](../examples/files) | 13,263,628 | 10,945,997 | 17.5% | 8 | archive、filekit |
| Windows x64 | [打样复核](../examples/shared) | 13,262,231 | 9,700,977 | 26.9% | 3 | 无 |
| Linux x64 | [订单核对台](../examples/orders) | 19,243,479 | 17,055,784 | 11.4% | 6 | xlsx |
| Linux x64 | [文档校对台](../examples/documents) | 19,241,262 | 17,066,722 | 11.3% | 5 | docx、pptx |
| Linux x64 | [文件透视](../examples/files) | 19,244,358 | 16,809,152 | 12.7% | 8 | archive、filekit |
| Linux x64 | [打样复核](../examples/shared) | 19,242,961 | 15,015,657 | 22.0% | 3 | 无 |

打样复核最终只用到 `statekit`、`kit` 和 `icons`。筛选、表单与路由切换都在同一应用里完成，五个原生扩展均可移除。移除的体积包含五个未使用的原生程序，不能把整项差值归给状态库。

## 同时用到五个原生扩展

[这个应用](measurements/linked.luau)同时使用 Word、Excel、PowerPoint、目录和 ZIP 功能。三次都从[同一份源码](https://github.com/LingHeChen/louvre-packages/tree/4cc837a5257cad17c3cfd3c53895798401415b6a)安装。默认构建带独立的原生程序。`size` 按用到的能力编译运行时。第三种构建方式在 `size` 基础上增加五个 `--link-native` 参数，让 Cargo 复用公共依赖。五个扩展仍然各自在独立子进程中执行。

| 平台 | auto | size | size + link | 较 size 减少 | 较 auto 减少 |
| --- | ---: | ---: | ---: | ---: | ---: |
| [macOS arm64](measurements/linked-macos-arm64.json) | 10,374,856 | 8,447,000 | 6,284,553 | 25.6% | 39.4% |
| [macOS x64](measurements/linked-macos-x64.json) | 11,607,353 | 9,207,081 | 7,367,737 | 20.0% | 36.5% |
| [Windows x64](measurements/linked-windows-x64.json) | 12,484,488 | 11,343,752 | 10,525,707 | 7.2% | 15.7% |
| [Linux x64](measurements/linked-linux-x64.json) | 18,343,458 | 15,864,706 | 14,085,315 | 11.2% | 23.2% |

使用预编译包和默认构建的开发者无需安装 Rust。要复现上述三种源码构建，需要 Rust 和本机编译环境。见[多扩展复验步骤](VERIFY.md#同时使用多个原生包)。[验证脚本](measurements/linked.py)删除项目和构建缓存后，启动每一份成品自检，向合并的可执行文件发起五种扩展请求，并核对真实样本和 ZIP 解压内容。

## 单包探针

每个平台另建一份只使用文本的基线和 16 个单包应用。`kit` 创建一个按钮，`charts` 显示迷你趋势图，`icons` 引用 `folder` 和 `search`，40 个图标中裁掉 38 个。其余探针检查一个公共导出并绘制文本。每组对比独立应用的节点标识、文本和种类。实际文件操作由[集成测试](VERIFY.md)覆盖。

归档列是可下载的通用 `.lvpk` 文件大小。原生列是内含的当前平台未压缩程序。字节码列是自动裁剪后的包字节码。成品还包括运行时、压缩载荷和许可声明。不同成品可能选用不同模板，表中列值不可直接相加。

### macOS arm64

[原始 JSON](measurements/measure-macos-arm64.json)

| 包 | 归档 | 原生 | 字节码 | none 成品 | auto 成品 | auto 模板 |
| --- | ---: | ---: | ---: | ---: | ---: | --- |
| 基线 | 0 | 0 | 0 | 7,230,972 | 4,962,908 | compact |
| [charts](../packages/charts) | 8,996 | 0 | 3,560 | 7,235,999 | 6,513,664 | core |
| [datagrid](../packages/datagrid) | 18,670 | 0 | 7,863 | 7,241,903 | 6,516,038 | core |
| [forms](../packages/forms) | 11,179 | 0 | 4,767 | 7,236,731 | 6,514,160 | core |
| [history](../packages/history) | 9,617 | 0 | 3,951 | 7,235,893 | 4,967,829 | compact |
| [icons](../packages/icons) | 12,676 | 0 | 2,185 | 7,238,835 | 6,512,713 | core |
| [jobs](../packages/jobs) | 11,253 | 0 | 5,158 | 7,236,852 | 4,968,788 | compact |
| [kit](../packages/kit) | 12,737 | 0 | 1,495 | 7,237,698 | 4,966,419 | compact |
| [query](../packages/query) | 11,015 | 0 | 4,755 | 7,236,459 | 4,968,395 | compact |
| [statekit](../packages/statekit) | 21,903 | 0 | 12,611 | 7,241,195 | 6,518,939 | core |
| [testkit](../packages/testkit) | 8,059 | 0 | 569 | 7,235,100 | 4,965,815 | compact |
| [treeview](../packages/treeview) | 16,355 | 0 | 4,999 | 7,240,083 | 6,514,454 | core |
| [archive](../extensions/archive/package) | 5,086,351 | 995,504 | 1,764 | 7,815,659 | 7,093,403 | core |
| [docx](../extensions/docx/package) | 5,391,069 | 1,049,744 | 1,620 | 7,856,296 | 7,134,040 | core |
| [filekit](../extensions/filekit/package) | 3,342,442 | 664,432 | 2,494 | 7,612,036 | 6,889,780 | core |
| [pptx](../extensions/pptx/package) | 5,497,240 | 1,068,720 | 1,620 | 7,869,992 | 7,147,736 | core |
| [xlsx](../extensions/xlsx/package) | 10,791,873 | 2,091,184 | 3,342 | 8,467,486 | 7,745,230 | core |

### macOS x64

[原始 JSON](measurements/measure-macos-x64.json)

| 包 | 归档 | 原生 | 字节码 | none 成品 | auto 成品 | auto 模板 |
| --- | ---: | ---: | ---: | ---: | ---: | --- |
| 基线 | 0 | 0 | 0 | 8,559,132 | 5,736,940 | compact |
| [charts](../packages/charts) | 8,996 | 0 | 3,560 | 8,564,159 | 7,715,616 | core |
| [datagrid](../packages/datagrid) | 18,670 | 0 | 7,863 | 8,570,063 | 7,717,990 | core |
| [forms](../packages/forms) | 11,179 | 0 | 4,767 | 8,564,891 | 7,716,112 | core |
| [history](../packages/history) | 9,617 | 0 | 3,951 | 8,564,053 | 5,741,861 | compact |
| [icons](../packages/icons) | 12,676 | 0 | 2,185 | 8,566,995 | 7,714,665 | core |
| [jobs](../packages/jobs) | 11,253 | 0 | 5,158 | 8,565,012 | 5,742,820 | compact |
| [kit](../packages/kit) | 12,737 | 0 | 1,495 | 8,565,858 | 5,740,451 | compact |
| [query](../packages/query) | 11,015 | 0 | 4,755 | 8,564,619 | 5,742,427 | compact |
| [statekit](../packages/statekit) | 21,903 | 0 | 12,611 | 8,569,355 | 7,720,891 | core |
| [testkit](../packages/testkit) | 8,059 | 0 | 569 | 8,563,260 | 5,739,847 | compact |
| [treeview](../packages/treeview) | 16,355 | 0 | 4,999 | 8,568,243 | 7,716,406 | core |
| [archive](../extensions/archive/package) | 5,086,351 | 947,704 | 1,764 | 9,137,621 | 8,289,157 | core |
| [docx](../extensions/docx/package) | 5,391,069 | 1,005,680 | 1,620 | 9,175,184 | 8,326,720 | core |
| [filekit](../extensions/filekit/package) | 3,342,442 | 643,388 | 2,494 | 8,943,647 | 8,095,183 | core |
| [pptx](../extensions/pptx/package) | 5,497,240 | 1,024,536 | 1,620 | 9,189,244 | 8,340,780 | core |
| [xlsx](../extensions/xlsx/package) | 10,791,873 | 2,014,336 | 3,342 | 9,793,516 | 8,945,052 | core |

### Windows x64

[原始 JSON](measurements/measure-windows-x64.json)

| 包 | 归档 | 原生 | 字节码 | none 成品 | auto 成品 | auto 模板 |
| --- | ---: | ---: | ---: | ---: | ---: | --- |
| 基线 | 0 | 0 | 0 | 10,066,906 | 8,465,370 | compact |
| [charts](../packages/charts) | 8,996 | 0 | 3,560 | 10,071,933 | 9,162,542 | core |
| [datagrid](../packages/datagrid) | 18,670 | 0 | 7,863 | 10,077,837 | 9,164,916 | core |
| [forms](../packages/forms) | 11,179 | 0 | 4,767 | 10,072,665 | 9,163,038 | core |
| [history](../packages/history) | 9,617 | 0 | 3,951 | 10,071,827 | 8,470,291 | compact |
| [icons](../packages/icons) | 12,676 | 0 | 2,185 | 10,074,769 | 9,161,591 | core |
| [jobs](../packages/jobs) | 11,253 | 0 | 5,158 | 10,072,786 | 8,471,250 | compact |
| [kit](../packages/kit) | 12,737 | 0 | 1,495 | 10,073,632 | 8,468,881 | compact |
| [query](../packages/query) | 11,015 | 0 | 4,755 | 10,072,393 | 8,470,857 | compact |
| [statekit](../packages/statekit) | 21,903 | 0 | 12,611 | 10,077,129 | 9,167,817 | core |
| [testkit](../packages/testkit) | 8,059 | 0 | 569 | 10,071,034 | 8,468,277 | compact |
| [treeview](../packages/treeview) | 16,355 | 0 | 4,999 | 10,076,017 | 9,163,332 | core |
| [archive](../extensions/archive/package) | 5,086,351 | 830,976 | 1,764 | 10,587,885 | 9,678,573 | core |
| [docx](../extensions/docx/package) | 5,391,069 | 888,320 | 1,620 | 10,625,366 | 9,716,054 | core |
| [filekit](../extensions/filekit/package) | 3,342,442 | 540,672 | 2,494 | 10,398,489 | 9,489,177 | core |
| [pptx](../extensions/pptx/package) | 5,497,240 | 909,312 | 1,620 | 10,638,421 | 9,729,109 | core |
| [xlsx](../extensions/xlsx/package) | 10,791,873 | 1,904,640 | 3,342 | 11,239,642 | 10,330,330 | core |

### Linux x64

[原始 JSON](measurements/measure-linux-x64.json)

| 包 | 归档 | 原生 | 字节码 | none 成品 | auto 成品 | auto 模板 |
| --- | ---: | ---: | ---: | ---: | ---: | --- |
| 基线 | 0 | 0 | 0 | 15,834,258 | 12,457,266 | compact |
| [charts](../packages/charts) | 8,996 | 0 | 3,560 | 15,839,285 | 14,646,054 | core |
| [datagrid](../packages/datagrid) | 18,670 | 0 | 7,863 | 15,845,189 | 14,648,428 | core |
| [forms](../packages/forms) | 11,179 | 0 | 4,767 | 15,840,017 | 14,646,550 | core |
| [history](../packages/history) | 9,617 | 0 | 3,951 | 15,839,179 | 12,462,187 | compact |
| [icons](../packages/icons) | 12,676 | 0 | 2,185 | 15,842,121 | 14,645,103 | core |
| [jobs](../packages/jobs) | 11,253 | 0 | 5,158 | 15,840,138 | 12,463,146 | compact |
| [kit](../packages/kit) | 12,737 | 0 | 1,495 | 15,840,984 | 12,460,777 | compact |
| [query](../packages/query) | 11,015 | 0 | 4,755 | 15,839,745 | 12,462,753 | compact |
| [statekit](../packages/statekit) | 21,903 | 0 | 12,611 | 15,844,481 | 14,651,329 | core |
| [testkit](../packages/testkit) | 8,059 | 0 | 569 | 15,838,386 | 12,460,173 | compact |
| [treeview](../packages/treeview) | 16,355 | 0 | 4,999 | 15,843,369 | 14,646,844 | core |
| [archive](../extensions/archive/package) | 5,086,351 | 931,312 | 1,764 | 16,400,271 | 15,207,119 | core |
| [docx](../extensions/docx/package) | 5,391,069 | 989,512 | 1,620 | 16,439,193 | 15,246,041 | core |
| [filekit](../extensions/filekit/package) | 3,342,442 | 635,712 | 2,494 | 16,216,610 | 15,023,458 | core |
| [pptx](../extensions/pptx/package) | 5,497,240 | 1,010,296 | 1,620 | 16,451,875 | 15,258,723 | core |
| [xlsx](../extensions/xlsx/package) | 10,791,873 | 1,954,312 | 3,342 | 17,031,992 | 15,838,840 | core |

## 复现

Rust 扩展依赖 [SDK 48df55a](https://github.com/LingHeChen/louvre-ui/tree/48df55a9a1689454e07f453e4bfdc69448583f3c)。包索引 SHA-256 为 `e28c605efe6237bd0727ff96052b3617edc6c187493da4644c2fca83133a7d43`。原始 JSON 记录各自 CLI 的 SHA-256。

按[安装与复验](VERIFY.md)准备好开发版 CLI 和通用索引。在仓库根目录运行导入对比和 [measure.py](../scripts/measure.py)。每个平台共构建 7 个导入用例、21 组双版本对照应用和 3 个原生构建变体。

```sh
python3 -B docs/measurements/imports.py --require-compact
python3 -B scripts/measure.py --out target/measure.json
python3 -B scripts/github_source.py 4cc837a5257cad17c3cfd3c53895798401415b6a --links target/linked.json
```
