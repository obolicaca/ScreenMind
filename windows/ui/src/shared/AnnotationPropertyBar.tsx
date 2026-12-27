import React from 'react';
import {
  type AnnotationToolId,
  type BlurMaskStyle,
  type LineKind,
  type ShapeFill,
  type ShapeKind,
} from './AnnotationEngine';
import { CustomIcon, SfIcon } from './Icons';
import { t } from './i18n';
import { ColorPalettePopover, ThemedSelect, ThemedSlider } from './Primitives';
import type { AppLanguageId } from './types';

export const SWATCHES_5 = ['#E30000', '#EA580C', '#F59E0B', '#248A3D', '#1D1D1F'];

export const ANNOTATION_TEXT_FONTS_10 = [
  '系统默认',
  'Microsoft YaHei UI',
  'SimSun',
  'SimHei',
  'KaiTi',
  'FangSong',
  'YouYuan',
  'Arial',
  'Georgia',
  'Consolas',
];

export const ANNOTATION_FONT_SIZES_12 = [12, 14, 16, 18, 20, 24, 28, 32, 36, 42, 48, 64];

export type StepSizePreset = 'S' | 'M' | 'L';
export type EraserMode = 'partial' | 'whole';

export interface AnnotationPropertyBarProps {
  tool: AnnotationToolId;
  lang: AppLanguageId;
  /** Floating side-by-side capsule mode (LongImageStudio Edit: tooltips & popovers open UPWARD). */
  floatingCapsuleMode?: boolean;
  strokeWidth: number;
  maxStrokeWidth?: number;
  color: string;
  onChangeColor: (hex: string) => void;
  paletteOpen: boolean;
  onSetPaletteOpen: (open: boolean | ((prev: boolean) => boolean)) => void;
  onSystemPick?: () => void;
  /** Opacity in 20..100 percentage scale. */
  opacityPct: number;
  onChangeOpacityPct: (pct: number) => void;
  shapeKind: 'rect' | 'oval' | ShapeKind;
  onChangeShapeKind: (kind: 'rect' | 'oval') => void;
  shapeFill: ShapeFill;
  onChangeShapeFill: (fill: ShapeFill) => void;
  lineKind: LineKind;
  onChangeLineKind: (kind: LineKind) => void;
  maskStyle: BlurMaskStyle;
  onChangeMaskStyle: (style: BlurMaskStyle) => void;
  blurShape?: 'rect' | 'oval';
  onChangeBlurShape?: (shape: 'rect' | 'oval') => void;
  blurRadius: number;
  onChangeBlurRadius: (radius: number) => void;
  stepNext?: number;
  onResetStepNext: () => void;
  stepSize: StepSizePreset;
  onChangeStepSize: (sz: StepSizePreset) => void;
  fontFamily: string;
  onChangeFontFamily: (family: string) => void;
  fontSize: number;
  onChangeFontSize: (size: number) => void;
  textBold: boolean;
  onToggleTextBold: () => void;
  textItalic: boolean;
  onToggleTextItalic: () => void;
  textUnderline: boolean;
  onToggleTextUnderline: () => void;
  eraserMode: EraserMode;
  onChangeEraserMode: (mode: EraserMode) => void;
  eraserSize: number;
  maxEraserSize?: number;
  dotTestId?: string;
  opacityTestId?: string;
}

/**
 * Single canonical Annotation Secondary Property Bar shared 1:1 across:
 * 1. SelectionOverlayWindow (fullscreen capture)
 * 2. PinWindow (desktop pin Space inline edit)
 * 3. CaptureWorkbenchWindow (long-image Edit floatingCapsuleMode)
 */
