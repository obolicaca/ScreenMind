import React, { useState } from 'react';
import { Film, Scissors, Trash2 } from 'lucide-react';
import { PrimaryButton, SecondaryButton } from '../shared/components';
import { PLAYBACK_RATES, t } from '../shared/i18n';
import { safeInvoke } from '../shared/tauriBridge';
import type { AppLanguageId } from '../shared/types';

export const RecorderStudioWindow: React.FC<{ lang: AppLanguageId }> = ({ lang }) => {
  const [rate, setRate] = useState<number>(1.0);
  const [format, setFormat] = useState<'mp4_h264' | 'mp4_hevc' | 'mov' | 'gif'>('mp4_h264');
  const [backdrop, setBackdrop] = useState<'none' | 'soft_gray' | 'obsidian' | 'warm_apricot'>('none');
  const [exportStatus, setExportStatus] = useState<string>('');
  const [exporting, setExporting] = useState<boolean>(false);
  const [recState, setRecState] = useState<'idle' | 'recording' | 'paused'>('idle');

  const handleStartRecording = async () => {
    try {
      const dims = await safeInvoke<[number, number, number]>('start_screen_recording', {
        x: 0,
        y: 0,
        width: 0,
        height: 0,
        fps: format === 'gif' ? 15 : 30,
      });
      if (dims) {
        setRecState('recording');
        setExportStatus(t(lang, `录制中 ${dims[0]}×${dims[1]} @ ${dims[2]}fps`, `Recording ${dims[0]}×${dims[1]} @ ${dims[2]}fps`));
      } else {
        setRecState('recording');
        setExportStatus(t(lang, '预览模式：录制已模拟启动', 'Preview mode: recording simulated'));
      }
    } catch (e) {
      setExportStatus(String(e));
    }
  };

  const handleTogglePause = async () => {
    if (recState === 'recording') {
      await safeInvoke('pause_screen_recording');
      setRecState('paused');
      setExportStatus(t(lang, '已暂停录制', 'Recording paused'));
    } else if (recState === 'paused') {
      await safeInvoke('resume_screen_recording');
      setRecState('recording');
      setExportStatus(t(lang, '继续录制中…', 'Recording resumed…'));
    }
  };

  const handleStopAndExport = async () => {
    setExporting(true);
    setExportStatus(t(lang, '正在停止并导出…', 'Stopping & exporting…'));
    try {
      const path = await safeInvoke<string>('stop_and_export_recording', {
        format: format === 'gif' ? 'gif' : 'mp4',
        rate,
        backdrop,
      });
      setRecState('idle');
      if (path) {
        setExportStatus(t(lang, `已导出：${path}`, `Exported: ${path}`));
      } else {
        setExportStatus(t(lang, '预览模式：已停止录制', 'Preview mode: recording stopped'));
      }
    } catch (e) {
      setRecState('idle');
      setExportStatus(String(e));
    } finally {
      setExporting(false);
    }
  };

  const handleExport = async () => {
    setExporting(true);
    setExportStatus(t(lang, '正在导出…', 'Exporting…'));
    try {
      const path = await safeInvoke<string>('export_demo_recording', {
        format: format === 'gif' ? 'gif' : 'mp4',
        fps: format === 'gif' ? 15 : 30,
      });
      if (path) {
        setExportStatus(t(lang, `已导出：${path}`, `Exported: ${path}`));
      } else {
        setExportStatus(t(lang, '预览模式（导出需在 Windows 客户端运行）', 'Preview mode (export requires Windows runtime)'));
      }
    } catch (e) {
      setExportStatus(String(e));
    } finally {
      setExporting(false);
    }
  };

  return (
    <div style={{ display: 'flex', flexDirection: 'column', width: '100%', height: '100%', background: 'var(--sm-bg-window)' }}>
      <div
        style={{
          height: 44,
          display: 'flex',
          alignItems: 'center',
          justifyContent: 'space-between',
          padding: '0 14px',
          borderBottom: '1px solid var(--sm-border-subtle)',
          background: 'var(--sm-chrome-tint)',
        }}
      >
        <div style={{ display: 'inline-flex', alignItems: 'center', gap: 6, fontSize: 13, fontWeight: 600 }}>
          <Film size={14} />
          <span>{t(lang, '录屏剪辑与导出工作台', 'Recording Studio')}</span>
        </div>
        <div style={{ display: 'flex', gap: 6 }}>
          {recState === 'idle' ? (
            <PrimaryButton onClick={handleStartRecording}>
              {t(lang, '开始录制', 'Start Rec')}
            </PrimaryButton>
          ) : (
            <>
              <SecondaryButton onClick={handleTogglePause}>
                {recState === 'paused' ? t(lang, '继续', 'Resume') : t(lang, '暂停', 'Pause')}
              </SecondaryButton>
              <PrimaryButton onClick={handleStopAndExport} disabled={exporting}>
                {t(lang, '停止并导出', 'Stop & Export')}
              </PrimaryButton>
            </>
          )}
          <SecondaryButton>
            <span style={{ display: 'inline-flex', alignItems: 'center', gap: 4 }}>
              <Scissors size={12} /> {t(lang, '切分 (S)', 'Split (S)')}
            </span>
          </SecondaryButton>
          <SecondaryButton>
            <Trash2 size={12} />
          </SecondaryButton>
        </div>
      </div>

      <div style={{ flex: 1, display: 'flex', minHeight: 0 }}>
        <section style={{ flex: 1, padding: 14, display: 'flex', flexDirection: 'column', gap: 10, borderRight: '1px solid var(--sm-border-subtle)' }}>
          <div style={{ flex: 1, borderRadius: 12, background: 'var(--sm-code-block)', border: '1px solid var(--sm-border-card)', display: 'flex', alignItems: 'center', justifyContent: 'center', color: 'var(--sm-text-tertiary)', fontSize: 12.5 }}>
            {t(lang, '1:1 回放预览区 · WGC + WASAPI Loopback', '1:1 Playback Preview · WGC + WASAPI Loopback')}
          </div>
          <div style={{ display: 'flex', gap: 4, flexWrap: 'wrap' }}>
            {PLAYBACK_RATES.map((r) => (
              <SecondaryButton key={r} active={rate === r} onClick={() => setRate(r)}>
                {r}×
              </SecondaryButton>
            ))}
          </div>
        </section>
        <section style={{ flex: 1, padding: 14, display: 'flex', flexDirection: 'column', gap: 12 }}>
          <div>
            <div style={{ fontSize: 11.5, color: 'var(--sm-text-secondary)', marginBottom: 6 }}>
              {t(lang, '导出格式', 'Export Format')}
            </div>
            <div style={{ display: 'flex', gap: 6, flexWrap: 'wrap' }}>
              {(['mp4_h264', 'mp4_hevc', 'mov', 'gif'] as const).map((f) => (
                <SecondaryButton key={f} active={format === f} onClick={() => setFormat(f)}>
                  {f.toUpperCase().replace('_', ' ')}
                </SecondaryButton>
              ))}
            </div>
          </div>
          <div>
            <div style={{ fontSize: 11.5, color: 'var(--sm-text-secondary)', marginBottom: 6 }}>
              {t(lang, '画框美化背景', 'Framing Backdrop')}
            </div>
            <div style={{ display: 'flex', gap: 6, flexWrap: 'wrap' }}>
              {(['none', 'soft_gray', 'obsidian', 'warm_apricot'] as const).map((b) => (
                <SecondaryButton key={b} active={backdrop === b} onClick={() => setBackdrop(b)}>
                  {b}
                </SecondaryButton>
              ))}
            </div>
          </div>
          <div style={{ marginTop: 'auto', display: 'flex', justifyContent: 'space-between', alignItems: 'center', gap: 10 }}>
            <span style={{ fontSize: 11, color: 'var(--sm-text-secondary)', overflow: 'hidden', textOverflow: 'ellipsis', whiteSpace: 'nowrap' }}>
              {exportStatus}
            </span>
            <PrimaryButton onClick={handleExport} disabled={exporting}>
              {t(lang, '导出成品', 'Export Clip')}
            </PrimaryButton>
          </div>
        </section>
      </div>
    </div>
  );
};
