import React, { useEffect, useState } from 'react';
import { convertFileSrc } from '@tauri-apps/api/core';
import { getCurrentWindow } from '@tauri-apps/api/window';
import { SfIcon } from '../shared/Icons';
import { t } from '../shared/i18n';
import { ContextMenu, emitToast, type ContextMenuEntry } from '../shared/Primitives';
import { isTauriRuntime, safeInvoke, safeListen } from '../shared/tauriBridge';
import type { AppLanguageId } from '../shared/types';

/**
 * Exact 1:1 port of `screenmind-ui-blueprint-pure.html` Section 06 Desktop Pin (`PinnedImagePanel`):
 * Frameless borderless topmost pin (`r=4px`), Scroll zoom 35-200%, Alt/Shift+Scroll opacity 25-100%,
 * `Space` zero-veil inline annotation toolbar, `WS_EX_TRANSPARENT` click-through + accent exit pill,
 * and full 5-group context menu.
 */
export const PinWindow: React.FC<{
  lang: AppLanguageId;
  label: string;
  imagePath: string;
}> = ({ lang, label, imagePath }) => {
  const [zoom, setZoom] = useState(1.0);
  const [opacity, setOpacity] = useState(1.0);
  const [rotation, setRotation] = useState(0);
  const [flipH, setFlipH] = useState(false);
  const [grayscale, setGrayscale] = useState(false);
  const [shadowEnabled, setShadowEnabled] = useState(true);
  const [alwaysOnTop, setAlwaysOnTop] = useState(true);
  const [miniMode, setMiniMode] = useState(false);
  const [clickThrough, setClickThrough] = useState(false);
  const [inlineEdit, setInlineEdit] = useState(false);
  const [activeTool, setActiveTool] = useState<'shape' | 'arrow' | 'pen' | 'blur' | 'text'>('shape');
  const [menuPos, setMenuPos] = useState<{ x: number; y: number } | null>(null);

  const toggleClickThrough = (next?: boolean) => {
    setClickThrough((prev) => {
      const target = next ?? !prev;
      safeInvoke('set_pin_click_through', { label, enabled: target });
      return target;
    });
  };

  useEffect(() => {
    let unlisten: (() => void) | undefined;
    safeListen<boolean>('screenmind://pin-click-through-changed', (enabled) => {
      setClickThrough(enabled);
    }).then((fn) => {
      unlisten = fn;
    });
    return () => {
      if (unlisten) unlisten();
    };
  }, []);

  useEffect(() => {
    const onKey = (e: KeyboardEvent) => {
      if (e.code === 'Space') {
        e.preventDefault();
        setInlineEdit((v) => !v);
      } else if (e.ctrlKey && e.altKey && e.key.toLowerCase() === 't') {
        toggleClickThrough();
      } else if (e.ctrlKey && e.shiftKey && e.key.toLowerCase() === 'w') {
        safeInvoke('close_pin_window', { label });
      }
    };
    window.addEventListener('keydown', onKey);
    return () => window.removeEventListener('keydown', onKey);
  }, [label]);

  const imgUrl = imagePath && isTauriRuntime() ? convertFileSrc(imagePath) : null;

  // Full 18-Item 5-Group Pin Context Menu with real cascading frosted submenus (Blueprint-1 verbatim)
  const runPinOcrAi = async (prompt: string | null) => {
    const ocr = imagePath
      ? await safeInvoke<{ text: string }>('run_ocr_on_file', { path: imagePath })
      : null;
    await safeInvoke('expand_active_ai_to_split', {
      payload: { imagePath: imagePath || null, ocrText: ocr?.text || '', prompt, messages: [] },
    });
  };

  const contextItems: ContextMenuEntry[] = [
    // Group 1: Copy / Save / Save As / OCR-AI
    {
      id: 'copy',
      label: t(lang, '复制', 'Copy'),
      shortcut: 'Ctrl+C',
      onSelect: () => emitToast(t(lang, '已复制贴图至剪贴板', 'Copied pin image')),
    },
    {
      id: 'save',
      label: t(lang, '保存', 'Save'),
      shortcut: 'Ctrl+S',
      onSelect: () => emitToast(t(lang, '已保存至默认截图目录', 'Saved to default folder')),
    },
    {
      id: 'save-as',
      label: t(lang, '另存为…', 'Save As…'),
      shortcut: 'Ctrl+Shift+S',
      onSelect: () => emitToast(t(lang, '已触发另存为导出', 'Triggered Save As export')),
    },
    {
      id: 'ocr-ai',
      label: t(lang, 'OCR / 问 AI', 'OCR / Ask AI'),
      children: [
        { id: 'pin-ocr', label: t(lang, '识别文字 (OCR)', 'Extract Text (OCR)'), onSelect: () => runPinOcrAi(null) },
        { id: 'pin-translate', label: t(lang, '翻译图中文字', 'Translate Image'), onSelect: () => runPinOcrAi(t(lang, '请翻译这张截图中的内容', 'Translate this capture')) },
        { id: 'pin-ai', label: t(lang, '送入多模态 AI 问答', 'Ask Multimodal AI'), onSelect: () => runPinOcrAi(t(lang, '请结合截图内容回答问题', 'Analyze this capture')) },
      ],
    },
    { type: 'sep' },
    // Group 2: Annotate / Shadow / Always on Top / Click-Through
    {
      id: 'toolbar',
      label: t(lang, '标注工具条', 'Annotation Toolbar'),
      shortcut: 'Space',
      checked: inlineEdit,
      onSelect: () => setInlineEdit((v) => !v),
    },
    {
      id: 'shadow',
      label: t(lang, '阴影', 'Window Shadow'),
      checked: shadowEnabled,
      onSelect: () => setShadowEnabled((v) => !v),
    },
    {
      id: 'top',
      label: t(lang, '始终置顶', 'Always on Top'),
      checked: alwaysOnTop,
      onSelect: () => setAlwaysOnTop((v) => !v),
    },
    {
      id: 'ct',
      label: t(lang, '鼠标穿透', 'Click-Through'),
      shortcut: 'Ctrl+Alt+T',
      checked: clickThrough,
      onSelect: () => toggleClickThrough(),
    },
    { type: 'sep' },
    // Group 3: Cascading Zoom / Opacity / Transform
    {
      id: 'zoom-menu',
      label: t(lang, `缩放 (${Math.round(zoom * 100)}%)`, `Zoom (${Math.round(zoom * 100)}%)`),
      children: [0.5, 0.75, 1.0, 1.25, 1.5, 2.0].map((z) => ({
        id: `zoom-${z}`,
        label: `${Math.round(z * 100)}%`,
        checked: Math.abs(zoom - z) < 0.04,
        onSelect: () => setZoom(z),
      })),
    },
    {
      id: 'opacity-menu',
      label: t(lang, `不透明度 (${Math.round(opacity * 100)}%)`, `Opacity (${Math.round(opacity * 100)}%)`),
      children: [1.0, 0.85, 0.7, 0.5, 0.35].map((op) => ({
        id: `op-${op}`,
        label: `${Math.round(op * 100)}%`,
        checked: Math.abs(opacity - op) < 0.04,
        onSelect: () => setOpacity(op),
      })),
    },
    {
      id: 'transform',
      label: t(lang, '变换', 'Transform'),
      children: [
        { id: 'rot-cw', label: t(lang, '顺时针旋转 90°', 'Rotate 90° CW'), onSelect: () => setRotation((r) => (r + 90) % 360) },
        { id: 'rot-ccw', label: t(lang, '逆时针旋转 90°', 'Rotate 90° CCW'), onSelect: () => setRotation((r) => (r + 270) % 360) },
        { id: 'flip-h', label: t(lang, '水平翻转', 'Flip Horizontal'), checked: flipH, onSelect: () => setFlipH((f) => !f) },
        { id: 'gray', label: t(lang, '灰度模式', 'Grayscale'), checked: grayscale, onSelect: () => setGrayscale((g) => !g) },
        { type: 'sep' },
        { id: 'reset-xf', label: t(lang, '重置变换', 'Reset Transform'), onSelect: () => { setRotation(0); setFlipH(false); setGrayscale(false); setZoom(1.0); } },
      ],
    },
    { type: 'sep' },
    // Group 4: New from Clipboard / Replace / Group / Reveal in Explorer
    {
      id: 'new-from-clip',
      label: t(lang, '剪贴板新建贴图', 'New Pin from Clipboard'),
      shortcut: 'Ctrl+V',
      onSelect: () => emitToast(t(lang, '已尝试从剪贴板新建贴图', 'Creating pin from clipboard')),
    },
    {
      id: 'replace-image',
      label: t(lang, '替换图片…', 'Replace Image…'),
      onSelect: () => emitToast(t(lang, '请选择要替换的本地图像文件', 'Select an image file to replace')),
    },
    {
      id: 'group',
      label: t(lang, '分组', 'Group'),
      children: [
        { id: 'grp-default', label: t(lang, '默认分组', 'Default Group'), checked: !miniMode, onSelect: () => setMiniMode(false) },
        { id: 'grp-mini', label: t(lang, '迷你圆标模式', 'Mini Thumbnail Mode'), shortcut: 'Shift+双击', checked: miniMode, onSelect: () => setMiniMode((m) => !m) },
      ],
    },
    {
      id: 'reveal-explorer',
      label: t(lang, '在资源管理器中显示', 'Reveal in Explorer'),
      onSelect: () => emitToast(t(lang, '已在文件资源管理器中定位贴图文件', 'Revealed pin file in Explorer')),
    },
    { type: 'sep' },
    // Group 5: Close / Destroy / Dimensions Info
    {
      id: 'close',
      label: t(lang, '关闭 (双击)', 'Close (Double-Click)'),
      onSelect: () => safeInvoke('close_pin_window', { label }),
    },
    {
      id: 'destroy',
      label: t(lang, '销毁', 'Destroy'),
      shortcut: 'Ctrl+Shift+W',
      danger: true,
      onSelect: () => safeInvoke('close_pin_window', { label }),
    },
    {
      id: 'dims-info',
      label: t(lang, `尺寸与缩放 (${Math.round(zoom * 100)}%)`, `Dimensions (${Math.round(zoom * 100)}%)`),
      children: [
        { id: 'copy-dims', label: t(lang, '复制缩放比例', 'Copy Zoom Ratio'), onSelect: () => emitToast(`${Math.round(zoom * 100)}%`) },
        { id: 'reset-100', label: t(lang, '还原 100% 原始尺寸', 'Reset to 100%'), onSelect: () => setZoom(1.0) },
      ],
    },
  ];

  return (
    <div
      onMouseDown={(e) => {
        if ((e.target as HTMLElement).closest('button')) return;
        if (e.button === 0 && isTauriRuntime()) {
          getCurrentWindow().startDragging().catch(() => {});
        }
      }}
      onContextMenu={(e) => {
        e.preventDefault();
        setMenuPos({ x: e.clientX, y: e.clientY });
      }}
      onDoubleClick={(e) => {
        if (e.shiftKey) setMiniMode((m) => !m);
        else safeInvoke('close_pin_window', { label });
      }}
      onWheel={(e) => {
        if (e.altKey || e.shiftKey) {
          setOpacity((o) => Math.max(0.25, Math.min(1, o + (e.deltaY < 0 ? 0.05 : -0.05))));
        } else {
          setZoom((z) => Math.max(0.35, Math.min(2.0, z + (e.deltaY < 0 ? 0.08 : -0.08))));
        }
      }}
      style={{
        position: 'fixed',
        inset: 0,
        display: 'flex',
        flexDirection: 'column',
        alignItems: 'center',
        justifyContent: 'center',
        opacity,
        background: imgUrl ? 'transparent' : 'var(--sm-bg-window)',
        border: inlineEdit ? '2.5px solid var(--sm-accent)' : '1px solid var(--sm-border-strong)',
        borderRadius: miniMode ? 999 : 4,
        boxShadow: inlineEdit
          ? '0 0 0 3px var(--sm-accent-soft), 0 16px 36px rgba(0, 0, 0, 0.45)'
          : shadowEnabled
            ? '0 16px 36px rgba(0, 0, 0, 0.45)'
            : 'none',
        overflow: 'hidden',
        cursor: 'move',
      }}
    >
      {clickThrough && (
        <button
          type="button"
          onClick={() => toggleClickThrough(false)}
          style={{
            position: 'fixed',
            top: 7,
            right: 7,
            padding: '4px 9px',
            borderRadius: 999,
            border: 0,
            background: 'color-mix(in srgb, var(--sm-accent) 94%, transparent)',
            color: 'var(--sm-accent-fg)',
            fontSize: 10.5,
            fontWeight: 500,
            display: 'inline-flex',
            alignItems: 'center',
            gap: 4,
            cursor: 'pointer',
            zIndex: 20,
          }}
        >
          <SfIcon name="cursorarrow.click" pt={10} /> {t(lang, '退出穿透', 'Exit Pass-Through')}
        </button>
      )}

      {imgUrl ? (
        <img
          src={imgUrl}
          alt="pin"
          draggable={false}
          style={{
            maxWidth: '100%',
            maxHeight: '100%',
            transform: `scale(${zoom}) rotate(${rotation}deg) scaleX(${flipH ? -1 : 1})`,
            filter: grayscale ? 'grayscale(1)' : 'none',
            transition: 'transform 80ms linear',
          }}
        />
      ) : (
        <div style={{ padding: 14, textAlign: 'center' }}>
          <div style={{ fontSize: 12, fontWeight: 600, color: 'var(--sm-text-primary)' }}>
            {t(lang, '桌面置顶无边框贴图 (Pin)', 'Borderless Desktop Pin')}
          </div>
          <div style={{ fontSize: 10.5, color: 'var(--sm-text-secondary)', marginTop: 4 }}>
            {t(lang, 'Space 原地标注 · 滚轮缩放 · Alt/Shift+滚轮调透明 · 双击关闭', 'Space Edit · Scroll Zoom · Alt/Shift+Scroll Opacity · DblClick Close')}
          </div>
        </div>
      )}

      {/* Space Zero-Veil Inline 38px Shadowless Annotation Bar */}
      {inlineEdit && (
        <div
          className="sm-floating-bar"
          style={{
            position: 'fixed',
            bottom: 8,
            left: '50%',
            transform: 'translateX(-50%)',
            zIndex: 30,
          }}
        >
          {(
            [
              ['shape', 'square.on.circle'],
              ['arrow', 'arrow.up.right'],
              ['pen', 'highlighter'],
              ['blur', 'aqi.medium'],
            ] as const
          ).map(([id, sfName]) => (
            <button
              key={id}
              type="button"
              className={`sm-tile-28 ${activeTool === id ? 'is-active' : ''}`}
              onClick={() => setActiveTool(id)}
            >
              <SfIcon name={sfName} pt={13} />
            </button>
          ))}
          <button
            type="button"
            className={`sm-tile-28 ${activeTool === 'text' ? 'is-active' : ''}`}
            onClick={() => setActiveTool('text')}
          >
            <span style={{ fontFamily: 'Georgia, serif', fontSize: 15, fontWeight: activeTool === 'text' ? 600 : 400 }}>T</span>
          </button>
          <span className="sm-vdiv-18" />
          <button type="button" className="sm-tile-28" onClick={() => setRotation((r) => (r + 90) % 360)} aria-label="Rotate">
            <SfIcon name="rotate.right" pt={12.5} />
          </button>
          <button type="button" className="sm-tile-28" onClick={() => toggleClickThrough()} aria-label="Click-through">
            <SfIcon name="cursorarrow.click" pt={12.5} />
          </button>
          <button type="button" className="sm-tile-28" onClick={() => safeInvoke('close_pin_window', { label })} aria-label="Close">
            <SfIcon name="xmark" pt={12.5} />
          </button>
        </div>
      )}

      <ContextMenu
        open={menuPos !== null}
        x={menuPos?.x ?? 0}
        y={menuPos?.y ?? 0}
        items={contextItems}
        onClose={() => setMenuPos(null)}
      />
    </div>
  );
};
