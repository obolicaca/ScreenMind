import React from 'react';

export const ThemedSwitch: React.FC<{
  checked: boolean;
  onChange: (next: boolean) => void;
  label?: string;
}> = ({ checked, onChange, label }) => (
  <button
    type="button"
    role="switch"
    aria-checked={checked}
    aria-label={label}
    data-checked={checked ? 'true' : 'false'}
    className="sm-switch"
    onClick={() => onChange(!checked)}
  >
    <span className="sm-switch-thumb" />
  </button>
);

export const SettingsCard: React.FC<{ children: React.ReactNode }> = ({ children }) => (
  <div
    style={{
      background: 'var(--sm-card-surface)',
      border: '1px solid var(--sm-border-card)',
      borderRadius: 'var(--radius-card)',
      overflow: 'hidden',
    }}
  >
    {children}
  </div>
);

export const SettingsDivider: React.FC = () => (
  <div style={{ height: 1, background: 'var(--sm-border-subtle)', margin: '0 14px' }} />
);

export const SettingsRow: React.FC<{
  title: string;
  subtitle?: string;
  right?: React.ReactNode;
}> = ({ title, subtitle, right }) => (
  <div
    style={{
      display: 'flex',
      alignItems: 'center',
      justifyContent: 'space-between',
      gap: 14,
      padding: '11px 14px',
    }}
  >
    <div style={{ minWidth: 0, flex: 1 }}>
      <div style={{ fontSize: 12.8, fontWeight: 500, color: 'var(--sm-text-primary)' }}>{title}</div>
      {subtitle && (
        <div style={{ fontSize: 11.2, color: 'var(--sm-text-secondary)', marginTop: 2 }}>{subtitle}</div>
      )}
    </div>
    {right && <div style={{ flexShrink: 0 }}>{right}</div>}
  </div>
);

export const PrimaryButton: React.FC<{
  children: React.ReactNode;
  onClick?: () => void;
  disabled?: boolean;
}> = ({ children, onClick, disabled }) => (
  <button
    type="button"
    disabled={disabled}
    onClick={onClick}
    style={{
      padding: '6px 12px',
      borderRadius: 'var(--radius-btn)',
      border: 0,
      background: 'var(--sm-accent)',
      color: 'var(--sm-accent-fg)',
      fontSize: 12,
      fontWeight: 600,
      cursor: disabled ? 'not-allowed' : 'pointer',
      opacity: disabled ? 0.55 : 1,
      display: 'inline-flex',
      alignItems: 'center',
      gap: 4,
    }}
  >
    {children}
  </button>
);

export const SecondaryButton: React.FC<{
  children: React.ReactNode;
  onClick?: () => void;
  active?: boolean;
  disabled?: boolean;
}> = ({ children, onClick, active, disabled }) => (
  <button
    type="button"
    disabled={disabled}
    onClick={onClick}
    style={{
      padding: '5px 10px',
      borderRadius: 'var(--radius-btn)',
      border: active ? '1px solid var(--sm-accent)' : '1px solid var(--sm-border-card)',
      background: active ? 'var(--sm-accent-soft)' : 'var(--sm-control-fill)',
      color: active ? 'var(--sm-accent-ink)' : 'var(--sm-text-primary)',
      fontSize: 12,
      fontWeight: 500,
      cursor: disabled ? 'not-allowed' : 'pointer',
      opacity: disabled ? 0.55 : 1,
      display: 'inline-flex',
      alignItems: 'center',
      gap: 4,
    }}
  >
    {children}
  </button>
);
