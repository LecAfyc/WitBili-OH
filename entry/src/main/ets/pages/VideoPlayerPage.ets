/**
 * 视频播放页面
 *
 * 支持 DASH（IJKPlayer 视频 + DashAudioRenderer 音频分离渲染）
 * 和 MP4（IJKPlayer 一体渲染）两种模式。
 *
 * 导航参数：{ videoCard, cid, qn }
 */

import {
  IjkMediaPlayer,
  OnPreparedListener,
  OnErrorListener,
  OnCompletionListener,
  OnVideoSizeChangedListener,
  OnBufferingUpdateListener,
  OnSeekCompleteListener,
  OnInfoListener
} from '@ohos/ijkplayer';
import { common } from '@kit.AbilityKit';
import { VideoCard } from '../model/ContentCard';
import { getDashPlayUrl, getPgDashPlayUrl, DashPlayUrlResult } from '../api/VideoStreamApi';
import { reportWatchProgress } from '../api/HistoryApi';
import { DashAudioRenderer, AudioRenderState } from '../utils/DashAudioRenderer';
import { BarrageView, BarrageController, BarrageItem, BarrageOption } from '@esky/barrage';
import { getDanmakuItems, DanmakuData, createBarrageItem } from '../api/DanmakuApi';
import { VideoQuality } from '../api/VideoDetailApi';
import batteryInfo from '@ohos.batteryInfo';
import vibrator from '@ohos.vibrator';
import { audio as harmoniousAudio } from '@kit.AudioKit';
import { LengthMetrics, window } from '@kit.ArkUI';
import { applyDefaultPlayerOptions, setupPlayerHeaders, getPreferredQn, formatTime } from '../utils/VideoPlayerUtils';
import { VideoPlayerMoreSheetContent } from '../components/VideoPlayerMoreSheetContent';

/** 固定在画面上的弹幕（顶部 / 底部弹幕），由页面自己渲染 */
interface FixedDanmaku {
  key: number;
  text: string;
  /** 过期时刻：视频时间轴上的毫秒位置（不是墙上时间，暂停时不会继续倒计时） */
  expireAt: number;
}

@Component
export struct VideoPlayerPage {
  @Consume('pageStack') pageStack: NavPathStack;
  // ===== 导航参数 =====
  @State videoCard: VideoCard | null = null;
  @State cid: number = 0;
  @State qn: number = 80;
  /** 播放来源：video=普通稿件，pgc=番剧 */
  @State source: string = 'video';
  /** 番剧单集 ep_id（source=pgc 时有效） */
  @State epId: number = 0;
  // ===== 播放器状态 =====
  @State videoUrl: string = '';
  @State audioUrl: string = '';
  @State isDashStream: boolean = false;
  @State isLoading: boolean = true;
  @State errorMsg: string = '';
  @State isPlaying: boolean = false;
  @State playSpeed: number = 1.0;
  // ===== 音频 =====
  @State stateText: string = '';
  // ===== 手势缩放与拖拽 =====
  @State curScale: number = 1.0;
  @State curOffsetX: number = 0;
  @State curOffsetY: number = 0;
  @State containerWidth: number = 0;
  @State containerHeight: number = 0;
  @State private baseWidth: number = 0;
  @State private baseHeight: number = 0;
  // ===== 弹幕 =====
  private barrageController: BarrageController = new BarrageController();
  @State barrageReady: boolean = false;
  // ===== UI 控制 =====
  @State showControls: boolean = false;
  @State showMoreSheet: boolean = false;
  @State currentSpeed: number = 1.0;
  @State currentProgress: number = 0;
  @State isSeeking: boolean = false;
  @State isSeekLoading: boolean = false;
  @State isBuffering: boolean = false;
  /** 真实缓冲状态（逻辑用）之外的「是否画遮罩」：短暂抖动不弹遮罩，避免看起来一直在加载 */
  @State showBufferOverlay: boolean = false;
  @State isReconnecting: boolean = false;
  @State retryCount: number = 0;
  @State hasPlaybackStarted: boolean = false;
  private savedPositionOnError: number = 0;
  private readonly MAX_RETRY: number = 3;
  /** 稳定播放计时器：稳定播放 30s 后才把重连计数清零，避免抖动时无限重连 */
  private stableTimerId: number | undefined = undefined;
  @State totalDuration: number = 0;
  @State wasPlayingBeforeSheet: boolean = false;
  @State danmakuEnabled: boolean = true;
  /** 设置页「始终开启弹幕」：开启后本页弹幕强制常开，弹幕按钮不再可关 */
  @StorageProp('alwaysDanmaku') @Watch('onAlwaysDanmakuChanged') alwaysDanmaku: boolean = false;
  /** 设置页「永不记录历史记录」：在线切换即刻生效，不用退出重进播放页 */
  @StorageProp('neverRecordHistory') @Watch('onNeverRecordChanged') neverRecordHistory: boolean = false;
  /** 固定在顶部的弹幕（B 站 type=5） */
  @State topDanmakuList: Array<FixedDanmaku> = [];
  /** 固定在底部的弹幕（B 站 type=4） */
  @State bottomDanmakuList: Array<FixedDanmaku> = [];
  // ===== 画面黑边：固定弹幕只落在黑边里，避免和滚动弹幕叠在一起 =====
  /** 画面可见顶部（容器坐标）：这条线以上是上方黑边 */
  @State private videoTopEdge: number = 0;
  /** 画面可见底部（容器坐标）：这条线以下是下方黑边 */
  @State private videoBottomEdge: number = 0;
  /** 滚动弹幕区域（= 画面可见矩形），滚动弹幕不再滚进黑边 */
  @State private barrageLeft: number = 0;
  @State private barrageTop: number = 0;
  @State private barrageAreaWidth: number = 0;
  @State private barrageAreaHeight: number = 0;
  /** 单行固定弹幕的高度（11px 字 + 描边留白） */
  private readonly FIXED_DANMAKU_LINE: number = 16;
  @State currentVolume: number = 0.8;
  @State currentBrightness: number = 0.5;
  @State batteryLevel: number = 100;
  @State availableQualities: VideoQuality[] = [];
  @State currentQnName: string = '';
  /** 离线缓存播放：非空时直接用沙箱里的本地文件，不再走网络解析 */
  private localVideoPath: string = '';
  private localAudioPath: string = '';
  // ===== 视频尺寸 =====
  @State private videoWidth: number = 16;
  @State private videoHeight: number = 9;
  private audioRenderer: DashAudioRenderer | null = null;
  private audioInitStarted: boolean = false;
  private syncTimerId: number | undefined = undefined;
  private lastAudioSeekMs: number = 0;
  // ===== 观看进度上报（历史记录）=====
  /** 上次上报的时间戳，用于节流，避免每次点屏幕都发请求 */
  private lastReportAt: number = 0;
  /** 是否已有一次上报在途，防止并发请求堆积 */
  private reportInFlight: boolean = false;
  /** 两次上报的最小间隔：60s */
  private readonly REPORT_MIN_INTERVAL_MS: number = 60000;
  /** 定时上报：只有它负责上报，交互（点屏幕/开面板）不再触发网络请求 */
  private reportTimerId: number | undefined = undefined;
  /** 缓冲看门狗：701 之后迟迟等不到 702 时兜底收掉「加载中」 */
  private bufferWatchdogId: number | undefined = undefined;
  /** 进入缓冲时的视频位置，用于判断画面是否仍在推进 */
  private bufferStartPosMs: number = 0;
  /** 缓冲遮罩延迟显示：轻抖 500ms 内不弹「加载中」 */
  private bufferOverlayTimerId: number | undefined = undefined;
  private readonly MIN_SCALE: number = 0.5;
  private readonly MAX_SCALE: number = 3.0;
  private maxOffsetX: number = 0;
  private minOffsetX: number = 0;
  private maxOffsetY: number = 0;
  private minOffsetY: number = 0;
  private saveScale: number = 1.0;
  private saveOffsetX: number = 0;
  private saveOffsetY: number = 0;
  private speedBeforeLongPress: number = 1.0;
  /** 倍速巡航定时器：播放器偶尔自己把倍速吃掉，这里定期补回来 */
  private speedGuardTimerId: number | undefined = undefined;
  // ===== IJKPlayer =====
  private mIjkMediaPlayer = IjkMediaPlayer.getInstance();
  private mContext: object | undefined = undefined;
  private readonly XCOMPONENT_ID: string = 'xcomponentId';
  private xcController: XComponentController = new XComponentController();
  private danmakuDataList: Array<DanmakuData> = [];
  private danmakuIndex: number = 0;
  private danmakuTimer: number | undefined = undefined;
  private lastCheckedPosition: number = 0;
  private fixedDanmakuSeq: number = 0;
  /** 单条固定弹幕在屏上停留时长（毫秒基准，长文本略加长） */
  private readonly FIXED_DANMAKU_BASE_MS: number = 4200;
  /** 落后当前播放位置多少秒以上的弹幕直接丢弃，避免积压导致"慢半拍" */
  private readonly DANMAKU_MAX_LAG_SEC: number = 2.0;
  // ===== 历史记录上报 =====
  private controlsTimerId: number | undefined = undefined;
  private moreProgressTimerId: number | undefined = undefined;


