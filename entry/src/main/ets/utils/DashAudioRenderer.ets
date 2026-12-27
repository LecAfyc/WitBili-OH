/**
 * DASH 音频渲染器（IJKPlayer 纯音频实例）
 *
 * 早期版本用 AVPlayer 播 DASH 音频，但 AVPlayer 的 setSpeed 只接受 5 个固定档位
 * （0.75 / 1.00 / 1.25 / 1.75 / 2.00），1.5x、3.0x 这类档位根本设不进去，
 * 音频与画面倍率不一致 → 每秒稳定累积 0.25s 偏差 → 一直“音画不同步”。
 *
 * 现在改用 ijk 的纯音频原生模块（libijkplayer_audio_napi.so）：
 * 倍率走 FFmpeg 的 playback rate，任意档位精确生效，和视频用同一个倍率字符串，
 * 从源头消除累漂；同步只剩“起播对齐 + 少量 seek 校正”这一件事。
 */

import {
  IjkMediaPlayer,
  OnPreparedListener,
  OnErrorListener,
  OnCompletionListener,
  OnInfoListener
} from '@ohos/ijkplayer';
import { getCookieString } from '../api/CookiesApi';
import { HEADERS } from '../api/CommonApi';

export enum AudioRenderState {
  IDLE = 'idle',
  PREPARING = 'preparing',
  PLAYING = 'playing',
  PAUSED = 'paused',
  COMPLETED = 'completed',
  ERROR = 'error',
  RELEASED = 'released'
}

export type AudioStateCallback = (state: AudioRenderState, message?: string) => void;

export class DashAudioRenderer {
  private player: IjkMediaPlayer | null = null;
  private state: AudioRenderState = AudioRenderState.IDLE;
  private stateCallback: AudioStateCallback | null = null;
  /** 允许的最大漂移，超过才 seek；同倍率下正常不会碰到 */
  private readonly MAX_DRIFT_MS: number = 350;
  /** 纯音频实例在原生层的唯一 id，不能为空，也不能和视频实例冲突 */
  private readonly PLAYER_ID: string = 'witbiliAudioPlayer';
  private firstAudioPosMs: number = -1;
  private lastDiagLogMs: number = 0;
  private playStartMs: number = 0;
  private seekCount: number = 0;
  private playbackSpeed: number = 1.0;
  private prepared: boolean = false;
  /** prepare 之前收到的 seek 请求 */
  private pendingSeekMs: number = -1;
  /** prepare 之前请求过播放 */
  private pendingPlay: boolean = false;
  private released: boolean = false;

  onStateChange(callback: AudioStateCallback): void {
    this.stateCallback = callback;
  }

  getState(): AudioRenderState {
    return this.state;
  }

  isReady(): boolean {
    return this.prepared && !this.released;
  }

  getCurrentPositionMs(): number {
    if (!this.player) {
      return -1;
    }
    try {
      return this.player.getCurrentPosition();
    } catch (_e) {
      return -1;
    }
  }

  isAudioPlaying(): boolean {
    return this.state === AudioRenderState.PLAYING;
  }

