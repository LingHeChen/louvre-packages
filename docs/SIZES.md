# 安装一个包会带来多大的应用？

下面是 [Louvre UI 56bedab](https://github.com/LingHeChen/louvre-ui/tree/56bedab3c0dac6dc4b71ad85ad4ee8aadb2bc2fe) 与 [15 个包的同一份索引](https://github.com/LingHeChen/louvre-packages/actions/runs/51979927000) 的结果。所有数字均为字节，按成品内普通文件的长度相加。平台、系统工具链和压缩内容都会影响结果。

## 只改变导入方式

在 Apple Silicon 上将同一份纯 Luau 模块分别作为相对路径模块和项目包使用。模块导出 32 个返回文本的函数，入口静态调用两个。两次构建均裁掉 30 个函数，剩余模块字节码均为 322 B。

| 框架提交 | 相对路径模块 | 项目包 | 同一提交内的增量 | 运行时模板 |
| --- | ---: | ---: | ---: | --- |
| [b3e37b8](https://github.com/LingHeChen/louvre-ui/tree/b3e37b8687d19c925260caadb439ca496baa1a54) | 4,883,431 | 6,420,270 | 1,536,839 | compact → core |
| [56bedab](https://github.com/LingHeChen/louvre-ui/tree/56bedab3c0dac6dc4b71ad85ad4ee8aadb2bc2fe) | 4,900,135 | 4,900,174 | 39 | 均为 compact |

[运行时选择修复](https://github.com/LingHeChen/louvre-ui/commit/dbe8a69)允许静态分析能够证明只需要基础能力的包继续使用紧凑模板。旧版本额外的 1.47 MiB 来自一次模板切换。39 B 也只代表这个例子。修复后还测试了直接写在入口、Canvas 和动态查找共 [7 种用例](measurements/imports-macos-arm64.json)，删掉测试项目、CLI 和安装缓存后逐例复核独立运行时的节点。框架的 [回归测试](https://github.com/LingHeChen/louvre-ui/blob/56bedab3c0dac6dc4b71ad85ad4ee8aadb2bc2fe/scripts/smoke_optimize.py) 会同时检查保守回退。

## 三个完整应用

每个示例都在测试清单里声明全部 15 个包，其中包含 5 个原生扩展。两次使用同一份示例源码、应用名和输入包。`none` 关闭裁剪。`auto` 只带实际引用的包及当前平台的原生程序。每次构建后启动成品执行 `--louvre-check`，并从分析报告核对保留的依赖名。

| 平台 | 示例 | none | auto | 减少 | 保留的包数 | 原生程序 |
| --- | --- | ---: | ---: | ---: | ---: | --- |
| macOS arm64 | [订单核对台](../examples/orders) | 10,670,264 | 8,431,448 | 21.0% | 6 | xlsx |
| macOS arm64 | [文档校对台](../examples/documents) | 10,668,009 | 8,445,245 | 20.8% | 5 | docx、pptx |
| macOS arm64 | [文件透视](../examples/files) | 10,671,190 | 8,163,421 | 23.5% | 8 | archive、filekit |

## 单包探针

每个平台另建一份只使用文本的基线和 15 个单包应用。`kit` 创建一个按钮，`charts` 显示迷你趋势图，`icons` 引用 `folder` 和 `search`，40 个图标中裁掉 38 个。其余探针检查一个公共导出并绘制文本。每组对比独立应用的节点标识、文本和种类。实际文件操作由[集成测试](VERIFY.md)覆盖。

归档列是可下载的通用 `.lvpk` 文件大小。原生列是内含的当前平台未压缩程序。字节码列是自动裁剪后的包字节码。成品还包括运行时、压缩载荷和许可声明。不同成品可能选用不同模板，表中列值不可直接相加。

### macOS arm64

[原始 JSON](measurements/measure-macos-arm64.json)

| 包 | 归档 | 原生 | 字节码 | none 成品 | auto 成品 | auto 模板 |
| --- | ---: | ---: | ---: | ---: | ---: | --- |
| 基线 | 0 | 0 | 0 | 7,171,148 | 4,899,852 | compact |
| [charts](../packages/charts) | 8,996 | 0 | 3,560 | 7,176,175 | 6,458,032 | core |
| [datagrid](../packages/datagrid) | 18,670 | 0 | 7,863 | 7,182,079 | 6,460,406 | core |
| [forms](../packages/forms) | 11,179 | 0 | 4,767 | 7,176,907 | 6,458,528 | core |
| [history](../packages/history) | 9,617 | 0 | 3,951 | 7,176,068 | 4,904,772 | compact |
| [icons](../packages/icons) | 12,676 | 0 | 2,185 | 7,179,011 | 6,457,080 | core |
| [jobs](../packages/jobs) | 11,253 | 0 | 5,158 | 7,177,028 | 4,905,732 | compact |
| [kit](../packages/kit) | 12,737 | 0 | 1,495 | 7,177,874 | 4,903,362 | compact |
| [query](../packages/query) | 11,015 | 0 | 4,755 | 7,176,634 | 4,905,338 | compact |
| [testkit](../packages/testkit) | 8,059 | 0 | 569 | 7,175,275 | 4,902,759 | compact |
| [treeview](../packages/treeview) | 16,355 | 0 | 4,999 | 7,180,259 | 6,458,822 | core |
| [archive](../extensions/archive/package) | 5,085,576 | 995,520 | 1,764 | 7,755,867 | 7,037,803 | core |
| [docx](../extensions/docx/package) | 5,391,010 | 1,049,744 | 1,620 | 7,796,465 | 7,078,401 | core |
| [filekit](../extensions/filekit/package) | 3,342,359 | 664,416 | 2,494 | 7,552,169 | 6,834,105 | core |
| [pptx](../extensions/pptx/package) | 5,496,681 | 1,068,720 | 1,620 | 7,810,017 | 7,091,953 | core |
| [xlsx](../extensions/xlsx/package) | 10,792,410 | 2,091,184 | 3,342 | 8,407,655 | 7,689,591 | core |

## 复现

本轮单包和完整应用数据来自使用 GitHub 构建的 Apple Silicon CLI 所做的本机复测。包索引 SHA-256 为 `444a33d61d3f6aa20b8da5e1ddd05570d258111e8a3bcdc09148bec986ab055a`。原始 JSON 记录各自 CLI 的 SHA-256。

按[安装与复验](VERIFY.md)准备好开发版 CLI 和通用索引。用 [measure.py](../scripts/measure.py) 在仓库根目录执行 19 组、共 38 次打包。

```sh
python3 -B scripts/measure.py --out target/measure.json
```
