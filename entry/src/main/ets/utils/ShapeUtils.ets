/**
 * 屏幕形状判定工具
 *
 * 偏好值（screenShape）：auto / round / rect
 * 生效形状（effectiveShape）：round / rect
 *
 * 说明：当前 SDK 的 Display 接口未暴露圆屏标志，
 * 「自动」模式下用物理屏幕宽高比兜底推断：接近正方形按圆形表处理，否则按方形表处理。
 */

import { display } from '@kit.ArkUI';

export type EffectiveShape = 'round' | 'rect';

/** 圆表适配基准：华为 Watch 5，物理 466×466 px，2x 密度 → 逻辑边长 233 vp */
export const WATCH5_SIDE_PX: number = 466;
export const WATCH5_SIDE_VP: number = 233;

export interface ShapeLayout {
  /** 内容四周让位（vp）：圆表边角会被表盘弧线裁掉，需要把内容收进安全区 */
  insetVp: number;
  /** 内容区圆角半径（vp）：圆表按半边长取整圆 */
  cornerVp: number;
}

/** 取当前设备逻辑边长（vp）；取不到时按华为 Watch 5 的 233vp 兜底 */
export function getScreenSideVp(): number {
  try {
    const d = display.getDefaultDisplaySync();
    if (d.width > 0 && d.densityPixels > 0) {
      const side: number = Math.round(d.width / d.densityPixels);
      if (side > 0) {
        return side;
      }
    }
  } catch (e) {
    return WATCH5_SIDE_VP;
  }
  return WATCH5_SIDE_VP;
}

/**
 * 按生效形状给出内容区适配参数。
 * 圆形：内容铺满整块 466×466 圆盘（不让位，避免出现黑边），只按半边长裁成圆，
 *       边角由表盘弧线自然裁切，页面内部各自的安全边距仍由各页面自己的 padding 负责；
 * 方形：占满整块屏幕且不做任何裁切。
 */
export function getShapeLayout(shape: EffectiveShape): ShapeLayout {
  const side: number = getScreenSideVp();
  if (shape === 'round') {
    return {
      insetVp: 0,
      cornerVp: Math.round(side / 2)
    };
  }
  return { insetVp: 0, cornerVp: 0 };
}

/** 根据物理屏幕宽高推断设备形状 */
export function detectDeviceShape(): EffectiveShape {
  try {
    const d = display.getDefaultDisplaySync();
    if (d.width > 0 && d.height > 0) {
      const ratio: number = Math.max(d.width, d.height) / Math.min(d.width, d.height);
      // 圆形表物理分辨率通常接近正方形；方形/长方表盘宽高比明显大于 1
      if (ratio <= 1.1) {
        return 'round';
      }
    }
    return 'rect';
  } catch (e) {
    return 'round';
  }
}

/** 结合用户偏好与设备实际形状，得到最终生效形状 */
export function resolveEffectiveShape(pref: string): EffectiveShape {
  if (pref === 'round') {
    return 'round';
  }
  if (pref === 'rect') {
    return 'rect';
  }
  return detectDeviceShape();
}
