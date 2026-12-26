# 轻办表格引擎 · 可移植子集

从 [LingHeChen/qingban 的 engine](https://github.com/LingHeChen/qingban/tree/7d1843dab07bd9d4745a122fa0c11abae9789a09/engine) 提取，沿用原仓库的 [MITNC-1.0](LICENSE)。保留表格读取、分页、公式、格式、查询、CSV、行映射、数据清洗、空白工作簿及示例。

本目录独立构建。移除了窗口、系统打印、PDF、旧版二进制格式转换、绘图编辑、脚本分析和平台原生构建步骤。工作簿保存仍沿用原引擎的 ZIP 复制和 XML 编辑逻辑，保留未修改的资源。修改单元格不会刷新图表缓存。涉及图形定位和跨表复杂引用的结构修改，应先在副本上验证。扩展只导出新文件。

上游升级时，先比较 `engine/src/office` 的表格、公式、ZIP 源与 XML 工具，`engine/src/extension/{csv,xlsx}_rows.rs`、`engine/src/clean` 和 `engine/src/text_file.rs`。运行工作区测试和 5 万行工作簿复验。
