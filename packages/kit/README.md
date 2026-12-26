# kit

使用 Louvre UI 自带主题、焦点和状态绑定。安装此包无需安装图标库或其他依赖。给控件传入稳定的 id。主题令牌遵循 `ui.theme`，支持自定义配色及亮暗切换。

```luau
local ui = require("ui")
local kit = require("kit")
local enabled = ui.state(true)
return kit.Section{title="偏好设置",
    kit.Setting{title="自动保存",description="在本机保留当前草稿",
        control=ui.Toggle{id="sync",label="自动保存",model=enabled}},
}
```

- Button 提供 primary、secondary 和 quiet。只传 icon 时必须提供无障碍 label。可注入任意图标节点。
- Sidebar 使用字符串 selected 状态、稳定的 items[].key 和可选的 onChange。Toolbar 和 Section 接收标题及任意子节点。Setting 配置一行标题、说明和操作。
- Empty、Notice 支持操作按钮。Loading 接受 0 到 100 的 progress，缺省使用呼吸动画。

完整接口见 [types.luau](types.luau)。
