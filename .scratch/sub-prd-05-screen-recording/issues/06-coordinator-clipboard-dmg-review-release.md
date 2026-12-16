# Ticket 06: AppCoordinator 全链路闭环、剪贴板自动入库、DMG 分发、双轴 Review 与最终发布

Status: ready-for-agent
Spec: .scratch/sub-prd-05-screen-recording/spec.md
Blocked by: 04, 05

## Scope
1. 扩展 `ClipboardService` 新增 `ingestExportedFile(url:sourceAppName:)` 与防回环文件复制，录屏导出 GIF/MP4/MOV 成功后自动同步一条记录到超级剪贴板并支持一键粘贴。
2. 新增 `Sources/ScreenMindApp/AppCoordinator+Recorder.swift`：
   - 打通 `⇧⌘R`（空闲时启动选区、录制中时停止并进入工作台）、菜单栏入口（录屏中菜单栏显示红点与实时计时）、截图/贴图工具条「录制当前区域」免重框直录；
   - 接通工作台「当前帧贴图 / OCR / 发给 AI 分析」跨模块路由；
   - 在退出清理（`shutdown()`）时安全中止任何活动录屏并释放临时缓存。
3. 新增 `scripts/package-dmg.sh`：基于 macOS 原生 `hdiutil` 制作压缩只读 `.dmg`（含 `/Applications` 快捷方式），输出至 `dist/ScreenMind-0.1.0-arm64.dmg` 并打印 SHA-256。
4. 运行 `./scripts/test.sh` 全绿回归 + 并行双轴 Code Review（Standards + Spec）清零缺陷。
5. 以 `ScreenMind Local Dev` 稳定证书构建 Release `.output/ScreenMind.app`、验证签名与 `scripts/package-dmg.sh` 产物，同步更新 `docs/TASKS.md`、`docs/PROJECT_STRUCTURE.md`、`CHANGELOG.md` 并完成本地提交。