export const AnnotationPropertyBar: React.FC<AnnotationPropertyBarProps> = ({
  tool,
  lang,
  floatingCapsuleMode = false,
  strokeWidth,
  maxStrokeWidth = 24,
  color,
  onChangeColor,
  paletteOpen,
  onSetPaletteOpen,
  onSystemPick,
  opacityPct,
  onChangeOpacityPct,
  shapeKind,
  onChangeShapeKind,
  shapeFill,
  onChangeShapeFill,
  lineKind,
  onChangeLineKind,
  maskStyle,
  onChangeMaskStyle,
  blurShape,
  onChangeBlurShape,
  blurRadius,
  onChangeBlurRadius,
  stepNext,
  onResetStepNext,
  stepSize,
  onChangeStepSize,
  fontFamily,
  onChangeFontFamily,
  fontSize,
  onChangeFontSize,
  textBold,
  onToggleTextBold,
  textItalic,
  onToggleTextItalic,
  textUnderline,
  onToggleTextUnderline,
  eraserMode,
  onChangeEraserMode,
  eraserSize,
  maxEraserSize = 64,
  dotTestId,
  opacityTestId,
}) => {
  const tipPos = floatingCapsuleMode ? 'top' : undefined;
  const popoverPlacement = floatingCapsuleMode ? 'top' : 'bottom';
  const divCls = floatingCapsuleMode ? 'sm-capsule-divider' : 'sm-vdiv-16';
  const choiceCls = (active: boolean) =>
    floatingCapsuleMode ? `sm-btn-26 ${active ? 'is-active' : ''}` : `sm-prop-choice ${active ? 'is-active' : ''}`;
  const pillCls = (active: boolean) =>
    floatingCapsuleMode ? `sm-capsule-seg-btn ${active ? 'is-active' : ''}` : `sm-prop-pill ${active ? 'is-active' : ''}`;
  const eraserPillCls = (active: boolean) =>
    floatingCapsuleMode ? `sm-capsule-seg-btn ${active ? 'is-active' : ''}` : `sm-prop-pill ${active ? 'is-eraser-active' : ''}`;

  const renderDotIndicator = (val: number, maxVal: number, neutral = false) => {
    const dia = Math.max(4, Math.min(16, Math.round(4 + (val / maxVal) * 12)));
    return (
      <span
        data-sm-wheel-adjust="true"
        data-testid={dotTestId}
        data-sm-tip={t(lang, `滚轮调节粗细 (${val}px)`, `Scroll to adjust (${val}px)`)}
        data-sm-tip-pos={tipPos}
        style={{
          width: 26,
          height: 26,
          borderRadius: 'var(--sm-radius-sm)',
          background: 'var(--sm-control-fill)',
          border: '1px solid var(--sm-border-card)',
          display: 'inline-flex',
          alignItems: 'center',
          justifyContent: 'center',
          flexShrink: 0,
        }}
      >
        <span
          style={{
            width: dia,
            height: dia,
            borderRadius: '50%',
            background: neutral ? 'var(--sm-text-primary)' : color,
          }}
        />
      </span>
    );
  };

  const renderOpacity = (pct: number) => {
    const clamped = Math.max(20, Math.min(100, Math.round(pct)));
    return (
      <ThemedSlider
        variant="slender"
        min={20}
        max={100}
        value={clamped}
        width={58}
        leadingIconSf="circle.lefthalf.filled"
        ariaLabel="Opacity"
        tip={`${t(lang, '不透明度', 'Opacity')} ${clamped}%`}
        tipPos={tipPos}
        testId={opacityTestId}
        onChange={onChangeOpacityPct}
      />
    );
  };

  const renderSwatches = () => (
    <div style={{ position: 'relative', display: 'inline-flex', alignItems: 'center', gap: 5, flexShrink: 0 }}>
      {SWATCHES_5.map((c) => (
        <button
          key={c}
          type="button"
          aria-label={`Color ${c}`}
          data-sm-tip={c}
          data-sm-tip-pos={tipPos}
          onClick={() => onChangeColor(c)}
          style={{
            width: 15,
            height: 15,
            borderRadius: '50%',
            background: c,
            border: color.toUpperCase() === c.toUpperCase() ? '2px solid var(--sm-accent)' : '1px solid var(--sm-border-strong)',
            cursor: 'pointer',
            padding: 0,
            flexShrink: 0,
          }}
        />
      ))}
      <button
        type="button"
        aria-label={t(lang, '调色板', 'Palette')}
        data-sm-tip={t(lang, '调色板与自定义 HEX', 'Palette & HEX')}
        data-sm-tip-pos={tipPos}
        onClick={() => onSetPaletteOpen((o) => !o)}
        style={{
          width: 16,
          height: 16,
          borderRadius: '50%',
          background: 'conic-gradient(red,yellow,lime,aqua,blue,magenta,red)',
          border: '1px solid var(--sm-border-subtle)',
          display: 'inline-flex',
          alignItems: 'center',
          justifyContent: 'center',
          cursor: 'pointer',
          padding: 0,
          flexShrink: 0,
        }}
      >
        <i style={{ width: 6, height: 6, borderRadius: '50%', background: '#FFFFFF', display: 'block' }} />
      </button>
      <ColorPalettePopover
        open={paletteOpen}
        onClose={() => onSetPaletteOpen(false)}
        value={color}
        lang={lang}
        placement={popoverPlacement}
        align="right"
        onSelect={onChangeColor}
        onSystemPick={onSystemPick}
      />
    </div>
  );

  if (tool === 'shape') {
    return (
      <>
        {renderDotIndicator(strokeWidth, maxStrokeWidth)}
        <span className={divCls} />
        <div style={{ display: 'inline-flex', gap: 3 }}>
          <button type="button" className={choiceCls(shapeKind === 'rect')} data-sm-tip={t(lang, '矩形', 'Rectangle')} data-sm-tip-pos={tipPos} aria-label={floatingCapsuleMode ? t(lang, '矩形', 'Rectangle') : 'Rectangle'} onClick={() => onChangeShapeKind('rect')}>
            <SfIcon name="square" pt={11.5} />
          </button>
          <button type="button" className={choiceCls(shapeKind === 'oval')} data-sm-tip={t(lang, '椭圆', 'Ellipse')} data-sm-tip-pos={tipPos} aria-label={floatingCapsuleMode ? t(lang, '椭圆', 'Ellipse') : 'Ellipse'} onClick={() => onChangeShapeKind('oval')}>
            <SfIcon name="circle" pt={11.5} />
          </button>
        </div>
        <span className={divCls} />
        <div style={{ display: 'inline-flex', gap: 3 }}>
          <button type="button" className={choiceCls(shapeFill === 'outline')} data-sm-tip={t(lang, '实线描边', 'Outline')} data-sm-tip-pos={tipPos} aria-label="Outline" onClick={() => onChangeShapeFill('outline')}>
            <SfIcon name="square" pt={11.5} />
          </button>
          <button type="button" className={choiceCls(shapeFill === 'dashed')} data-sm-tip={t(lang, '虚线描边', 'Dashed')} data-sm-tip-pos={tipPos} aria-label="Dashed" onClick={() => onChangeShapeFill('dashed')}>
            <SfIcon name="square.dashed" pt={11.5} />
          </button>
          <button type="button" className={choiceCls(shapeFill === 'solid')} data-sm-tip={t(lang, '实心填充', 'Filled')} data-sm-tip-pos={tipPos} aria-label="Filled" onClick={() => onChangeShapeFill('solid')}>
            <SfIcon name="square.fill" pt={11.5} />
          </button>
        </div>
        <span className={divCls} />
        {renderOpacity(opacityPct)}
        <span className={divCls} />
        {renderSwatches()}
      </>
    );
  }

  if (tool === 'lineArrow') {
    return (
      <>
        {renderDotIndicator(strokeWidth, maxStrokeWidth)}
        <span className={divCls} />
        <div style={{ display: 'inline-flex', gap: 3 }}>
          <button type="button" className={choiceCls(lineKind === 'arrow')} data-sm-tip={t(lang, '实线箭头', 'Arrow')} data-sm-tip-pos={tipPos} aria-label="Arrow" onClick={() => onChangeLineKind('arrow')}>
            <SfIcon name="arrow.up.right" pt={11.5} />
          </button>
          <button type="button" className={choiceCls(lineKind === 'dashedArrow')} data-sm-tip={t(lang, '虚线箭头', 'Dashed Arrow')} data-sm-tip-pos={tipPos} aria-label="Dashed Arrow" onClick={() => onChangeLineKind('dashedArrow')}>
            <CustomIcon name="dashed_arrow" size={12.5} />
          </button>
          <button type="button" className={choiceCls(lineKind === 'line')} data-sm-tip={t(lang, '纯实线', 'Line')} data-sm-tip-pos={tipPos} aria-label="Line" onClick={() => onChangeLineKind('line')}>
            <SfIcon name="line.diagonal" pt={11.5} />
          </button>
          <button type="button" className={choiceCls(lineKind === 'dashedLine')} data-sm-tip={t(lang, '纯虚线', 'Dashed Line')} data-sm-tip-pos={tipPos} aria-label="Dashed Line" onClick={() => onChangeLineKind('dashedLine')}>
            <CustomIcon name="dashed_line" size={12.5} />
          </button>
          <button type="button" className={choiceCls(lineKind === 'biArrow')} data-sm-tip={t(lang, '双向箭头', 'Double Arrow')} data-sm-tip-pos={tipPos} aria-label="Double Arrow" onClick={() => onChangeLineKind('biArrow')}>
            <SfIcon name="arrow.up.left.and.arrow.down.right" pt={11} />
          </button>
        </div>
        <span className={divCls} />
        {renderOpacity(opacityPct)}
        <span className={divCls} />
        {renderSwatches()}
      </>
    );
  }

  if (tool === 'gaussianBlur') {
    return (
      <>
        <div style={{ display: 'inline-flex', gap: 3 }}>
          <button type="button" className={pillCls(maskStyle === 'frosted_gaussian')} data-sm-tip={t(lang, '高斯毛玻璃模糊', 'Frosted Blur')} data-sm-tip-pos={tipPos} onClick={() => onChangeMaskStyle('frosted_gaussian')}>
            {t(lang, '高斯', 'Blur')}
          </button>
          <button type="button" className={pillCls(maskStyle === 'pixel_mosaic')} data-sm-tip={t(lang, '像素马赛克', 'Pixel Mosaic')} data-sm-tip-pos={tipPos} onClick={() => onChangeMaskStyle('pixel_mosaic')}>
            {t(lang, '马赛克', 'Mosaic')}
          </button>
        </div>
        {blurShape && onChangeBlurShape && (
          <>
            <span className={divCls} />
            <div style={{ display: 'inline-flex', gap: 3 }}>
              <button type="button" className={choiceCls(blurShape === 'rect')} data-sm-tip={t(lang, '矩形模糊', 'Rect Blur')} data-sm-tip-pos={tipPos} aria-label="Rect Blur" onClick={() => onChangeBlurShape('rect')}>
                <SfIcon name="square" pt={11.5} />
              </button>
              <button type="button" className={choiceCls(blurShape === 'oval')} data-sm-tip={t(lang, '椭圆模糊', 'Circle Blur')} data-sm-tip-pos={tipPos} aria-label="Circle Blur" onClick={() => onChangeBlurShape('oval')}>
                <SfIcon name="circle" pt={11.5} />
              </button>
            </div>
          </>
        )}
        <span className={divCls} />
        <div style={{ display: 'inline-flex', gap: 4 }}>
          {[
            { r: 8, zh: '轻度', en: 'Light' },
            { r: 16, zh: '标准', en: 'Standard' },
            { r: 28, zh: '强模糊', en: 'Strong' },
          ].map((preset) => (
            <button
              key={preset.r}
              type="button"
              className={pillCls(Math.abs(blurRadius - preset.r) <= 3)}
              onClick={() => onChangeBlurRadius(preset.r)}
            >
              {t(lang, preset.zh, preset.en)}
            </button>
          ))}
        </div>
        <span className={divCls} />
        {renderDotIndicator(blurRadius, 48, true)}
      </>
    );
  }

  if (tool === 'stepCounter') {
    return (
      <>
        {typeof stepNext === 'number' && (
          <div style={{ display: 'inline-flex', alignItems: 'center', gap: 6 }}>
            <span style={{ fontSize: 'var(--sm-font-caption)', color: 'var(--sm-text-secondary)' }}>{t(lang, '下一序号', 'Next')}</span>
            <span
              className="tabular"
              style={{
                width: 20,
                height: 20,
                borderRadius: '50%',
                background: color,
                color: '#FFFFFF',
                border: '0.75px solid var(--sm-border-subtle)',
                display: 'inline-flex',
                alignItems: 'center',
                justifyContent: 'center',
                fontSize: 'var(--sm-font-caption)',
                fontWeight: 700,
              }}
            >
              {stepNext}
            </span>
          </div>
        )}
        <button type="button" className={pillCls(false)} data-sm-tip={t(lang, '重置序号为 1', 'Reset Step to 1')} data-sm-tip-pos={tipPos} onClick={onResetStepNext}>
          {t(lang, '重置为 1', 'Reset 1')}
        </button>
        <span className={divCls} />
        <div style={{ display: 'inline-flex', gap: 3 }}>
          {(['S', 'M', 'L'] as const).map((sz) => (
            <button
              key={sz}
              type="button"
              className={choiceCls(stepSize === sz)}
              data-sm-tip={t(lang, `序号尺寸 ${sz === 'S' ? '小' : sz === 'M' ? '中' : '大'}`, `Step Size ${sz}`)}
              data-sm-tip-pos={tipPos}
              style={{ fontSize: 'var(--sm-font-caption)', fontWeight: 600 }}
              onClick={() => onChangeStepSize(sz)}
            >
              {sz === 'S' ? t(lang, '小', 'S') : sz === 'M' ? t(lang, '中', 'M') : t(lang, '大', 'L')}
            </button>
          ))}
        </div>
        <span className={divCls} />
        {renderSwatches()}
      </>
    );
  }

  if (tool === 'text') {
    const nearestSize = ANNOTATION_FONT_SIZES_12.includes(fontSize)
      ? fontSize
      : ANNOTATION_FONT_SIZES_12.reduce((a, b) => (Math.abs(b - fontSize) < Math.abs(a - fontSize) ? b : a));
    return (
      <>
        <ThemedSelect
          ariaLabel={t(lang, '标注字体', 'Annotation Font')}
          value={fontFamily}
          onChange={onChangeFontFamily}
          width={lang === 'zh-Hans' ? 102 : 112}
          height={24}
          menuWidth={184}
          placement="top"
          options={[
            { value: ANNOTATION_TEXT_FONTS_10[0], label: ANNOTATION_TEXT_FONTS_10[0], group: t(lang, '系统', 'System') },
            ...ANNOTATION_TEXT_FONTS_10.slice(1, 7).map((f) => ({
              value: f,
              label: f,
              group: t(lang, '中文字体', 'CJK Fonts'),
              fontFamily: f,
            })),
            ...ANNOTATION_TEXT_FONTS_10.slice(7).map((f) => ({
              value: f,
              label: f,
              group: t(lang, '西文 / 等宽', 'Latin / Mono'),
              fontFamily: f,
            })),
          ]}
        />
        <span className={divCls} />
        <span
          data-sm-wheel-adjust="true"
          data-testid={dotTestId}
          style={{
            display: 'inline-flex',
            alignItems: 'center',
            height: 24,
            borderRadius: 'var(--sm-radius-sm)',
            background: 'var(--sm-control-fill)',
            border: '1px solid var(--sm-border-card)',
          }}
        >
          <button
            type="button"
            aria-label={t(lang, '减小字号', 'Decrease Size')}
            data-sm-tip={t(lang, '减小字号', 'Decrease Size')}
            data-sm-tip-pos={tipPos}
            onClick={() => onChangeFontSize(Math.max(12, fontSize - 2))}
            style={{ width: 20, height: 24, border: 0, background: 'transparent', display: 'inline-flex', alignItems: 'center', justifyContent: 'center', cursor: 'pointer' }}
          >
            <SfIcon name="minus" pt={9.5} />
          </button>
          <span style={{ width: 1, height: 14, background: 'var(--sm-border-subtle)' }} />
          <ThemedSelect
            ariaLabel={t(lang, '字号', 'Font Size')}
            value={String(nearestSize)}
            onChange={(v) => onChangeFontSize(Number(v))}
            width={48}
            height={22}
            menuWidth={96}
            placement="top"
            triggerStyle={{ border: 0, background: 'transparent', padding: '0 4px', fontSize: 11 }}
            options={ANNOTATION_FONT_SIZES_12.map((sz) => ({ value: String(sz), label: `${sz}pt`, mono: true }))}
          />
          <span style={{ width: 1, height: 14, background: 'var(--sm-border-subtle)' }} />
          <button
            type="button"
            aria-label={t(lang, '增大字号', 'Increase Size')}
            data-sm-tip={t(lang, '增大字号', 'Increase Size')}
            data-sm-tip-pos={tipPos}
            onClick={() => onChangeFontSize(Math.min(64, fontSize + 2))}
            style={{ width: 20, height: 24, border: 0, background: 'transparent', display: 'inline-flex', alignItems: 'center', justifyContent: 'center', cursor: 'pointer' }}
          >
            <SfIcon name="plus" pt={9.5} />
          </button>
        </span>
        <span className={divCls} />
        <div style={{ display: 'inline-flex', gap: 3, fontFamily: 'Georgia, serif', fontSize: 12.5 }}>
          <button type="button" className={floatingCapsuleMode ? `sm-btn-26 ${textBold ? 'is-active' : ''}` : `sm-btn-24 ${textBold ? 'is-active' : ''}`} data-sm-tip={t(lang, '加粗', 'Bold')} data-sm-tip-pos={tipPos} aria-label="Bold" onClick={onToggleTextBold}>
            <strong>B</strong>
          </button>
          <button type="button" className={floatingCapsuleMode ? `sm-btn-26 ${textItalic ? 'is-active' : ''}` : `sm-btn-24 ${textItalic ? 'is-active' : ''}`} data-sm-tip={t(lang, '斜体', 'Italic')} data-sm-tip-pos={tipPos} aria-label="Italic" onClick={onToggleTextItalic}>
            <em>I</em>
          </button>
          <button type="button" className={floatingCapsuleMode ? `sm-btn-26 ${textUnderline ? 'is-active' : ''}` : `sm-btn-24 ${textUnderline ? 'is-active' : ''}`} data-sm-tip={t(lang, '下划线', 'Underline')} data-sm-tip-pos={tipPos} aria-label="Underline" onClick={onToggleTextUnderline}>
            <u>U</u>
          </button>
        </div>
        <span className={divCls} />
        {renderOpacity(opacityPct)}
        <span className={divCls} />
        {renderSwatches()}
      </>
    );
  }

  if (tool === 'eraser') {
    return (
      <>
        <div style={{ display: 'inline-flex', gap: 4 }}>
          <button type="button" className={eraserPillCls(eraserMode === 'partial')} style={{ padding: '0 8px' }} data-sm-tip={t(lang, '局部擦除（点哪擦哪）', 'Partial Erase')} data-sm-tip-pos={tipPos} onClick={() => onChangeEraserMode('partial')}>
            <SfIcon name="circle" pt={10} /> {t(lang, '局部擦除', 'Partial')}
          </button>
          <button type="button" className={eraserPillCls(eraserMode === 'whole')} style={{ padding: '0 8px' }} data-sm-tip={t(lang, '整条擦除（删除整条矢量）', 'Whole Stroke')} data-sm-tip-pos={tipPos} onClick={() => onChangeEraserMode('whole')}>
            <SfIcon name="circle.dashed" pt={10} /> {t(lang, '整条擦除', 'Whole')}
          </button>
        </div>
        <span className={divCls} />
        {renderDotIndicator(eraserSize, maxEraserSize, true)}
      </>
    );
  }

  // Pen & Highlighter
  return (
    <>
      {renderDotIndicator(strokeWidth, maxStrokeWidth)}
      <span className={divCls} />
      {renderOpacity(tool === 'highlighter' ? Math.min(opacityPct, 45) : opacityPct)}
      <span className={divCls} />
      {renderSwatches()}
    </>
  );
};