  pause(): void {
    // 暂停前补一次进度上报（受「永不记录历史记录」开关约束）
    this.doReportProgress(true);
    try {
      this.mIjkMediaPlayer.pause();
    } catch (_e) { /* ignore */
    }
    if (this.isDashStream && this.audioRenderer) {
      this.audioRenderer.pause();
    }
    this.isPlaying = false;
    this.barrageController.pause()
  }

  resume(seekMs?: number): void {
    try {
      if (seekMs !== undefined) {
        this.mIjkMediaPlayer.seekTo(String(Math.round(seekMs)));
      }
      this.mIjkMediaPlayer.start();
    } catch (_e) { /* ignore */
    }
    if (this.isDashStream && this.audioRenderer && !this.isBuffering) {
      if (seekMs !== undefined) {
        this.audioRenderer.seekTo(seekMs);
      }
      // 先把倍速下发给音频，再 play，否则 AVPlayer 会从 1.0x 起播
      this.audioRenderer.setSpeed(this.currentSpeed);
      this.audioRenderer.play();
    }
    // 从更多面板 / 暂停态恢复时，ijk 会把速度回落，这里补一次
    this.applySpeedToPlayers();
    this.isPlaying = true;
    if (seekMs !== undefined) {
      this.danmakuIndex = 0;
    }
    if (this.danmakuEnabled) {
      this.barrageController.start();
    }
    if (this.danmakuTimer === undefined) {
      this.startDanmakuTimer();
    }
  }

  togglePlayPause(): void {
    if (this.isPlaying) {
      this.pause();
    } else {
      this.resume();
    }
  }

  seekTo(positionMs: number): void {
    let pos: number = Math.round(Math.max(0, positionMs));
    // 拖动时先收掉上一轮的缓冲状态，避免旧遮罩一直挂着不消失
    this.clearBufferWatchdog();
    this.clearBufferOverlayTimer();
    this.showBufferOverlay = false;
    this.isBuffering = false;
    this.isSeekLoading = true;
    setTimeout(() => {
      this.isSeekLoading = false;
    }, 3000);
    try {
      this.mIjkMediaPlayer.seekTo(String(pos));
    } catch (_e) {
      this.isSeekLoading = false;
    }
    if (this.isDashStream && this.audioRenderer) {
      this.audioRenderer.seekTo(pos);
    }
    this.danmakuIndex = 0;
    this.lastCheckedPosition = pos / 1000;
  }

  setSpeed(speed: number): void {
    this.currentSpeed = speed;
    this.applySpeedToPlayers();
    if (Math.abs(speed - 1.0) <= 0.01) {
      this.stopSpeedGuard();
    } else {
      this.startSpeedGuard();
    }
  }

  /**
   * 把 currentSpeed 重新下发到视频与音频两条播放器上。
   *
   * ijk 的倍速只对「当前这一条已建立的流」生效：重连、切清晰度、缓冲恢复、
   * 音频重新初始化之后都会悄悄回到 1.0x，所以这些时机都要补一次。
   * 音频同样是 ijk 纯音频实例，倍率字符串与视频完全一致，不会再出现
   * 「音频只有 5 个档位、追不上画面」的累漂。
   */
  private applySpeedToPlayers(): void {
    const speed: number = this.currentSpeed;
    try {
      console.info('[IjkPlayer] Try change speed to ' + speed);
      this.mIjkMediaPlayer.setSpeed(String(speed) + 'f');
    } catch (e) {
      // ijk 只接受字符串形式的选项值，失败的常见原因是这条流已经重建
      console.error('[IjkPlayer] 变速失败，原因：' + JSON.stringify(e));
    }
    if (this.isDashStream && this.audioRenderer) {
      this.audioRenderer.setSpeed(speed);
    }
  }

  /**
   * 倍速保持：ijk 在 seek、缓冲恢复、硬解重建之后会把 playback rate 悄悄吃回 1.0。
   * 1s 巡航一次，发现掉档立刻补发，音频与视频一起补。
   */
  private startSpeedGuard(): void {
    this.stopSpeedGuard();
    this.speedGuardTimerId = setInterval(() => {
      if (!this.isPlaying || this.isBuffering) {
        return;
      }
      let speed: number = this.currentSpeed;
      if (Math.abs(speed - 1.0) <= 0.01) {
        return;
      }
      try {
        let actual: number = this.mIjkMediaPlayer.getSpeed();
        // 读不到（0/NaN）时不做判断，避免误判后反复重设
        if (actual > 0.01 && Math.abs(actual - speed) > 0.05) {
          console.info('[IjkPlayer] 倍速被重置为 ' + actual + '，补回 ' + speed);
          this.mIjkMediaPlayer.setSpeed(String(speed) + 'f');
        }
      } catch (_e) { /* ignore */
      }
      if (this.isDashStream && this.audioRenderer) {
        let audioSpeed: number = this.audioRenderer.getSpeed();
        if (Math.abs(audioSpeed - speed) > 0.05) {
          this.audioRenderer.setSpeed(speed);
        }
      }
    }, 1000);
  }

  private stopSpeedGuard(): void {
    if (this.speedGuardTimerId !== undefined) {
      clearInterval(this.speedGuardTimerId);
      this.speedGuardTimerId = undefined;
    }
  }

  // ===================================================================
  //  生命周期
  // ===================================================================

  aboutToDisappear(): void {
    this.clearBufferWatchdog();
    this.clearBufferOverlayTimer();
    this.stopReportTimer();
    this.stopSpeedGuard();
    this.releasePlayer();
    this.releaseAudio();
    this.stopDanmakuTimer();
    this.stopSyncTimer();
    this.clearRetryReset();
    this.clearControlsTimer();
    this.clearMoreProgressTimer();
  }

