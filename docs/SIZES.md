# 安装一个包会带来多大的应用？

以下结果来自本机 Apple Silicon 验证。使用 [Louvre UI 48df55a](https://github.com/LingHeChen/louvre-ui/tree/48df55a9a1689454e07f453e4bfdc69448583f3c) 与[包含 15 个包的通用索引](https://github.com/LingHeChen/louvre-packages/actions/runs/51984351362)。所有体积均为字节，按成品内普通文件长度相加。平台、系统工具链和压缩内容都会影响结果。

## 只改变导入方式

同一个纯 Luau 模块分别作为相对路径模块和项目包使用。模块导出 32 个返回文本的函数，入口静态调用两个。两种构建均裁掉 30 个函数，剩余模块字节码均为 322 B。导入方式是每行对比中唯一的变量。

| 平台与 CLI | 相对路径模块 | 项目包 | 增加 | 运行时模板 |
| --- | ---: | ---: | ---: | --- |
| macOS arm64 · [b3e37b8](https://github.com/LingHeChen/louvre-ui/tree/b3e37b8687d19c925260caadb439ca496baa1a54) | 4,883,431 | 6,420,270 | 1,536,839 | compact → core |
| [macOS arm64 · v0.5.0](measurements/imports-v050-macos-arm64.json) | 4,883,447 | 6,420,302 | 1,536,855 | compact → core |
| [macOS arm64 · 48df55a](measurements/imports-macos-arm64.json) | 4,884,199 | 4,884,238 | 39 | 均为 compact |

[运行时选择修复](https://github.com/LingHeChen/louvre-ui/commit/dbe8a69)允许经静态分析确认只需要基础能力的纯 Luau 包继续使用紧凑模板。旧版本额外的 1.47 MiB 来自一次模板切换。当前差值只代表这个例子，不能用它估计每个包的固定成本。

[导入对比脚本](measurements/imports.py)另测了直接写在入口、Canvas 和动态查找等共 7 种用例。删掉测试项目、CLI 和安装缓存后，逐例复核独立运行时节点。动态查找整张图标表时保留全部函数，先映射到两个名称再查找时移除其余 30 个。


## 三个完整应用

每个示例都在测试清单里声明全部 15 个包，其中包含 5 个原生扩展。两次使用同一份示例源码、应用名和输入包。`none` 关闭裁剪。`auto` 只带实际引用的包及当前平台的原生程序。每次构建后启动成品执行 `--louvre-check`，并从分析报告核对保留的依赖名。

| 平台 | 示例 | none | auto | 减少 | 保留的包数 | 原生程序 |
| --- | --- | ---: | ---: | ---: | ---: | --- |
| macOS arm64 | [订单核对台](../examples/orders) | 10,654,602 | 8,415,630 | 21.0% | 6 | xlsx |
| macOS arm64 | [文档校对台](../examples/documents) | 10,652,347 | 8,429,580 | 20.9% | 5 | docx、pptx |
| macOS arm64 | [文件透视](../examples/files) | 10,655,528 | 8,147,604 | 23.5% | 8 | archive、filekit |

## 单包探针

每个平台另建一份只使用文本的基线和 15 个单包应用。`kit` 创建一个按钮，`charts` 显示迷你趋势图，`icons` 引用 `folder` 和 `search`，40 个图标中裁掉 38 个。其余探针检查一个公共导出并绘制文本。每组对比独立应用的节点标识、文本和种类。实际文件操作由[集成测试](VERIFY.md)覆盖。

归档列是可下载的通用 `.lvpk` 文件大小。原生列是内含的当前平台未压缩程序。字节码列是自动裁剪后的包字节码。成品还包括运行时、压缩载荷和许可声明。不同成品可能选用不同模板，表中列值不可直接相加。

### macOS arm64

[原始 JSON](measurements/measure-macos-arm64.json)

| 包 | 归档 | 原生 | 字节码 | none 成品 | auto 成品 | auto 模板 |
| --- | ---: | ---: | ---: | ---: | ---: | --- |
| 基线 | 0 | 0 | 0 | 7,155,324 | 4,883,916 | compact |
| [charts](../packages/charts) | 8,996 | 0 | 3,560 | 7,160,351 | 6,442,128 | core |
| [datagrid](../packages/datagrid) | 18,670 | 0 | 7,863 | 7,166,255 | 6,444,502 | core |
| [forms](../packages/forms) | 11,179 | 0 | 4,767 | 7,161,083 | 6,442,624 | core |
| [history](../packages/history) | 9,617 | 0 | 3,951 | 7,160,245 | 4,888,837 | compact |
| [icons](../packages/icons) | 12,676 | 0 | 2,185 | 7,163,187 | 6,441,177 | core |
| [jobs](../packages/jobs) | 11,253 | 0 | 5,158 | 7,161,204 | 4,889,796 | compact |
| [kit](../packages/kit) | 12,737 | 0 | 1,495 | 7,162,050 | 4,887,427 | compact |
| [query](../packages/query) | 11,015 | 0 | 4,755 | 7,160,811 | 4,889,403 | compact |
| [testkit](../packages/testkit) | 8,059 | 0 | 569 | 7,159,452 | 4,886,823 | compact |
| [treeview](../packages/treeview) | 16,355 | 0 | 4,999 | 7,164,435 | 6,442,918 | core |
| [archive](../extensions/archive/package) | 5,086,351 | 995,504 | 1,764 | 7,740,011 | 7,021,867 | core |
| [docx](../extensions/docx/package) | 5,391,069 | 1,049,744 | 1,620 | 7,780,648 | 7,062,504 | core |
| [filekit](../extensions/filekit/package) | 3,342,442 | 664,432 | 2,494 | 7,536,388 | 6,818,244 | core |
| [pptx](../extensions/pptx/package) | 5,497,240 | 1,068,720 | 1,620 | 7,794,344 | 7,076,200 | core |
| [xlsx](../extensions/xlsx/package) | 10,791,873 | 2,091,184 | 3,342 | 8,391,838 | 7,673,694 | core |

## 复现

包索引 SHA-256 为 `d16a57bd744c0dd60ba54fe9847836396d9c68d34aae4c8fba145768aef9c7f6`。原始 JSON 记录各自 CLI 的 SHA-256。

按[安装与复验](VERIFY.md)准备好开发版 CLI 和通用索引。在仓库根目录运行导入对比和 [measure.py](../scripts/measure.py)。每个平台共构建 7 个导入用例和 19 组双版本对照应用。

```sh
python3 -B docs/measurements/imports.py --require-compact
python3 -B scripts/measure.py --out target/measure.json
```