  async init(url: string): Promise<void> {
    this.release();
    this.released = false;
    this.prepared = false;
    this.pendingSeekMs = -1;
    this.pendingPlay = false;
    this.firstAudioPosMs = -1;
    this.lastDiagLogMs = 0;
    this.playStartMs = 0;
    this.seekCount = 0;
    this.setState(AudioRenderState.PREPARING);

    let p: IjkMediaPlayer = new IjkMediaPlayer();
    p.setAudioId(this.PLAYER_ID);
    this.player = p;

    await new Promise<void>((resolve, reject) => {
      let settled: boolean = false;
      let timerId: number = setTimeout(() => {
        if (!settled) {
          settled = true;
          reject(new Error('音频准备超时'));
        }
      }, 25000);

      p.setOnPreparedListener({
        onPrepared: () => {
          this.prepared = true;
          clearTimeout(timerId);
          // 先对齐到目标位置，再决定是否起播，避免“音频从 0 起跑、画面从别处开始”
          if (this.pendingSeekMs >= 0) {
            let target: number = this.pendingSeekMs;
            this.pendingSeekMs = -1;
            try {
              this.player?.seekTo(String(Math.round(target)));
            } catch (_e) { /* ignore */
            }
          }
          // prepare 之后倍率会被重置，补一次
          this.applySpeedInternal();
          this.setState(AudioRenderState.PAUSED);
          if (this.pendingPlay) {
            this.pendingPlay = false;
            this.play();
          }
          if (!settled) {
            settled = true;
            resolve();
          }
        }
      } as OnPreparedListener);

      p.setOnErrorListener({
        onError: (what: number, extra: number) => {
          console.error('[DashAudioRenderer] 音频流错误: ' + what + ',' + extra);
          clearTimeout(timerId);
          this.setState(AudioRenderState.ERROR, 'audio error ' + what);
          if (!settled) {
            settled = true;
            reject(new Error('音频流错误 ' + what + ',' + extra));
          }
        }
      } as OnErrorListener);

      p.setOnCompletionListener({
        onCompletion: () => {
          this.setState(AudioRenderState.COMPLETED);
        }
      } as OnCompletionListener);

      p.setOnInfoListener({
        onInfo: (what: number, _extra: number) => {
          // 701/702 只做日志，缓冲状态由播放页统一管
          if (what === 701 || what === 702) {
            console.info('[DashAudioRenderer] info ' + what);
          }
        }
      } as OnInfoListener);

      try {
        p.setDebug(true);
        p.native_setup();
        // soundtouch 必须在 setSpeed 之前打开，否则变速会变调
        p.setOption(IjkMediaPlayer.OPT_CATEGORY_PLAYER, 'soundtouch', '1');
        p.setOption(IjkMediaPlayer.OPT_CATEGORY_PLAYER, 'start-on-prepared', '0');
        p.setOption(IjkMediaPlayer.OPT_CATEGORY_PLAYER, 'packet-buffering', '1');
        p.setOption(IjkMediaPlayer.OPT_CATEGORY_PLAYER, 'max-buffer-size', '10485760');
        p.setOption(IjkMediaPlayer.OPT_CATEGORY_FORMAT, 'timeout', '30000000');
        p.setOption(IjkMediaPlayer.OPT_CATEGORY_FORMAT, 'connect_timeout', '20000000');
        p.setOption(IjkMediaPlayer.OPT_CATEGORY_FORMAT, 'reconnect', '1');
        p.setOption(IjkMediaPlayer.OPT_CATEGORY_FORMAT, 'reconnect_delay_max', '5');

        let headers: Map<string, string> = new Map([
          ['user_agent', HEADERS['User-Agent']],
          ['origin', HEADERS['Origin']],
          ['referer', HEADERS['Referer']],
          ['cookies', getCookieString()]
        ]);
        p.setDataSourceHeader(headers);
        p.setDataSource(url);
        // 不加这行收不到 prepared / error 回调
        p.setMessageListener();
        p.prepareAsync();
      } catch (e) {
        clearTimeout(timerId);
        console.error('[DashAudioRenderer] 初始化异常: ' + String(e));
        this.setState(AudioRenderState.ERROR, 'init failed');
        if (!settled) {
          settled = true;
          reject(new Error('音频初始化失败: ' + String(e)));
        }
      }
    });
  }

  play(): void {
    if (!this.player || this.released || this.state === AudioRenderState.ERROR) {
      return;
    }
    if (!this.prepared) {
      this.pendingPlay = true;
      return;
    }
    try {
      this.playStartMs = Date.now();
      this.player.start();
      this.setState(AudioRenderState.PLAYING);
    } catch (e) {
      console.error('[DashAudioRenderer] play 失败: ' + String(e));
    }
  }

  pause(): void {
    this.pendingPlay = false;
    try {
      this.player?.pause();
    } catch (_e) { /* ignore */
    }
    this.setState(AudioRenderState.PAUSED);
  }

  /**
   * 设置音频倍速。
   * ijk 走 FFmpeg 的 playback rate，0.5～3.0 全档位精确生效，
   * 与视频侧用同一个倍率字符串，因此不会再出现“音频追不上画面”。
   */
  setSpeed(speed: number): void {
    this.playbackSpeed = Math.max(0.5, Math.min(3.0, speed));
    this.applySpeedInternal();
  }

