# charts

纯 Luau 的柱状图、折线图、迷你趋势图。图表接受当前聚合值，可放在 ui.binding 中跟随页面变化。label 用于说明序列的含义，颜色可指定主题变量或十六进制值。

```luau
local charts = require("charts")
return charts.Bar{label="每日净收入", values={-8, 0, 12, 5}, width=240, height=80}
```

柱状图自动包含零线，最多 128 项。折线和迷你图最多 256 个点。大数据先在数据源侧分组汇总。空序列显示占位文字。
