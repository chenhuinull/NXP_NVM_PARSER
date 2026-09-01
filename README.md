# NXP NVM PARSER

解析 NXP KW45/K32W1 系列 MCU 的 NVM (Non-Volatile Memory) Flash 数据，从 Intel HEX 文件中提取配对信息、设备信息等结构化数据，生成 Markdown 报告。

## 使用方法

### 拖放（推荐）

将 `.hex` 文件拖放到 `Run.bat` 上即可，报告生成在脚本同目录下：

- `{HEX文件名}_NVM_REPORT.md`

### 适配不同芯片

编辑 `config.json`，修改 NVM 起始/结束地址：

```json
{
    "NvmStart": "0xEE000",
    "NvmEnd": "0xFDFFF"
}
```

BAT 和直接运行 PowerShell 脚本都会自动读取该配置。

### 命令行

```powershell
# 显式指定 NVM 范围
powershell -File Parser.ps1 -HexFile "path\to\file.hex" -NvmStart 0xEE000 -NvmEnd 0xFDFFF

# 不指定范围时自动读取脚本同目录的 config.json
powershell -File Parser.ps1 -HexFile "path\to\file.hex" -Output "path\to\report.md"
```

## 输出

| 文件 | 格式 | 内容 |
|------|------|------|
| `{HEX文件名}_NVM_REPORT.md` | Markdown (UTF-8) | 概览、Flash NVM表、条目摘要、逐条目当前值及历史记录、全部变动时间线、原始 Hex Dump |

## 报告示例

### 概览

| 项目 | 详情 |
|------|------|
| 页面1 (活动页) | 0xEE000-0xF5FFF, PC=41, TV=0, EndPC=41, 有效 |
| 页面2 (空白页) | 0xF6000-0xFDFFF, 空白 (全0xFF) |
| MIT区域 | 0xEE010 - 0xEF5D7 (每个8B, 16B对齐) |
| MIT总数 | 349 (数据: 287, 删除: 62) |

### 条目摘要

| 条目ID | MIT数 | 数据 | 删除 | 元素大小 | 元素索引范围 | 最新记录 |
|--------|-------|------|------|---------|-------------|---------|
| 0x0000 | 1     | 1    | 0    | 17      | 0-0         | 0xFD920 |
| 0x4011 | 296   | 161  | 135  | 32      | 0-25        | 0xFA6E0 |

典型条目 ID：

- **0x0000**：设备序列号（17 字节 ASCII 字符串）
- **0x0001**：设备/硬件信息（52 字节）
- **0x4011 / 0x4013**：BLE 配对数据（32/30 字节）
- **0x4014 / 0x4016**：配对描述符 / 配对计数器（28/4 字节）

## 原理

- 解析 Intel HEX 文件（支持扩展线性地址记录 type 04 和扩展段地址记录 type 02）
- NVM 保留区由两个等大的虚拟页组成；通过页计数器 PC（页首与页尾各写一份）判定页面有效性，PC 较大者为活动页
- 页头结构：PC(4B) + TableVersion(4B) + 填充(8B) = 16B，页首页尾镜像
- 页头之后可选存放 Flash NVM 表（标记 0x4254 "TB"，每条目 8B：entryID/entryType/elemCnt/elemSz），其后为 MIT 区
- MIT 结构：VSB(1B) + entryID(2B) + elemIdx(2B) + recordOffset(2B) + VEB(1B) = 8B，按 16B 槽位对齐存放
  - VSB=VEB=0xAA：单个元素记录；VSB=VEB=0x55：完整条目记录
  - recordOffset=0x0000：删除标记（条目注销）
- 扫描全部 MIT，重建各条目的最新数据：同一元素取 MIT 地址最大（最新）的记录
- 元素大小优先取自 Flash NVM 表，否则按相邻记录间隙与数据尾部 0xFF 填充启发式推断（众数投票）
- 记录数据从页尾向低地址增长，MIT 从页头向高地址增长
