/**
 * 背景主题
 *
 * 所有背景图都由同一份纹理同源生成：只改颜色，纹理/图案完全不变。
 * 设置页「个性化 - 自定义背景」可直接切换，切换后全局页面立刻生效。
 * 默认主题：鸿蒙白（white），观感对齐系统「软件更新」页的柔和白底。
 */

export interface BgTheme {
  /** AppStorage / 持久化使用的键 */
  key: string;
  /** 设置页展示的名称 */
  label: string;
  /** 色块预览色（取该主题的平均色，与实际背景观感一致） */
  color: string;
}

/** 默认主题：原版深色（与历史版本一致） */
export const BG_DEFAULT_KEY: string = 'dark';

export const BG_THEMES: BgTheme[] = [
  { key: 'dark', label: '原版深色', color: '#12161F' },
  { key: 'sky', label: '天空蓝', color: '#6092A7' },
  { key: 'azure', label: '晴空青', color: '#4A8EA7' },
  { key: 'ocean', label: '深海蓝', color: '#436AA0' },
  { key: 'mint', label: '薄荷绿', color: '#589987' },
  { key: 'sakura', label: '樱花粉', color: '#AE798E' },
  { key: 'grape', label: '暮山紫', color: '#7C67A0' }
];

/** 是否为浅色背景（当前没有浅色主题，保留给以后扩展） */
export function isLightBg(key: string): boolean {
  return key === 'white';
}

/** 直接压在背景上的主文字色（页面标题、返回、空态标题） */
export function fgOnBg(key: string): string {
  return isLightBg(key) ? '#1F1F1F' : '#EEEEEE';
}

/** 直接压在背景上的次要文字色（副标题、提示、说明） */
export function fgSubOnBg(key: string): string {
  return isLightBg(key) ? '#5F5F5F' : '#888888';
}

/** 卡片底色：浅色背景下用近乎实的白卡片，深色背景下保持原来的半透明黑 */
export function cardBgOf(key: string): string {
  return isLightBg(key) ? 'rgba(255,255,255,0.92)' : 'rgba(22,22,22,0.6)';
}

/** 卡片内的主文字色 */
export function fgCardOf(key: string): string {
  return isLightBg(key) ? '#1F1F1F' : '#EEEEEE';
}

/** 卡片内的次要文字色 */
export function fgCardSubOf(key: string): string {
  return isLightBg(key) ? '#6E6E6E' : '#888888';
}

/** 卡片内分隔线 */
export function dividerOf(key: string): string {
  return isLightBg(key) ? 'rgba(0,0,0,0.08)' : 'rgba(255,255,255,0.08)';
}

/** 未选中胶囊底色 */
export function chipBgOf(key: string): string {
  return isLightBg(key) ? 'rgba(0,0,0,0.06)' : 'rgba(66,66,66,0.4)';
}

/** 未选中文字色 */
export function fgMutedOf(key: string): string {
  return isLightBg(key) ? '#6A6A6A' : '#AAAAAA';
}

/** 描边色（色板未选中态 / 卡片边框） */
export function strokeOf(key: string): string {
  return isLightBg(key) ? 'rgba(0,0,0,0.16)' : 'rgba(255,255,255,0.2)';
}

/** 按主题键取背景图（图案沿用原版纹理，仅换色） */
export function bgImageByKey(key: string): Resource {
  switch (key) {
    case 'azure':
      return $r('app.media.bg_azure');
    case 'ocean':
      return $r('app.media.bg_ocean');
    case 'mint':
      return $r('app.media.bg_mint');
    case 'sakura':
      return $r('app.media.bg_sakura');
    case 'grape':
      return $r('app.media.bg_grape');
    case 'sky':
      return $r('app.media.bg_sky');
    case 'dark':
    default:
      return $r('app.media.oobe');
  }
}

/** 按主题键取名称 */
export function bgLabelByKey(key: string): string {
  const hit: BgTheme | undefined = BG_THEMES.find((t: BgTheme) => t.key === key);
  return hit ? hit.label : '原版深色';
}
