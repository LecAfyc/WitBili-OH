/**
 * 视频播放器工具函数
 */

import {
  IjkMediaPlayer,
} from '@ohos/ijkplayer';
import { deviceInfo } from '@kit.BasicServicesKit';
import { getCookieString } from '../api/CookiesApi';
import { HEADERS } from '../api/CommonApi';

// ===== 清晰度偏好 =====

/** 720P / 1080P 的 B 站 qn 值 */
export const QN_720P: number = 64;
export const QN_1080P: number = 80;

/**
 * 默认清晰度：设置里开启「始终使用低分辨率观看」时返回 720P（64），否则 1080P（80）。
 * 仅作为进入播放页时的初始值，用户在详情页或播放页单独选择后仍以用户选择为准。
 */
export function getPreferredQn(): number {
  try {
    let low: boolean | undefined = AppStorage.get<boolean>('preferLowQuality');
    if (low === true) {
      return QN_720P;
    }
  } catch (e) {
    return QN_1080P;
  }
  return QN_1080P;
}

// ===== 时间格式化 =====

export function formatTime(ms: number): string {
  if (ms < 0) {
    ms = 0;
  }
  let totalSec: number = Math.floor(ms / 1000);
  let min: number = Math.floor(totalSec / 60);
  let sec: number = totalSec % 60;
  return min.toString().padStart(2, '0') + ':' + sec.toString().padStart(2, '0');
}

// ===== 电池图标 =====

export function getBatteryIcon(level: number): Resource {
  if (level <= 5) {
    return $r('sys.symbol.battery_5percent');
  }
  if (level <= 10) {
    return $r('sys.symbol.battery_10percent');
  }
  if (level <= 15) {
    return $r('sys.symbol.battery_15percent');
  }
  if (level <= 20) {
    return $r('sys.symbol.battery_20percent');
  }
  if (level <= 30) {
    return $r('sys.symbol.battery_30percent');
  }
  if (level <= 40) {
    return $r('sys.symbol.battery_40percent');
  }
  if (level <= 50) {
    return $r('sys.symbol.battery_50percent');
  }
  if (level <= 60) {
    return $r('sys.symbol.battery_60percent');
  }
  if (level <= 70) {
    return $r('sys.symbol.battery_70percent');
  }
  if (level <= 80) {
    return $r('sys.symbol.battery_80percent');
  }
  if (level <= 90) {
    return $r('sys.symbol.battery_90percent');
  }
  return $r('sys.symbol.battery_100percent');
}

// ===== IJKPlayer 配置 =====

/**
 * 判断是否启用 OHOS MediaCodec 硬解。
 * x86/x86_64 为模拟器架构，MediaCodec 能力不可用，创建硬解节点时会崩溃（SIGFPE），
 * 因此模拟器走 FFmpeg 软解；arm64 真机保留硬解以降低功耗。
 */
function useHardwareVideoDecoder(): boolean {
  const abi: string = deviceInfo.abiList || '';
  return !(abi.includes('x86'));
}

export function applyDefaultPlayerOptions(player: IjkMediaPlayer): void {
  const hardDecode: string = useHardwareVideoDecoder() ? '1' : '0';
  player.setOption('4', 'start-on-prepared', '0');
  player.setOption('4', 'mediacodec-all-videos', hardDecode);
  player.setOption('4', 'mediacodec-auto-rotate', hardDecode);
  player.setOption('4', 'mediacodec-handle-resolution-change', hardDecode);
  player.setOption('4', 'enable-accurate-seek', '0');
  player.setOption('4', 'packet-buffering', '1');
  player.setOption('4', 'max-buffer-size', '20971520');
  player.setOption('4', 'min-frames', '25');
  player.setOption('4', 'framedrop', '1');
  player.setOption('4', 'max-fps', '30');
  player.setOption('4', 'sync-av-start', '1');
  player.setOption('4', 'infbuf', '0');
  // 读超时：15s 对 Wi-Fi 抖动的场景太激进，稍有卡顿就抛 IO 错误触发整条重连链路
  player.setOption('1', 'timeout', '30000000');
  player.setOption('1', 'connect_timeout', '20000000');
  player.setOption('1', 'addrinfo_timeout', '15000000');
  player.setOption('1', 'dns_cache_timeout', '30000000');
  // 让 FFmpeg 的 HTTP 层自己重连续传，避免瞬时断流直接上抛成播放错误
  player.setOption('1', 'reconnect', '1');
  player.setOption('1', 'reconnect_delay_max', '5');
  player.setOption('4', "framedrop", "5");
  player.setOption('4', "soundtouch", "1");
}

export function setupPlayerHeaders(player: IjkMediaPlayer): void {
  let cookieStr: string = getCookieString();
  let headers: Map<string, string> = new Map([
    ['user_agent', HEADERS['User-Agent']],
    ['origin', HEADERS['Origin']],
    ['referer', HEADERS['Referer']],
    ['cookies', cookieStr]
  ]);
  player.setDataSourceHeader(headers);
  player.setOption('1', 'user-agent', HEADERS['User-Agent']);
  player.setOption('1', 'referer', HEADERS['Referer']);
  player.setOption('1', 'cookies', cookieStr);
}