  build() {
    NavDestination() {
      Stack() {
        // ── 内层：视频内容 + 弹幕 + 原有手势 ──
        Stack() {
          if (this.isLoading) {
            LoadingProgress().width(40).height(40).align(Alignment.Center)
          } else if (this.errorMsg) {
            Column() {
              Text(this.errorMsg).fontSize(16).fontColor(Color.Red).textAlign(TextAlign.Center)
              Text('点击重试')
                .fontSize(13)
                .fontColor('#FB7299')
                .margin({ top: 10 })
                .padding({ left: 14, right: 14, top: 6, bottom: 6 })
                .borderRadius(14)
                .backgroundColor('#2A2A2A')
            }
            .width('100%')
            .alignItems(HorizontalAlign.Center)
            .justifyContent(FlexAlign.Center)
            .onClick(() => {
              this.manualRetry();
            })
          } else {
            XComponent({
              id: this.XCOMPONENT_ID,
              type: XComponentType.SURFACE,
              controller: this.xcController,
              libraryname: 'ijkplayer_napi'
            })
              .onLoad((context: object) => {
                this.mContext = context;
                this.startPlay();
              })
              .onDestroy(() => {
                this.releasePlayer();
              })
              .width(this.baseWidth * this.curScale)
              .height(this.baseHeight * this.curScale)
              .translate({ x: this.curOffsetX, y: this.curOffsetY })

            if (this.isReconnecting) {
              Column() {
                LoadingProgress().width(40).height(40).color(Color.White)
                Text('正在重连 (' + this.retryCount + '/' + this.MAX_RETRY + ')')
                  .fontSize(12)
                  .fontColor(Color.White)
                  .margin({ top: 8 })
              }
              .justifyContent(FlexAlign.Center)
              .backgroundColor('rgba(0,0,0,0.3)')
              .borderRadius(12)
              .padding(16)
            } else if (this.showBufferOverlay) {
              Column() {
                LoadingProgress().width(40).height(40).color(Color.White)
                Text('加载中')
                  .fontSize(12)
                  .fontColor(Color.White)
                  .margin({ top: 8 })
              }
              .justifyContent(FlexAlign.Center)
              .backgroundColor('rgba(0,0,0,0.3)')
              .borderRadius(12)
              .padding(16)
            }

            if (this.stateText) {
              Row() {
                Text(this.stateText)
                  .fontSize(12)
                  .fontColor('#AAAAAA')
                  .padding({
                    left: 8,
                    right: 8,
                    top: 4,
                    bottom: 4
                  })
                  .backgroundColor('rgba(0,0,0,0.5)')
                  .borderRadius(8)
              }
              .position({ x: 0, y: 8 })
              .justifyContent(FlexAlign.Center)
              .width('100%')
            }

            if (this.barrageReady && this.danmakuEnabled) {
              BarrageView({
                barrageController: this.barrageController,
                option: {
                  maxLine: 4,
                  speed: 1.5,
                  textAlpha: 0.7,
                  isShowFPS: false
                } as BarrageOption,
                onCanvasReady: () => {
                  this.barrageController.start();
                },
                onTouchBarrage: (item: BarrageItem) => {
                  this.handleDanmakuTap(item);
                }
              }).width(this.barrageWidthValue()).height(this.barrageHeightValue())
                .position({ x: this.barrageLeft, y: this.barrageTop })
            }

            // 置顶弹幕（B 站 type=5）：只允许显示在画面上方的黑边里，贴黑边下沿
            if (this.danmakuEnabled && this.topDanmakuList.length > 0) {
              Column({ space: 2 }) {
                ForEach(this.visibleTopDanmaku(), (d: FixedDanmaku) => {
                  Text(d.text)
                    .fontSize(11)
                    .fontColor('#FFFFFF')
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .textShadow([
                      { radius: 1, color: '#000000', offsetX: 1, offsetY: 0 },
                      { radius: 1, color: '#000000', offsetX: -1, offsetY: 0 },
                      { radius: 1, color: '#000000', offsetX: 0, offsetY: 1 },
                      { radius: 1, color: '#000000', offsetX: 0, offsetY: -1 },
                      { radius: 1, color: '#000000', offsetX: 1, offsetY: 1 },
                      { radius: 1, color: '#000000', offsetX: -1, offsetY: 1 },
                      { radius: 1, color: '#000000', offsetX: 1, offsetY: -1 },
                      { radius: 1, color: '#000000', offsetX: -1, offsetY: -1 },
                      { radius: 2, color: 'rgba(0,0,0,0.9)', offsetX: 0, offsetY: 0 }
                    ])
                }, (d: FixedDanmaku) => d.key.toString())
              }
              .width('100%')
              .height(this.topDanmakuAreaHeight())
              .position({ x: 0, y: this.topDanmakuOffsetY() })
              .justifyContent(FlexAlign.End)
              .alignItems(HorizontalAlign.Center)
              .clip(true)
              .hitTestBehavior(HitTestMode.None)
            }

            // 置底弹幕（B 站 type=4）：只允许显示在画面下方的黑边里，贴黑边上沿
            if (this.danmakuEnabled && this.bottomDanmakuList.length > 0) {
              Column({ space: 2 }) {
                ForEach(this.visibleBottomDanmaku(), (d: FixedDanmaku) => {
                  Text(d.text)
                    .fontSize(11)
                    .fontColor('#FFFFFF')
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .textShadow([
                      { radius: 1, color: '#000000', offsetX: 1, offsetY: 0 },
                      { radius: 1, color: '#000000', offsetX: -1, offsetY: 0 },
                      { radius: 1, color: '#000000', offsetX: 0, offsetY: 1 },
                      { radius: 1, color: '#000000', offsetX: 0, offsetY: -1 },
                      { radius: 1, color: '#000000', offsetX: 1, offsetY: 1 },
                      { radius: 1, color: '#000000', offsetX: -1, offsetY: 1 },
                      { radius: 1, color: '#000000', offsetX: 1, offsetY: -1 },
                      { radius: 1, color: '#000000', offsetX: -1, offsetY: -1 },
                      { radius: 2, color: 'rgba(0,0,0,0.9)', offsetX: 0, offsetY: 0 }
                    ])
                }, (d: FixedDanmaku) => d.key.toString())
              }
              .width('100%')
              .height(this.bottomDanmakuAreaHeight())
              .position({ x: 0, y: this.bottomDanmakuOffsetY() })
              .justifyContent(FlexAlign.Start)
              .alignItems(HorizontalAlign.Center)
              .clip(true)
              .hitTestBehavior(HitTestMode.None)
            }
          }
        }
        .width('100%').height('100%')
        .clip(true)
        .align(Alignment.Center)
        .onAreaChange((_: Area, newValue: Area) => {
          this.containerWidth = newValue.width as number;
          this.containerHeight = newValue.height as number;
          this.calcBaseSize();
          this.calcBoundary();
        })
        .gesture(
          GestureGroup(GestureMode.Exclusive,
            TapGesture({ count: 2 }).onAction(() => {
              this.onDoubleTap();
            }),
            PinchGesture()
              .onActionStart(() => {
                this.onPinchStart();
              })
              .onActionUpdate((e) => {
                this.onPinchUpdate(e);
              })
              .onActionEnd(() => {
                this.onPinchEnd();
              }),
            PanGesture({ fingers: 1, distance: 3 })
              .onActionStart(() => {
                this.onPanStart();
              })
              .onActionUpdate((e) => {
                this.onPanUpdate(e);
              })
              .onActionEnd(() => {
                this.onPanEnd();
              }),
            LongPressGesture({ duration: 500 })
              .onAction(() => {
                this.onLongPressStart();
              })
              .onActionEnd(() => {
                this.onLongPressEnd();
              })
          )
        )
        .focusable(true)
        .focusOnTouch(true)
        .defaultFocus(!this.showMoreSheet)
        .onDigitalCrown((event: CrownEvent) => {
          event.stopPropagation();
          this.onDigitalCrownAction(event);
        })

        // ── Controls 覆盖层 ──
        Column() {
          this.ControlsOverlay()
        }
        .visibility(this.showControls ? Visibility.Visible : Visibility.Hidden)
        .animation({ duration: 100, curve: Curve.EaseOut })
      }
      .width('100%')
      .height('100%')
      .backgroundColor(Color.Black)
      .gesture(
        TapGesture({ count: 1 }).onAction(() => {
          this.onSingleTap();
        })
      )
      .bindSheet($$this.showMoreSheet, this.MoreSheet(), {
        detents: [SheetSize.MEDIUM,SheetSize.LARGE],
        backgroundColor: 'rgba(28,28,30,0.45)',
        blurStyle: BlurStyle.BACKGROUND_THIN,
        onDisappear: () => {
          this.clearMoreProgressTimer();
          if (this.wasPlayingBeforeSheet) {
            this.resume();
          }
        }
      })
    }
    .hideBackButton(true).hideTitleBar(true)
    .onReady((context: NavDestinationContext) => {
      let param = context.pathInfo.param as Record<string, Object>;
      if (param) {
        this.videoCard = param['videoCard'] as VideoCard;
        this.cid = param['cid'] as number;
        if (param['source'] !== undefined) {
          this.source = param['source'] as string;
        }
        if (param['epId'] !== undefined) {
          this.epId = param['epId'] as number;
        }
        if (param['qn'] !== undefined) {
          this.qn = param['qn'] as number;
        }
        if (param['localVideo'] !== undefined && param['localVideo'] !== null) {
          this.localVideoPath = param['localVideo'] as string;
        }
        if (param['localAudio'] !== undefined && param['localAudio'] !== null) {
          this.localAudioPath = param['localAudio'] as string;
        }
      }
      // 弹幕初始状态跟随设置：设置关闭时弹幕自动关，开启时始终开
      this.danmakuEnabled = this.alwaysDanmaku;
      // 没有带清晰度参数时按设置里的低分辨率偏好取默认值
      if (!(this.qn > 0)) {
        this.qn = getPreferredQn();
      }
      let paramOk: boolean = this.cid > 0;
      if (this.localVideoPath !== '') {
        // 离线缓存播放：不需要在线解析，cid 只用于拉弹幕
        paramOk = true;
      } else if (this.source === 'pgc') {
        paramOk = paramOk && this.epId > 0;
      } else {
        paramOk = paramOk && this.videoCard !== null;
      }
      if (paramOk) {
        this.fetchPlayUrl();
      } else {
        this.errorMsg = '参数错误';
        this.isLoading = false;
      }
    })
  }

  // ===================================================================
  //  播放地址获取
  // ===================================================================

  getVideoPosition(): number {
    try {
      return this.mIjkMediaPlayer.getCurrentPosition();
    } catch (_e) {
      return -1;
    }
  }

  // ===================================================================
  //  DASH 音频渲染
  // ===================================================================

  getCurrentPosition(): number {
    if (this.isDashStream && this.audioRenderer) {
      let audioPos = this.audioRenderer.getCurrentPositionMs();
      if (audioPos > 0) {
        return audioPos;
      }
    }
    return this.getVideoPosition();
  }

  getDuration(): number {
    try {
      return this.mIjkMediaPlayer.getDuration();
    } catch (_e) {
      return -1;
    }
  }

  // ===================================================================
  //  音画同步
  // ===================================================================

