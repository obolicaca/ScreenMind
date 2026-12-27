import React from 'react';

export const SettingsPaneHeader: React.FC<{
  icon: React.ReactNode;
  title: string;
  subtitle: string;
  trailing?: React.ReactNode;
}> = ({ icon, title, subtitle, trailing }) => (
  <div style={{ display: 'flex', alignItems: 'center', justifyContent: 'space-between', gap: 12 }}>
    <div style={{ display: 'flex', alignItems: 'flex-start', gap: 11, minWidth: 0 }}>
      <div
        style={{
          width: 32,
          height: 32,
          borderRadius: 9,
          background: 'var(--sm-card-surface)',
          border: '1px solid var(--sm-border-card)',
          color: 'var(--sm-text-primary)',
          display: 'flex',
          alignItems: 'center',
          justifyContent: 'center',
          flexShrink: 0,
        }}
      >
        {icon}
      </div>
      <div style={{ minWidth: 0 }}>
        <div
          style={{
            fontSize: 14.5,
            fontWeight: 600,
            color: 'var(--sm-text-primary)',
            lineHeight: 1.22,
          }}
        >
          {title}
        </div>
        <div style={{ fontSize: 11.8, color: 'var(--sm-text-secondary)', marginTop: 2, lineHeight: 1.3 }}>
          {subtitle}
        </div>
      </div>
    </div>
    {trailing && <div style={{ flexShrink: 0 }}>{trailing}</div>}
  </div>
);

export const SettingsSectionLabel: React.FC<{ text: string }> = ({ text }) => (
  <div
    style={{
      fontSize: 11,
      fontWeight: 600,
      color: 'var(--sm-text-tertiary)',
      paddingLeft: 4,
      marginBottom: -6,
    }}
  >
    {text}
  </div>
);

export function SettingsSegmentedControl<T extends string>({
  options,
  value,
  onChange,
}: {
  options: { value: T; label: string }[];
  value: T;
  onChange: (next: T) => void;
}) {
  return (
    <div className="sm-segmented" role="tablist">
      {options.map((opt) => (
        <button
          key={opt.value}
          type="button"
          role="tab"
          aria-selected={value === opt.value}
          data-selected={value === opt.value ? 'true' : 'false'}
          className="sm-segmented-btn"
          onClick={() => onChange(opt.value)}
        >
          {opt.label}
        </button>
      ))}
    </div>
  );
}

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
      padding: '4px 15px',
      overflow: 'hidden',
    }}
  >
    {children}
  </div>
);

export const SettingsDivider: React.FC = () => (
  <div style={{ height: 1, background: 'var(--sm-border-subtle)' }} />
);

export const SettingsRow: React.FC<{
  title: string;
  subtitle?: string;
  right?: React.ReactNode;
}> = ({ title, subtitle, right }) => (
  <div
    className="sm-settings-row"
    style={{
      display: 'flex',
      alignItems: 'center',
      justifyContent: 'space-between',
      flexWrap: 'wrap',
      gap: '8px 12px',
      padding: '8px 0',
      minWidth: 0,
    }}
  >
    <div style={{ minWidth: 160, flex: '1 1 200px' }}>
      <div style={{ fontSize: 12.8, fontWeight: 500, color: 'var(--sm-text-primary)' }}>{title}</div>
      {subtitle && (
        <div style={{ fontSize: 11.2, color: 'var(--sm-text-secondary)', marginTop: 2 }}>{subtitle}</div>
      )}
    </div>
    {right && <div style={{ flexShrink: 0, maxWidth: '100%', minWidth: 0 }}>{right}</div>}
  </div>
);

export const PrimaryButton: React.FC<{
  children: React.ReactNode;
  onClick?: () => void;
  disabled?: boolean;
  style?: React.CSSProperties;
}> = ({ children, onClick, disabled, style }) => (
  <button
    type="button"
    disabled={disabled}
    onClick={onClick}
    style={{
      padding: '0 12px',
      height: 26,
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
      whiteSpace: 'nowrap',
      ...style,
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
  style?: React.CSSProperties;
}> = ({ children, onClick, active, disabled, style }) => (
  <button
    type="button"
    disabled={disabled}
    onClick={onClick}
    style={{
      padding: '0 10px',
      height: 26,
      borderRadius: 'var(--radius-btn)',
      border: active ? '1px solid var(--sm-accent)' : '1px solid var(--sm-border-strong)',
      background: active ? 'var(--sm-accent-soft)' : 'var(--sm-control-fill)',
      color: active ? 'var(--sm-accent-ink)' : 'var(--sm-text-primary)',
      fontSize: 12,
      fontWeight: 500,
      cursor: disabled ? 'not-allowed' : 'pointer',
      opacity: disabled ? 0.55 : 1,
      display: 'inline-flex',
      alignItems: 'center',
      gap: 4,
      whiteSpace: 'nowrap',
      ...style,
    }}
  >
    {children}
  </button>
);