  private applySpeedInternal(): void {
    if (!this.player) {
      return;
    }
    try {
      this.player.setSpeed(String(this.playbackSpeed) + 'f');
      console.info('[DashAudioRenderer] 倍速 -> ' + this.playbackSpeed + 'x');
    } catch (e) {
      console.warn('[DashAudioRenderer] setSpeed(' + this.playbackSpeed + ') 失败: ' + String(e));
    }
  }

  /** 当前音频倍速 */
  getSpeed(): number {
    return this.playbackSpeed;
  }

  seekTo(positionMs: number): void {
    if (!this.player || this.released) {
      return;
    }
    let target: number = Math.max(0, Math.round(positionMs));
    if (!this.prepared) {
      this.pendingSeekMs = target;
      return;
    }
    this.seekCount++;
    try {
      this.player.seekTo(String(target));
    } catch (e) {
      console.warn('[DashAudioRenderer] seekTo 失败: ' + String(e));
    }
    // seek 之后倍率偶尔会被吃掉，补一次
    if (Math.abs(this.playbackSpeed - 1.0) > 0.01) {
      setTimeout(() => {
        if (this.player && !this.released) {
          this.applySpeedInternal();
        }
      }, 120);
    }
  }

  stop(): void {
    try {
      this.player?.stop();
    } catch (_e) { /* ignore */
    }
    this.setState(AudioRenderState.IDLE);
  }

  release(): void {
    this.pendingPlay = false;
    this.pendingSeekMs = -1;
    this.prepared = false;
    let p: IjkMediaPlayer | null = this.player;
    this.player = null;
    if (p) {
      try {
        p.stop();
      } catch (_e) { /* ignore */
      }
      try {
        p.release();
      } catch (_e) { /* ignore */
      }
    }
    this.released = true;
    this.setState(AudioRenderState.RELEASED);
  }

  /**
   * 与视频位置对齐。
   * 同倍率下两者速率一致，这里的校正只处理起播偏差、seek 后的错位和网络抖动，
   * 阈值 350ms，平时基本不会触发，所以不会有持续的断点声。
   */
  syncPosition(videoPositionMs: number): void {
    if (!this.player || !this.prepared || this.released) {
      return;
    }
    if (this.state !== AudioRenderState.PLAYING && this.state !== AudioRenderState.PAUSED) {
      return;
    }
    try {
      let audioPosMs: number = this.getCurrentPositionMs();
      let nowMs: number = Date.now();
      let elapsedSincePlay: number = nowMs - this.playStartMs;

      if (audioPosMs > 0 && this.firstAudioPosMs <= 0) {
        this.firstAudioPosMs = audioPosMs;
        console.info('[DashAudioRenderer] 首次音频位置: ' + audioPosMs + 'ms');
      }

      if (nowMs - this.lastDiagLogMs > 5000) {
        this.lastDiagLogMs = nowMs;
        console.info('[DashAudioRenderer] a=' + Math.round(audioPosMs) + 'ms v=' + Math.round(videoPositionMs)
          + 'ms seek#' + this.seekCount + ' x' + this.playbackSpeed);
      }

      if (audioPosMs <= 0 || (elapsedSincePlay < 800 && audioPosMs < 400)) {
        return;
      }

      let drift: number = audioPosMs - videoPositionMs;
      if (Math.abs(drift) > this.MAX_DRIFT_MS && Math.abs(drift) < 30000) {
        console.info('[DashAudioRenderer] 漂移 ' + Math.round(drift) + 'ms，对齐一次');
        this.seekTo(videoPositionMs);
      } else if (Math.abs(drift) >= 30000) {
        console.warn('[DashAudioRenderer] 漂移过大 ' + Math.round(drift) + 'ms，跳过');
      }
    } catch (e) {
      console.warn('[DashAudioRenderer] syncPosition: ' + String(e));
    }
  }

  private setState(newState: AudioRenderState, message?: string): void {
    if (newState === this.state) {
      return;
    }
    let old = this.state;
    this.state = newState;
    console.info('[DashAudioRenderer] ' + old + ' → ' + newState + (message ? ' (' + message + ')' : ''));
    this.stateCallback?.(newState, message);
  }
}