  toggleDanmaku(): void {
    // 「始终开启弹幕」只决定进入播放页时的初始状态：
    // 进页后用户仍然可以在本页手动关闭/打开，否则等于被设置锁死
    this.danmakuEnabled = !this.danmakuEnabled;
    if (!this.danmakuEnabled && this.alwaysDanmaku) {
      this.playerToast('已关闭弹幕（设置里仍是「始终开启」）');
    }
    if (this.danmakuEnabled) {
      this.danmakuIndex = 0;
      this.lastCheckedPosition = this.getCurrentPosition() / 1000;
      this.clearFixedDanmaku();
      try {
        this.barrageController.clearInScreen();
      } catch (_e) { /* ignore */
      }
      if (this.isPlaying) {
        this.startDanmakuTimer();
      }
    } else {
      this.stopDanmakuTimer();
      this.clearFixedDanmaku();
    }
  }

  /** 设置里切换「始终开启弹幕」：开启补开弹幕，关闭则自动关掉弹幕 */
  onAlwaysDanmakuChanged(): void {
    if (this.alwaysDanmaku) {
      if (this.danmakuEnabled) {
        return;
      }
      this.danmakuEnabled = true;
      this.danmakuIndex = 0;
      this.lastCheckedPosition = this.getCurrentPosition() / 1000;
      this.clearFixedDanmaku();
      try {
        this.barrageController.clearInScreen();
      } catch (_e) { /* ignore */
      }
      if (this.isPlaying) {
        this.startDanmakuTimer();
      }
      this.playerToast('已按设置开启弹幕');
    } else {
      if (!this.danmakuEnabled) {
        return;
      }
      this.danmakuEnabled = false;
      this.stopDanmakuTimer();
      this.clearFixedDanmaku();
      try {
        this.barrageController.clearInScreen();
      } catch (_e) { /* ignore */
      }
      this.playerToast('已按设置关闭弹幕');
    }
  }

  /**
   * 点击画面上的滚动弹幕：定位到这条弹幕出现的时间点。
   *
   * BarrageItem 上携带的是发送时间戳（sendTimestamp），不是视频内时间，
   * 所以按文本回查弹幕池，取离当前进度最近的那一条作为跳转目标。
   */
  private handleDanmakuTap(item: BarrageItem): void {
    const text: string = (item.text === undefined || item.text === null) ? '' : item.text.trim();
    if (text === '') {
      return;
    }
    const curSec: number = this.getCurrentPosition() / 1000;
    let bestTime: number = -1;
    let bestDiff: number = Number.MAX_VALUE;
    for (let i: number = 0; i < this.danmakuDataList.length; i++) {
      const d: DanmakuData = this.danmakuDataList[i];
      if (d.text !== text) {
        continue;
      }
      const diff: number = Math.abs(d.time - curSec);
      if (diff < bestDiff) {
        bestDiff = diff;
        bestTime = d.time;
      }
    }
    // 只认「正在屏幕上滚动」的那些：同一句话在别处出现得太远就不跳
    if (bestTime >= 0 && bestDiff <= 8) {
      if (bestDiff >= 1.5) {
        this.seekTo(bestTime * 1000 + 120);
      }
      this.playerToast('已定位到 ' + formatTime(bestTime * 1000) + ' 的这条弹幕');
      console.info('[VideoPlayerPage] 点击弹幕定位: ' + text + ' -> ' + bestTime);
      return;
    }
    this.playerToast('弹幕：' + text);
    console.info('[VideoPlayerPage] 点击弹幕: ' + text);
  }

  private playerToast(msg: string): void {
    try {
      this.getUIContext().getPromptAction().showToast({ message: msg, duration: 1200 });
    } catch (_e) { /* ignore */
    }
  }

  showControlsWithTimer(): void {
    // 交互不再触发上报：点屏幕、开面板都属于本地操作，
    // 历史记录只由 60s 定时器 + 暂停补发负责，避免网络差时每点一下都排队发请求
    this.showControls = true;
    this.clearControlsTimer();
    this.controlsTimerId = setTimeout(() => {
      this.showControls = false;
    }, 5000);
  }

  clearControlsTimer(): void {
    if (this.controlsTimerId !== undefined) {
      clearTimeout(this.controlsTimerId);
      this.controlsTimerId = undefined;
    }
  }

  hideControls(): void {
    this.showControls = false;
    this.clearControlsTimer();
  }

  // ===================================================================
  //  工具方法
  // ===================================================================

  openMoreSheet(): void {
    this.wasPlayingBeforeSheet = this.isPlaying;
    this.pause();
    this.currentProgress = this.getCurrentPosition();
    this.totalDuration = this.getDuration();
    this.showMoreSheet = true;
    this.clearMoreProgressTimer();
    this.moreProgressTimerId = setInterval(() => {
      if (!this.isSeeking) {
        this.currentProgress = this.getCurrentPosition();
      }
    }, 500);
    this.initMoreSheetState();
  }

  clearMoreProgressTimer(): void {
    if (this.moreProgressTimerId !== undefined) {
      clearInterval(this.moreProgressTimerId);
      this.moreProgressTimerId = undefined;
    }
  }

  // ===== 历史记录上报 =====

  onSingleTap(): void {
    if (this.showControls) {
      this.hideControls();
    } else {
      this.showControlsWithTimer();
    }
  }

  @Builder
  ControlsOverlay() {
    Column() {
      Row() {
        Button() {
          Text('←').fontSize(22).fontColor(Color.White)
        }
        .width(44)
        .height(44)
        .backgroundColor('rgba(0,0,0,0.45)')
        .borderRadius(22)
        .onClick(() => {
          this.clearControlsTimer();
          this.pageStack.pop();
        })

        Blank()
      }
      .width('100%')
      .padding({ left: 16, top: 56 })

      Blank()

      Row() {
        Button() {
          Column() {
            Text("∷")
              .fontSize(16)
              .fontWeight(FontWeight.Medium)
              .fontColor(Color.White)
            Text("更多")
              .fontSize(7)
              .fontColor(Color.White)
              .margin({ top: 8 })
          }
        }
        .width(56)
        .height(56)
        .backgroundColor('rgba(0,0,0,0.45)')
        .borderRadius(28)
        .onClick(() => {
          this.clearControlsTimer();
          this.openMoreSheet();
        })

        Blank()

        Button() {
          Column() {
            SymbolGlyph($r("sys.symbol.sort"))
              .fontSize(14)
              .fontWeight(FontWeight.Medium)
              .fontColor([this.danmakuEnabled ? '#FF69B4' : Color.White])
            Text(this.danmakuEnabled ? '弹幕开' : '弹幕关')
              .fontSize(7)
              .fontColor(this.danmakuEnabled ? '#FF69B4' : Color.White)
              .margin({ top: 8 })
          }
        }
        .width(56)
        .height(56)
        .backgroundColor(
          this.danmakuEnabled ? 'rgba(255,105,180,0.30)' : 'rgba(0,0,0,0.45)'
        )
        .borderRadius(28)
        .onClick(() => {
          this.toggleDanmaku();
        })
      }
      .width('100%')
      .padding({ left: 24, right: 24 })

      Blank()

      Row() {
        Blank()
        Button() {
          SymbolGlyph(
            this.isPlaying ? $r("sys.symbol.pause_round_triangle_fill") : $r("sys.symbol.play_circle_fill"))
            .fontSize(20).fontColor([Color.White])
        }
        .width(64)
        .height(64)
        .backgroundColor('rgba(0,0,0,0.45)')
        .borderRadius(32)
        .onClick(() => {
          this.togglePlayPause();
          this.clearControlsTimer();
          this.showControlsWithTimer();
        })
        Blank()
      }
      .width('100%')
      .padding({ bottom: 56 })
    }
    .width('100%')
    .height('100%')
    .backgroundColor('rgba(0,0,0,0.30)')
    .onClick(() => {
      this.hideControls();
    })
  }

  @Builder
  MoreSheet() {
    VideoPlayerMoreSheetContent({
      currentProgress: this.currentProgress,
      totalDuration: this.totalDuration,
      isSeekLoading: this.isSeekLoading,
      currentSpeed: this.currentSpeed,
      currentVolume: this.currentVolume,
      currentBrightness: this.currentBrightness,
      availableQualities: this.availableQualities,
      currentQn: this.qn,
      batteryLevel: this.batteryLevel,
      onSeekStart: (): void => {
        this.isSeeking = true;
      },
      onSeek: (value: number): void => {
        this.isSeeking = false;
        this.isSeekLoading = true;
        this.seekTo(value);
      },
      onSpeedChange: (speed: number): void => {
        this.currentSpeed = speed;
        this.setSpeed(speed);
      },
      onVolumeChange: (value: number): void => {
        this.currentVolume = value;
        try {
          let audioManager = harmoniousAudio.getAudioManager();
          audioManager.setVolume(
            harmoniousAudio.AudioVolumeType.MEDIA,
            Math.round(value * 15),
            (_err: Error) => {
            }
          );
        } catch (_e) { /* ignore */
        }
      },
      onBrightnessChange: (value: number): void => {
        this.currentBrightness = value;
        try {
          let uiContext = AppStorage.get<common.UIAbilityContext>('UiAbilityContext');
          if (uiContext) {
            window.getLastWindow(uiContext).then((win: window.Window) => {
              win.setWindowBrightness(value);
            });
          }
        } catch (_e) { /* ignore */
        }
      },
      onQualitySwitch: (qn: number): void => {
        this.switchQuality(qn);
      }
    })
  }

