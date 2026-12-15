# ADR-0002：采用系统内置 `libsqlite3` + WAL + FTS5（`trigram`）与磁盘分离存储

- **状态**：提议中（待架构评审确认）
- **日期**：2026-12-15

## 背景
超级剪贴板需要毫秒级检索数千条中英文文本、代码与截图后台 OCR 文字，同时支持 `copy_count` 累计、来源元信息、置顶保护与自动过期清理；AI 问答也需要持久化多轮会话与自定义快捷指令。

## 决策
1. 直接链接 macOS 系统自带 `libsqlite3`，在 `ScreenMindStorage` 中通过 `actor SQLiteStore` 封装类型安全的访问层，开启 `WAL` 与外键约束。
2. 剪贴板全文索引采用外部内容表 `FTS5` + `trigram` 分词器 + `INSERT/UPDATE/DELETE` 同步触发器；对 1–2 字符极短查询自动回退 `LIKE` 查询，兼顾中英文子串命中率与速度。
3. 使用 `PRAGMA user_version` 管理线性 Schema 迁移；图片原图与缩略图存放在 `Application Support/ScreenMind/media/`，数据库仅存相对路径，并由定时清理任务同步回收孤立媒体文件。

## 备选方案
- **SwiftData / CoreData**：不支持原生 FTS5，且在纯 SwiftPM 无 Xcode 环境下迁移调试不便。
- **GRDB.swift**：功能完善，但会引入额外外部 Swift 包依赖；当前仅 5 张核心表，自封装薄 `SQLiteStore` 维护成本更低。

## 影响
- **正向**：零第三方数据库依赖、中文无空格子串检索开箱即用、数据库体积极小。
- **权衡**：`ScreenMindStorage` 内部需谨慎管理 C 语句生命周期（`sqlite3_finalize`）与事务原子性，并覆盖迁移与触发器自动化测试。
