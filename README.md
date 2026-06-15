# NXP NVM Flash Parser

解析 NXP KW45/K32W1 系列 MCU 的 NVM (Non-Volatile Memory) Flash 数据，从 Intel HEX 文件中提取配对信息、设备信息等结构化数据，生成 Markdown 报告和 JSON 数据。

## 使用方法

将 `.hex` 文件拖放到 `NXP_NVM_PARSER.bat` 上即可，报告生成在脚本同目录下。

### 适配不同芯片

编辑 `NVM_CONFIG.json`，修改 NVM 起始/结束地址：

```json
{
    "NvmStart": "0x12340000",
    "NvmEnd": "0x1234FFFF"
}
```

### 命令行

```powershell
powershell -File NXP_NVM_PARSER.ps1 -HexFile "path\to\file.hex" -NvmStart 0xEE000 -NvmEnd 0xFDFFF
```

## 输出

| 文件 | 格式 | 内容 |
|------|------|------|
| `XXDS_NVM_REPORT.md` | Markdown | 概览、条目摘要、逐条目当前值及历史记录、原始 Hex Dump |
| `XXDS_NVM_REPORT.json` | JSON | 结构化数据，便于程序处理 |

## 报告示例

```markdown
## 条目摘要
| 条目ID | MIT数 | 元素大小 | 元素索引范围 | 最新记录 |
|--------|-------|----------|-------------|---------|
| 0x0000 | 1     | 17       | 0-0         | 0xFD920 |
| 0x4011 | 296   | 32       | 0-25        | 0xFA6E0 |
```

- **0x0000**：设备序列号（17 字节 ASCII 字符串）
- **0x4011 / 0x4013**：BLE 配对数据（32/30 字节）
- **0x4014 / 0x4016**：配对描述符 / 计数器

## 原理

- 解析 Intel HEX 文件，定位 NVM 虚拟页
- 扫描 MIT (Meta Information Tag) 链表，重建各条目的最新数据
- 通过 Flash NVM 表或启发式算法推断元素大小
- 页头结构：PC(4B) + TableVersion(4B) + 填充(8B) = 16B，页首页尾镜像