  private async fetchStream(qn: number): Promise<DashPlayUrlResult> {
    if (this.source === 'pgc') {
      return await getPgDashPlayUrl(this.epId, this.cid, qn);
    }
    return await getDashPlayUrl(this.videoCard!.bvid, this.cid, qn);
  }

  private async fetchPlayUrl(): Promise<void> {
    // 离线缓存：直接用沙箱里的文件，音画仍然是 ijk 双实例，逻辑与在线完全一致
    if (this.localVideoPath !== '') {
      this.videoUrl = this.localVideoPath;
      this.audioUrl = this.localAudioPath;
      this.isDashStream = this.localAudioPath !== '';
      let localQuality: VideoQuality = { name: '本地缓存', qn: this.qn };
      this.availableQualities = [localQuality];
      this.currentQnName = '本地缓存';
      if (this.isDashStream && this.audioUrl !== '') {
        this.startAudioRendering();
      }
      this.loadDanmaku();
      this.isLoading = false;
      return;
    }
    try {
      let result: DashPlayUrlResult = await this.fetchStream(this.qn);
      if (!result.videoUrl) {
        throw new Error('videoUrl 为空');
      }
      this.videoUrl = result.videoUrl;
      this.audioUrl = result.audioUrl;
      this.isDashStream = result.isDash;

      let qualities: VideoQuality[] = [];
      for (let i = 0; i < result.acceptDescription.length; i++) {
        qualities.push({
          name: result.acceptDescription[i],
          qn: result.acceptQuality[i] || 0
        });
      }
      this.availableQualities = qualities;
      this.currentQnName = '';
      for (let i = 0; i < qualities.length; i++) {
        if (qualities[i].qn === this.qn) {
          this.currentQnName = qualities[i].name;
          break;
        }
      }

      if (this.isDashStream && this.audioUrl) {
        this.startAudioRendering();
      }
      this.loadDanmaku();
      this.isLoading = false;
    } catch (e) {
      this.errorMsg = '获取播放地址失败: ' + (e instanceof Error ? e.message : String(e));
      this.isLoading = false;
    }
  }

  private async switchQuality(newQn: number): Promise<void> {
    if (newQn === this.qn) {
      return;
    }
    let posMs: number = this.getCurrentPosition();
    this.qn = newQn;
    for (let i = 0; i < this.availableQualities.length; i++) {
      if (this.availableQualities[i].qn === newQn) {
        this.currentQnName = this.availableQualities[i].name;
        break;
      }
    }
    this.resetPlayer();
    this.releaseAudio();
    this.stopDanmakuTimer();
    this.stopSyncTimer();
    this.isLoading = true;
    this.errorMsg = '';
    try {
      let result: DashPlayUrlResult = await this.fetchStream(this.qn);
      if (!result.videoUrl) {
        throw new Error('videoUrl 为空');
      }
      this.videoUrl = result.videoUrl;
      this.audioUrl = result.audioUrl;
      this.isDashStream = result.isDash;
      this.isLoading = false;
      if (this.isDashStream && this.audioUrl) {
        this.startAudioRendering();
      }
      if (this.mContext) {
        this.startPlay();
      }
      if (posMs > 0) {
        setTimeout(() => {
          this.seekTo(posMs);
        }, 1500);
      }
    } catch (e) {
      this.errorMsg = '切换清晰度失败: ' + (e instanceof Error ? e.message : String(e));
      this.isLoading = false;
    }
  }

  private async startAudioRendering(): Promise<void> {
    if (this.audioInitStarted) {
      return;
    }
    this.audioInitStarted = true;

    try {
      this.audioRenderer = new DashAudioRenderer();
      this.audioRenderer.onStateChange((state: AudioRenderState) => {
        if (state === AudioRenderState.PLAYING) {
          this.setStateText('音频已同步');
        }
      });

      this.setStateText('音频加载中...');
      await this.audioRenderer.init(this.audioUrl);

      // 先把音频对齐到画面当前位置，再决定是否起播。
      // 之前是一 prepare 完就 play，音频常比画面早跑几百毫秒，一开播就是不同步。
      let videoPosMs: number = this.getVideoPosition();
      if (videoPosMs > 300) {
        this.audioRenderer.seekTo(videoPosMs);
      }
      this.applySpeedToPlayers();
      if (this.isPlaying && this.hasPlaybackStarted) {
        this.audioRenderer.play();
      }

      this.startSyncTimer();
      this.setStateText('音频就绪');
    } catch (e) {
      console.error('[VideoPlayerPage] 音频初始化失败: ' + String(e));
      this.setStateText('音频不可用');
    }
  }

  private setStateText(content: string): void {
    this.stateText = content;
    setTimeout(() => {
      this.stateText = '';
    }, 3000);
  }

  private startSyncTimer(): void {
    this.stopSyncTimer();
    // 同倍率之后不需要高频校正，500ms 足够抓到起播错位和网络抖动
    this.syncTimerId = setInterval(() => this.syncAudioWithVideo(), 500);
  }

  // ===================================================================
  //  IJKPlayer 播放初始化
  // ===================================================================

  private stopSyncTimer(): void {
    if (this.syncTimerId !== undefined) {
      clearInterval(this.syncTimerId);
      this.syncTimerId = undefined;
    }
  }

  // ===================================================================
  //  UI 控制按钮
  // ===================================================================

  private handleBufferingStart(): void {
    this.isBuffering = true;
    this.bufferStartPosMs = this.getVideoPosition();
    this.startBufferWatchdog();
    this.barrageController.pause();
    // 网络抖动时 701/702 会成对高频出现，遮罩延迟 500ms 才出现，
    // 短抖动只当没发生，观感上就不再「一直在加载」
    this.clearBufferOverlayTimer();
    this.bufferOverlayTimerId = setTimeout(() => {
      this.bufferOverlayTimerId = undefined;
      if (this.isBuffering) {
        this.showBufferOverlay = true;
      }
    }, 500);
    if (this.isDashStream && this.audioRenderer) {
      let audioState: AudioRenderState = this.audioRenderer.getState();
      if (audioState === AudioRenderState.PLAYING) {
        this.audioRenderer.pause();
      }
    }
  }

  private handleBufferingEnd(): void {
    this.clearBufferWatchdog();
    this.clearBufferOverlayTimer();
    this.showBufferOverlay = false;
    this.isBuffering = false;
    if (this.danmakuEnabled && this.isPlaying) {
      this.barrageController.start();
    }
    if (this.isDashStream && this.audioRenderer && this.isPlaying) {
      let audioState: AudioRenderState = this.audioRenderer.getState();
      if (audioState === AudioRenderState.PAUSED) {
        let videoPosMs: number = this.getVideoPosition();
        if (videoPosMs > 0) {
          this.audioRenderer.seekTo(videoPosMs);
          setTimeout(() => {
            if (this.isPlaying && !this.isBuffering && this.audioRenderer) {
              this.audioRenderer.setSpeed(this.currentSpeed);
              this.audioRenderer.play();
            }
          }, 200);
        } else {
          this.audioRenderer.setSpeed(this.currentSpeed);
          this.audioRenderer.play();
        }
      }
    }
    // 缓冲恢复后 ijk 会回到 1.0x，这里统一再下发一次
    if (this.isPlaying) {
      this.applySpeedToPlayers();
    }
  }

  /**
   * 缓冲看门狗：ijk 的 702（缓冲结束）在网络抖动/拖动后会偶发丢失，
   * 一旦丢失 isBuffering 会一直为 true，「加载中」遮罩就一直挂在画面上。
   * 这里用视频时间轴做兜底：只要画面位置还在往前走，就说明早就恢复了。
   */
  private startBufferWatchdog(): void {
    this.clearBufferWatchdog();
    this.bufferWatchdogId = setTimeout(() => {
      this.bufferWatchdogId = undefined;
      if (!this.isBuffering || this.isSeeking) {
        return;
      }
      if (!this.isPlaying) {
        return;
      }
      let pos: number = this.getVideoPosition();
      if (pos > this.bufferStartPosMs + 300) {
        console.info('[VideoPlayer] 702 丢失，看门狗收掉缓冲遮罩 pos=' + pos);
        this.handleBufferingEnd();
        return;
      }
      // 位置确实没动，判定是真缓冲，保留遮罩（但再给一次复查机会）
      this.bufferStartPosMs = pos;
      this.startBufferWatchdog();
    }, 8000);
  }

  private clearBufferWatchdog(): void {
    if (this.bufferWatchdogId !== undefined) {
      clearTimeout(this.bufferWatchdogId);
      this.bufferWatchdogId = undefined;
    }
  }

