# icons

40 个原创线性图标，使用 24 × 24 坐标绘制。单个图标默认 20 个逻辑像素，尺寸范围 8 到 512。可以用固定色值、主题令牌或动态颜色绑定。

```luau
local icons = require("icons")
local ui = require("ui")
return ui.Row{icons.folder{size=24, color="$accent"}, icons.search()}
```

直接引用名称，构建器能移除未使用的图标。需要根据字符串选择时，先创建局部映射，例如 `local choices = {open=icons.folder, find=icons.search}`。

`folder`、`folderOpen`、`file`、`search`、`filter`、`grid`、`upload`、`download`、`importFile`、`exportFile`、`save`、`trash`、`disk`、`home`、`chart`、`settings`、`plus`、`minus`、`close`、`check`、`left`、`right`、`up`、`down`、`copy`、`refresh`、`edit`、`clock`、`info`、`warning`、`archive`、`list`、`sun`、`moon`、`undo`、`redo`、`play`、`stop`、`menu`、`sort`

启用 Canvas 渲染器。无原生扩展、额外目录访问或网络权限。
