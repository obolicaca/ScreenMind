# Ticket 04: 阶段一录前选区参数覆盖层与阶段二红框/悬浮 HUD/圈注/特效层

Status: ready-for-agent
Spec: .scratch/sub-prd-05-screen-recording/spec.md
Blocked by: 02

## Scope
1. 新增 `Sources/ScreenMindApp/Recorder/RecordingSetupOverlayController.swift`：
   - 独立 `⇧⌘R` / 菜单栏进入的多屏录前覆盖层，支持 `全屏` / `自由框选` / `16:9` / `4:3` / `1:1` 切换、拖拽/微调选区、实时分辨率显示及无阴影极简底部录前参数条（系统音、麦克风、鼠标波纹、按键回显、3s 倒计时、60/30 fps、取消、`开始录制`）。
2. 新增 `Sources/ScreenMindApp/Recorder/RecordingActiveHUDController.swift`：
   - 倒计时覆盖显示（3-2-1，可跳过/取消）；
   - 不入画的点击穿透红框边界窗（`RecordingBorderPanel`）+ 顶部 `● REC 00:xx` 徽标；
   - 不入画的无阴影悬浮控制 HUD（`RecordingHUDPanel`）：实时时长、实时体积、音频电平跳动条、`暂停/继续`、`画笔圈重点`（含清屏）、`丢弃重录`、`停止并剪辑导出`；
   - 可入画的临时圈注画笔层（`RecordingLiveAnnotationPanel`）与鼠标点击波纹/快捷键回显特效层（`RecordingEffectsOverlayPanel`）。
3. 所有纯图标按钮统一使用 `.darkTooltip(...)`，悬浮面板遵循零外扩阴影不变量。