  private clearBufferOverlayTimer(): void {
    if (this.bufferOverlayTimerId !== undefined) {
      clearTimeout(this.bufferOverlayTimerId);
      this.bufferOverlayTimerId = undefined;
    }
  }

  private syncAudioWithVideo(): void {
    if (!this.audioRenderer) {
      return;
    }
    let audioState: AudioRenderState = this.audioRenderer.getState();
    if (audioState === AudioRenderState.ERROR || audioState === AudioRenderState.RELEASED) {
      return;
    }
    if (this.isBuffering) {
      return;
    }

    try {
      let videoPosMs: number = this.getVideoPosition();

      if (this.isPlaying && audioState === AudioRenderState.PAUSED) {
        // 音频起播前先下发当前倍速，避免从 1.0x 起播后又被画面甩开
        this.audioRenderer.setSpeed(this.currentSpeed);
        this.audioRenderer.play();
      } else if (!this.isPlaying && audioState === AudioRenderState.PLAYING) {
        this.audioRenderer.pause();
      }

      if (this.isPlaying && videoPosMs >= 0) {
        let elapsedSinceSeek: number = Date.now() - this.lastAudioSeekMs;
        // 两边倍率已经一致，只需要处理起播错位、seek 后错位和网络抖动
        if (elapsedSinceSeek > 800) {
          this.audioRenderer.syncPosition(videoPosMs);
        }
      }
    } catch (_e) { /* ignore */
    }
  }

  private onAudioSeek(): void {
    this.lastAudioSeekMs = Date.now();
  }

  /**
   * 执行单次进度上报（非异步，HTTP 请求做 fire-and-forget）
   *
   * @param force 忽略节流间隔（例如暂停时补一次），但仍受「永不记录历史记录」开关约束
   */
  private startReportTimer(): void {
    this.stopReportTimer();
    // 开了「永不记录历史记录」就一个定时器都不挂
    if (this.neverRecordHistory || AppStorage.get<boolean>('neverRecordHistory') === true) {
      return;
    }
    // 60s 一跳，和节流间隔一致；开关打开时下面的 doReportProgress 会直接返回
    this.reportTimerId = setInterval(() => this.doReportProgress(), this.REPORT_MIN_INTERVAL_MS);
  }

  /** 设置页切换「永不记录历史记录」：正在播放时立刻生效 */
  private onNeverRecordChanged(): void {
    this.reportInFlight = false;
    if (this.neverRecordHistory) {
      this.stopReportTimer();
      this.playerToast('已停止记录历史记录');
    } else {
      this.startReportTimer();
      this.playerToast('已恢复记录历史记录');
    }
  }

  private stopReportTimer(): void {
    if (this.reportTimerId !== undefined) {
      clearInterval(this.reportTimerId);
      this.reportTimerId = undefined;
    }
  }

  private doReportProgress(force?: boolean): void {
    if (!this.isPlaying || this.isBuffering || this.isSeeking) {
      return;
    }
    // 设置里开了「永不记录历史记录」：一个请求都不发
    if (AppStorage.get<boolean>('neverRecordHistory') === true) {
      return;
    }
    let vCard = this.videoCard;
    let cid: number = this.cid;
    if (this.source === 'pgc' || !vCard || vCard.aid <= 0 || cid <= 0) {
      return;
    }
    let now: number = Date.now();
    // 节流：网络差的时候频繁上报会跟播放流抢带宽，反而更容易卡
    if (!force && now - this.lastReportAt < this.REPORT_MIN_INTERVAL_MS) {
      return;
    }
    if (this.reportInFlight) {
      return;
    }
    let progressMs: number = this.getVideoPosition();
    if (progressMs <= 0) {
      return;
    }
    let progressSec: number = Math.floor(progressMs / 1000);
    this.lastReportAt = now;
    this.reportInFlight = true;

    // fire-and-forget: 用 .then 避免 async/await 在组件销毁后访问 this 导致 SIGSEGV
    // 结果不再弹提示（成功/失败都只打日志），避免每看一会儿就闪一句「记录历史记录」
    reportWatchProgress(vCard.aid, cid, progressSec).then((result) => {
      this.reportInFlight = false;
      if (!result.success && result.code !== -101) {
        console.warn('[VideoPlayer] 历史记录上报失败: ' + result.message);
      }
    }).catch((e: Error) => {
      this.reportInFlight = false;
      console.warn('[VideoPlayer] 历史记录上报异常: ' + e.message);
    });
  }

  private async loadDanmaku(): Promise<void> {
    try {
      let all: Array<DanmakuData> = await getDanmakuItems(this.cid);
      if (all.length > 3000) {
        // 滚动弹幕过密时抽样，但顶部/底部固定弹幕必须保留
        let step: number = Math.floor(all.length / 3000);
        if (step < 1) {
          step = 1;
        }
        let sampled: Array<DanmakuData> = [];
        for (let i: number = 0; i < all.length; i += step) {
          sampled.push(all[i]);
        }
        for (let i: number = 0; i < all.length; i++) {
          let d: DanmakuData = all[i];
          if (d.type === 4 || d.type === 5) {
            sampled.push(d);
          }
        }
        sampled.sort((a: DanmakuData, b: DanmakuData) => a.time - b.time);
        this.danmakuDataList = sampled;
      } else {
        this.danmakuDataList = all;
      }
      this.danmakuIndex = 0;
    } catch (_e) {
      this.danmakuDataList = [];
    }
  }

  private startDanmakuTimer(): void {
    this.stopDanmakuTimer();
    this.danmakuIndex = 0;
    this.lastCheckedPosition = 0;
    this.clearFixedDanmaku();
    // 200ms 一档，配合下面的追赶式补发，避免弹幕比画面慢半拍
    this.danmakuTimer = setInterval(() => this.syncDanmaku(), 200);
  }

  private stopDanmakuTimer(): void {
    if (this.danmakuTimer !== undefined) {
      clearInterval(this.danmakuTimer);
      this.danmakuTimer = undefined;
    }
  }

  /** 清空顶部 / 底部固定弹幕 */
  private clearFixedDanmaku(): void {
    if (this.topDanmakuList.length > 0) {
      this.topDanmakuList = [];
    }
    if (this.bottomDanmakuList.length > 0) {
      this.bottomDanmakuList = [];
    }
  }

  /** 把一条弹幕放进顶部或底部的固定槽（时间轴以视频位置为基准） */
  private pushFixedDanmaku(text: string, top: boolean, posMs: number): void {
    const time: number = this.FIXED_DANMAKU_BASE_MS + Math.min(text.length, 20) * 60;
    this.fixedDanmakuSeq++;
    const item: FixedDanmaku = { key: this.fixedDanmakuSeq, text: text, expireAt: posMs + time };
    if (top) {
      const next: Array<FixedDanmaku> = this.topDanmakuList.slice();
      next.push(item);
      // 顶部最多同屏 3 条，超出淘汰最早的
      while (next.length > 3) {
        next.shift();
      }
      this.topDanmakuList = next;
    } else {
      const nextB: Array<FixedDanmaku> = this.bottomDanmakuList.slice();
      nextB.push(item);
      while (nextB.length > 2) {
        nextB.shift();
      }
      this.bottomDanmakuList = nextB;
    }
  }

  /** 移除已经到时间的固定弹幕（posMs 为当前视频位置，暂停时不调用） */
  private pruneFixedDanmaku(posMs: number): void {
    if (this.topDanmakuList.length > 0) {
      const keptTop: Array<FixedDanmaku> = this.topDanmakuList.filter((d: FixedDanmaku) => d.expireAt > posMs);
      if (keptTop.length !== this.topDanmakuList.length) {
        this.topDanmakuList = keptTop;
      }
    }
    if (this.bottomDanmakuList.length > 0) {
      const keptBottom: Array<FixedDanmaku> =
        this.bottomDanmakuList.filter((d: FixedDanmaku) => d.expireAt > posMs);
      if (keptBottom.length !== this.bottomDanmakuList.length) {
        this.bottomDanmakuList = keptBottom;
      }
    }
  }

  /** 把弹幕索引对齐到指定播放位置（拖动进度后调用） */
  private alignDanmakuToPosition(posMs: number): void {
    this.clearFixedDanmaku();
    try {
      this.barrageController.clearInScreen();
    } catch (_e) { /* ignore */ }
    if (posMs <= 0 || this.danmakuDataList.length === 0) {
      return;
    }
    const targetSec: number = posMs / 1000;
    let low: number = 0;
    let high: number = this.danmakuDataList.length - 1;
    let found: number = this.danmakuDataList.length;
    while (low <= high) {
      const mid: number = Math.floor((low + high) / 2);
      if (this.danmakuDataList[mid].time >= targetSec) {
        found = mid;
        high = mid - 1;
      } else {
        low = mid + 1;
      }
    }
    this.danmakuIndex = found;
    this.lastCheckedPosition = targetSec;
  }

