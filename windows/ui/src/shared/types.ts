export type AppThemeId =
  | 'apple_monochrome'
  | 'citrus_frost'
  | 'liquid_crystal'
  | 'mist_frosted'
  | 'obsidian_smoked'
  | 'sakura_mist';

export type AppLogoStyleId = 's_flow_flame' | 'capture_flame';

export type AppLanguageId = 'zh-Hans' | 'en';

export interface ThemeMeta {
  id: AppThemeId;
  nameZh: string;
  nameEn: string;
  tagZh: string;
  tagEn: string;
  subtitleZh: string;
  subtitleEn: string;
  isGlass: boolean;
  isDark: boolean;
  accentHex: string;
  swatchBg: string;
}

export const ALL_THEMES: ThemeMeta[] = [
  {
    id: 'apple_monochrome',
    nameZh: '苹果极简黑白灰',
    nameEn: 'Apple Monochrome',
    tagZh: '纯色',
    tagEn: 'Solid',
    subtitleZh: '无彩画廊风 · 墨炭灵焰',
    subtitleEn: 'Gallery Mono · Graphite',
    isGlass: false,
    isDark: false,
    accentHex: '#1D1D1F',
    swatchBg: '#F5F5F7',
  },
  {
    id: 'citrus_frost',
    nameZh: '柑橘冰霜',
    nameEn: 'Citrus Frost',
    tagZh: '纯色',
    tagEn: 'Solid',
    subtitleZh: '浅杏活力橙 · 柑橘灵焰',
    subtitleEn: 'Warm Citrus · Flame',
    isGlass: false,
    isDark: false,
    accentHex: '#EA580C',
    swatchBg: '#FFF5EE',
  },
  {
    id: 'liquid_crystal',
    nameZh: '液态冰晶玻璃',
    nameEn: 'Liquid Crystal',
    tagZh: '液态玻璃',
    tagEn: 'Liquid',
    subtitleZh: '烟雾折射亮边 · 冰晶灵焰',
    subtitleEn: 'Refractive Rim · Crystal',
    isGlass: true,
    isDark: true,
    accentHex: '#38BDF8',
    swatchBg: '#2E3835',
  },
  {
    id: 'mist_frosted',
    nameZh: '云雾亮玻璃',
    nameEn: 'Mist Frosted',
    tagZh: '毛玻璃',
    tagEn: 'Frosted',
    subtitleZh: '瓷雾亮底 · 冰川蓝',
    subtitleEn: 'Porcelain Mist · Blue',
    isGlass: true,
    isDark: false,
    accentHex: '#0A84FF',
    swatchBg: '#EEF4FA',
  },
  {
    id: 'obsidian_smoked',
    nameZh: '深邃烟熏玻璃',
    nameEn: 'Obsidian Smoked',
    tagZh: '暗玻璃',
    tagEn: 'Smoked',
    subtitleZh: '曜石暗透 · 夜间护眼',
    subtitleEn: 'Smoked Dark · Night',
    isGlass: true,
    isDark: true,
    accentHex: '#38BDF8',
    swatchBg: '#141922',
  },
  {
    id: 'sakura_mist',
    nameZh: '樱雾粉玻璃',
    nameEn: 'Sakura Mist',
    tagZh: '粉玻璃',
    tagEn: 'Sakura',
    subtitleZh: '清透淡樱 · 亮面毛玻璃',
    subtitleEn: 'Airy Sakura · Frosted',
    isGlass: true,
    isDark: false,
    accentHex: '#F28BB0',
    swatchBg: '#FFE6F0',
  },
];

export const ALL_LOGOS: { id: AppLogoStyleId; nameZh: string; nameEn: string }[] = [
  { id: 's_flow_flame', nameZh: '灵流 S 焰', nameEn: 'S-Flow Flame' },
  { id: 'capture_flame', nameZh: '取景灵焰', nameEn: 'Capture Flame' },
];