  private syncDanmaku(): void {
    if (!this.danmakuEnabled || this.danmakuDataList.length === 0) {
      return;
    }
    // 暂停 / 拖动进度时既不清理固定弹幕也不补发：
    // 固定弹幕的过期时刻挂在视频时间轴上，暂停期间会原样停在画面上
    if (!this.isPlaying || this.isSeeking) {
      return;
    }
    try {
      const curMs: number = this.getCurrentPosition();
      if (curMs <= 0) {
        return;
      }
      const curSec: number = curMs / 1000;
      this.pruneFixedDanmaku(curMs);
      if (curSec < this.lastCheckedPosition) {
        // 回退（重播/回拖），重新对齐
        this.danmakuIndex = 0;
        this.clearFixedDanmaku();
        this.barrageController.clearInScreen();
      }
      this.lastCheckedPosition = curSec;
      let added: number = 0;
      const maxPerSync: number = 12;
      while (this.danmakuIndex < this.danmakuDataList.length && added < maxPerSync) {
        const data: DanmakuData = this.danmakuDataList[this.danmakuIndex];
        if (data.time > curSec + 0.2) {
          break;
        }
        this.danmakuIndex++;
        // 已经落后画面太多的弹幕不再补发，直接丢掉，避免越滚越慢
        if (data.time < curSec - this.DANMAKU_MAX_LAG_SEC) {
          continue;
        }
        if (data.type === 5) {
          this.pushFixedDanmaku(data.text, true, curMs);
        } else if (data.type === 4) {
          this.pushFixedDanmaku(data.text, false, curMs);
        } else {
          this.barrageController.addBarrage(createBarrageItem(data));
        }
        added++;
      }
    } catch (_e) { /* ignore */
    }
  }

  private startPlay(): void {
    if (!this.videoUrl || !this.mContext) {
      this.errorMsg = '播放器初始化失败';
      return;
    }

    try {
      this.mIjkMediaPlayer.setDebug(true);
      this.mIjkMediaPlayer.setContext(this.mContext, this.XCOMPONENT_ID);
      this.mIjkMediaPlayer.native_setup();

      applyDefaultPlayerOptions(this.mIjkMediaPlayer);

      this.mIjkMediaPlayer.setOnPreparedListener({
        onPrepared: () => {
          this.isBuffering = false;
          this.isReconnecting = false;
          this.hasPlaybackStarted = true;
          this.scheduleRetryReset();
          this.totalDuration = this.getDuration();
          if (this.savedPositionOnError > 0) {
            let pos: number = this.savedPositionOnError;
            this.savedPositionOnError = 0;
            this.resume(pos);
            if (this.isDashStream && this.audioUrl) {
              this.releaseAudio();
              this.audioInitStarted = false;
              this.startAudioRendering();
            }
          } else {
            this.resume();
          }
          this.barrageReady = true;
          this.startDanmakuTimer();
          this.startReportTimer();
        }
      } as OnPreparedListener);

      this.mIjkMediaPlayer.setOnErrorListener({
        onError: (what: number, extra: number) => {
          if (this.hasPlaybackStarted && this.retryCount < this.MAX_RETRY) {
            this.savedPositionOnError = this.getVideoPosition();
            this.retryCount++;
            this.isReconnecting = true;
            this.isBuffering = false;
            this.isPlaying = false;
            this.stopDanmakuTimer();
            this.clearRetryReset();
            this.releasePlayer();
            this.releaseAudio();
            let delay: number = 1500 + this.retryCount * 1000;
            setTimeout(() => {
              if (this.mContext !== undefined) {
                this.retryPlayWithFreshStream();
              }
            }, delay);
          } else {
            try {
              let pos: number = this.getVideoPosition();
              if (pos > 0) {
                this.savedPositionOnError = pos;
              }
            } catch (_e) { /* ignore */
            }
            this.errorMsg = '播放失败 (' + what + ',' + extra + ')';
            this.isPlaying = false;
            this.isReconnecting = false;
            this.stopDanmakuTimer();
            this.clearRetryReset();
            this.releaseAudio();
          }
        }
      } as OnErrorListener);

      this.mIjkMediaPlayer.setOnCompletionListener({
        onCompletion: () => {
          this.isPlaying = false;
          this.stopDanmakuTimer();
          this.pause();
        }
      } as OnCompletionListener);

      this.mIjkMediaPlayer.setOnVideoSizeChangedListener({
        onVideoSizeChanged: (width: number, height: number) => {
          if (width > 0 && height > 0) {
            this.videoWidth = width;
            this.videoHeight = height;
            this.calcBaseSize();
            this.calcBoundary();
          }
        }
      } as OnVideoSizeChangedListener);

      this.mIjkMediaPlayer.setOnSeekCompleteListener({
        onSeekComplete: () => {
          this.isSeekLoading = false;
          this.onAudioSeek();
          let pos = this.getVideoPosition();
          if (pos > 0 && this.isDashStream && this.audioRenderer) {
            this.audioRenderer.syncPosition(pos);
          }
          // seek 之后 ijk 与音频都会回落到 1.0x
          this.applySpeedToPlayers();
          // 拖动后立刻把弹幕索引重新对齐到当前位置，避免从旧位置逐条追赶
          this.alignDanmakuToPosition(pos);
        }
      } as OnSeekCompleteListener);

      this.mIjkMediaPlayer.setOnBufferingUpdateListener({
        onBufferingUpdate: (_percent: number) => {
        }
      } as OnBufferingUpdateListener);

      this.mIjkMediaPlayer.setOnInfoListener({
        onInfo: (what: number, _extra: number) => {
          if (what === 701) {
            this.handleBufferingStart();
          } else if (what === 702) {
            this.handleBufferingEnd();
          }
        }
      } as OnInfoListener);

      this.mIjkMediaPlayer.setMessageListener(); //不加这行就会SIGSEGV！！！！别问我怎么知道的，Debug了一整天😇

      setupPlayerHeaders(this.mIjkMediaPlayer);
      this.mIjkMediaPlayer.setDataSource(this.videoUrl);

      this.isBuffering = true;
      this.mIjkMediaPlayer.prepareAsync();
    } catch (e) {
      this.errorMsg = '播放器初始化失败';
    }
  }

  // ===================================================================
  //  清理
  // ===================================================================

  private initMoreSheetState(): void {
    // 电池
    try {
      this.batteryLevel = batteryInfo.batterySOC;
    } catch (_e) {
      this.batteryLevel = -1;
    }
    // 亮度
    try {
      let uiContext = AppStorage.get<common.UIAbilityContext>('UiAbilityContext');
      if (uiContext) {
        window.getLastWindow(uiContext).then((win: window.Window) => {
          let val: number = win.getWindowProperties().brightness;
          if (val >= 0) {
            this.currentBrightness = val;
          }
        });
      }
    } catch (_e) {
      this.currentBrightness = 0.5;
    }
    // 音量
    try {
      let audioManager = harmoniousAudio.getAudioManager();
      audioManager.getVolume(harmoniousAudio.AudioVolumeType.MEDIA, (_err: Error, vol: number) => {
        this.currentVolume = vol / 15;
      });
    } catch (_e) {
      this.currentVolume = 0.8;
    }
  }

  // ===================================================================
  //  手势
  // ===================================================================

  private releaseAudio(): void {
    this.stopSyncTimer();
    this.audioRenderer?.release();
    this.audioRenderer = null;
    this.audioInitStarted = false;
  }

  private releasePlayer(): void {
    try {
      this.mIjkMediaPlayer?.stop();
      this.mIjkMediaPlayer?.release();
    } catch (_e) { /* ignore */
    }
  }

  private retryPlay(): void {
    this.resetPlayer();
    this.startPlay();
  }

  /**
   * 重连前刷新一次播放地址再重开。
   * B 站播放地址带有效期（deadline），CDN 节点也会抖动；沿用出错那次的旧地址重连
   * 大多仍然失败，表现就是一直卡在「正在重连」。这里先取一条新地址再重开。
   */
  private async retryPlayWithFreshStream(): Promise<void> {
    if (this.mContext === undefined) {
      return;
    }
    try {
      let result: DashPlayUrlResult = await this.fetchStream(this.qn);
      if (result.videoUrl) {
        this.videoUrl = result.videoUrl;
        this.audioUrl = result.audioUrl;
        this.isDashStream = result.isDash;
      }
    } catch (e) {
      console.warn('[Player] 重连时刷新播放地址失败，沿用旧地址: ' + String(e));
    }
    if (this.mContext === undefined) {
      return;
    }
    this.retryPlay();
  }

  /** 稳定播放 30s 后才清零重连计数，网络持续抖动时不会无限重连 */
  private scheduleRetryReset(): void {
    this.clearRetryReset();
    this.stableTimerId = setTimeout(() => {
      this.stableTimerId = undefined;
      this.retryCount = 0;
    }, 30000);
  }

  private clearRetryReset(): void {
    if (this.stableTimerId !== undefined) {
      clearTimeout(this.stableTimerId);
      this.stableTimerId = undefined;
    }
  }

  /** 重连次数用尽后的手动重试：重新取地址、重建播放器，并接着上次的进度播 */
  private async manualRetry(): Promise<void> {
    if (this.isLoading) {
      return;
    }
    this.retryCount = 0;
    this.errorMsg = '';
    this.isLoading = true;
    try {
      await this.fetchPlayUrl();
    } catch (e) {
      this.errorMsg = '重试失败: ' + String(e);
      this.isLoading = false;
    }
  }

  private resetPlayer(): void {
    this.releasePlayer();
    this.mIjkMediaPlayer = IjkMediaPlayer.getInstance();
  }

  private calcBaseSize(): void {
    if (this.containerWidth <= 0 || this.containerHeight <= 0) {
      return;
    }
    let videoRatio: number = this.videoWidth / this.videoHeight;
    let containerRatio: number = this.containerWidth / this.containerHeight;
    if (videoRatio > containerRatio) {
      this.baseWidth = this.containerWidth;
      this.baseHeight = this.containerWidth / videoRatio;
    } else {
      this.baseHeight = this.containerHeight;
      this.baseWidth = this.containerHeight * videoRatio;
    }
  }

  private calcBoundary(): void {
    let scaledW: number = this.baseWidth * this.curScale;
    let scaledH: number = this.baseHeight * this.curScale;
    this.maxOffsetX = scaledW > this.containerWidth ? (scaledW - this.containerWidth) / 2 : 0;
    this.minOffsetX = -this.maxOffsetX;
    this.maxOffsetY = scaledH > this.containerHeight ? (scaledH - this.containerHeight) / 2 : 0;
    this.minOffsetY = -this.maxOffsetY;
    this.updateVideoEdges();
  }

  /**
   * 重新计算「画面可见矩形」和上下黑边的位置。
   *
   * 画面始终居中并按 curScale 缩放、curOffset 平移，所以上下黑边的高度会随
   * 视频宽高比、缩放、拖动变化。固定弹幕（顶部/底部）只允许落在这两条黑边里，
   * 滚动弹幕则只允许在画面可见矩形内滚动，两者天然不会叠在一起。
   */
  private updateVideoEdges(): void {
    if (this.containerWidth <= 0 || this.containerHeight <= 0
      || this.baseWidth <= 0 || this.baseHeight <= 0) {
      return;
    }
    let scaledW: number = this.baseWidth * this.curScale;
    let scaledH: number = this.baseHeight * this.curScale;
    let rawLeft: number = (this.containerWidth - scaledW) / 2 + this.curOffsetX;
    let rawTop: number = (this.containerHeight - scaledH) / 2 + this.curOffsetY;
    let leftVis: number = Math.max(0, rawLeft);
    let topVis: number = Math.max(0, rawTop);
    let rightVis: number = Math.min(this.containerWidth, rawLeft + scaledW);
    let bottomVis: number = Math.min(this.containerHeight, rawTop + scaledH);
    this.videoTopEdge = topVis;
    this.videoBottomEdge = bottomVis;
    this.barrageLeft = leftVis;
    this.barrageTop = topVis;
    this.barrageAreaWidth = Math.max(0, rightVis - leftVis);
    this.barrageAreaHeight = Math.max(0, bottomVis - topVis);
  }

  /** 上方黑边高度 */
  private topBandHeight(): number {
    return Math.max(0, this.videoTopEdge);
  }

  /** 下方黑边高度 */
  private bottomBandHeight(): number {
    return Math.max(0, this.containerHeight - this.videoBottomEdge);
  }

  /** 顶部固定弹幕的 y：有黑边就贴黑边下沿（紧贴画面），没黑边就贴画面内侧 */
  private topDanmakuOffsetY(): number {
    if (this.topBandHeight() >= this.FIXED_DANMAKU_LINE) {
      return 0;
    }
    return this.videoTopEdge + 2;
  }

  /** 顶部固定弹幕容器高度 */
  private topDanmakuAreaHeight(): number {
    const band: number = this.topBandHeight();
    return band >= this.FIXED_DANMAKU_LINE ? band : this.FIXED_DANMAKU_LINE;
  }

  /** 底部固定弹幕的 y */
  private bottomDanmakuOffsetY(): number {
    const band: number = this.bottomBandHeight();
    if (band >= this.FIXED_DANMAKU_LINE) {
      return this.videoBottomEdge;
    }
    return Math.max(0, this.videoBottomEdge - this.FIXED_DANMAKU_LINE - 2);
  }

  /** 底部固定弹幕容器高度 */
  private bottomDanmakuAreaHeight(): number {
    const band: number = this.bottomBandHeight();
    return band >= this.FIXED_DANMAKU_LINE ? band : this.FIXED_DANMAKU_LINE;
  }

  /** 黑边里最多能并排几行固定弹幕 */
  private fixedDanmakuMaxLines(band: number): number {
    if (band < this.FIXED_DANMAKU_LINE) {
      return 1;
    }
    return Math.max(1, Math.floor(band / (this.FIXED_DANMAKU_LINE + 2)));
  }

  /** 真正参与显示的顶部弹幕：超出黑边容量的只保留最新的几条 */
  private visibleTopDanmaku(): Array<FixedDanmaku> {
    const max: number = this.fixedDanmakuMaxLines(this.topBandHeight());
    if (this.topDanmakuList.length <= max) {
      return this.topDanmakuList;
    }
    return this.topDanmakuList.slice(this.topDanmakuList.length - max);
  }

  /** 真正参与显示的底部弹幕 */
  private visibleBottomDanmaku(): Array<FixedDanmaku> {
    const max: number = this.fixedDanmakuMaxLines(this.bottomBandHeight());
    if (this.bottomDanmakuList.length <= max) {
      return this.bottomDanmakuList;
    }
    return this.bottomDanmakuList.slice(this.bottomDanmakuList.length - max);
  }

  /** 滚动弹幕层宽度（未测量时铺满，避免首帧 0 尺寸导致画布不初始化） */
  private barrageWidthValue(): string {
    if (this.barrageAreaWidth <= 0) {
      return '100%';
    }
    return this.barrageAreaWidth.toString() + 'vp';
  }

  private barrageHeightValue(): string {
    if (this.barrageAreaHeight <= 0) {
      return '100%';
    }
    return this.barrageAreaHeight.toString() + 'vp';
  }

  private restrictBoundary(): void {
    this.calcBoundary();
    this.curOffsetX = Math.max(this.minOffsetX, Math.min(this.maxOffsetX, this.curOffsetX));
    this.curOffsetY = Math.max(this.minOffsetY, Math.min(this.maxOffsetY, this.curOffsetY));
  }

  private onPinchStart(): void {
    this.saveScale = this.curScale;
  }

  private onPinchUpdate(event: GestureEvent): void {
    this.curScale = Math.max(this.MIN_SCALE, Math.min(this.MAX_SCALE, this.saveScale * event.scale));
  }

  private onPinchEnd(): void {
    // 缩放结束后黑边位置会变，重新算一次固定弹幕的落脚区域
    this.restrictBoundary();
    this.updateVideoEdges();
  }

  private onDigitalCrownAction(event: CrownEvent): void {
    let delta: number = event.degree * 0.005;
    let newScale: number = Math.max(this.MIN_SCALE, Math.min(this.MAX_SCALE, this.curScale + delta));
    if (newScale === this.curScale) {
      return;
    }
    this.curScale = newScale;
    this.restrictBoundary();
    try {
      vibrator.startVibration({
        type: 'time',
        duration: 15
      }, {
        id: 0,
        usage: 'touch'
      });
    } catch (_e) { /* ignore */
    }
  }

  private onPanStart(): void {
    this.saveOffsetX = this.curOffsetX;
    this.saveOffsetY = this.curOffsetY;
  }

  private onPanUpdate(event: GestureEvent): void {
    this.curOffsetX = this.saveOffsetX + event.offsetX;
    this.curOffsetY = this.saveOffsetY + event.offsetY;
  }

  private onPanEnd(): void {
    this.restrictBoundary();
  }

  private onDoubleTap(): void {
    if (this.curScale > 1.1) {
      // 缩放状态 → 回到原大小
      this.curScale = 1.0;
      this.curOffsetX = 0;
      this.curOffsetY = 0;
      this.calcBoundary();
      this.updateVideoEdges();
    } else {
      // 未缩放状态 → 暂停/继续
      this.togglePlayPause();
    }
  }

  // ===================================================================
  //  更多面板（半模态）
  // ===================================================================

  private onLongPressStart(): void {
    this.setStateText("3.0x");
    this.speedBeforeLongPress = this.currentSpeed;
    this.setSpeed(3.0);
  }

  private onLongPressEnd(): void {
    this.setSpeed(this.speedBeforeLongPress);
  }

}
