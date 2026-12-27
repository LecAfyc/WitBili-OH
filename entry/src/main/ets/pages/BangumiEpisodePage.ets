/**
 * 番剧单集详情页
 *
 * 以前在剧集列表点一下就直接进播放器，用户没法挑清晰度、也没入口去缓存。
 * 现在单集先落到这里（形态对齐普通视频的详情页）：
 *   封面 + 单集标题 + 番剧信息 + 简介 + 清晰度 + 选集 + 「播放 / 缓存」
 * 只有点「播放」才真正跳播放器；点「缓存」把这集存到应用沙箱，断网也能看。
 */

import { VideoCard } from '../model/ContentCard';
import { BangumiEpisode, BangumiSeason, VipStatus, AccessDecision } from '../model/Bangumi';
import { getSeasonDetail, getCurrentVipStatus, evaluateEpisodeAccess } from '../api/BangumiApi';
import { getPgDashPlayUrl, DashPlayUrlResult } from '../api/VideoStreamApi';
import { getPreferredQn, formatTime } from '../utils/VideoPlayerUtils';
import { offlineCache, CacheEntry, CacheProgress } from '../utils/OfflineCache';
import { bgImageByKey, BG_DEFAULT_KEY, fgOnBg, fgSubOnBg } from '../utils/BgUtil';
import { common } from '@kit.AbilityKit';

/** 清晰度选项（服务端不支持时会自动降级，播放页以服务端返回为准） */
class QnOption {
  name: string = '';
  qn: number = 0;

  constructor(name: string, qn: number) {
    this.name = name;
    this.qn = qn;
  }
}

@Component
export struct BangumiEpisodePage {
  @StorageProp('customBgKey') customBgKey: string = BG_DEFAULT_KEY;
  @Consume('pageStack') pageStack: NavPathStack;
  @State seasonId: number = 0;
  @State epIndex: number = 0;
  @State season: BangumiSeason | null = null;
  @State ep: BangumiEpisode | null = null;
  @State vip: VipStatus = { isLogin: false, vipStatus: 0, vipType: 0, isVip: false };
  @State isLoading: boolean = true;
  @State errorMessage: string = '';
  @State qn: number = 64;
  @State cacheState: string = 'idle';
  @State cachePercent: number = 0;
  @State cacheMessage: string = '';
  private cacheKey: string = '';
  private progressTimer: number | undefined = undefined;
  private readonly QN_LIST: QnOption[] = [
    new QnOption('1080P', 80),
    new QnOption('720P', 64),
    new QnOption('480P', 32)
  ];

  aboutToDisappear(): void {
    this.stopProgressTimer();
  }

  private stopProgressTimer(): void {
    if (this.progressTimer !== undefined) {
      clearInterval(this.progressTimer);
      this.progressTimer = undefined;
    }
  }

  private async loadDetail(): Promise<void> {
    if (this.seasonId <= 0) {
      this.errorMessage = '番剧参数缺失';
      this.isLoading = false;
      return;
    }
    this.isLoading = true;
    this.errorMessage = '';
    try {
      let detail: BangumiSeason = await getSeasonDetail(this.seasonId);
      this.season = detail;
      this.pickEpisode(detail);
      try {
        this.vip = await getCurrentVipStatus();
      } catch (_e) {
        this.vip = { isLogin: false, vipStatus: 0, vipType: 0, isVip: false };
      }
      this.refreshCacheState();
    } catch (e) {
      console.error('[BangumiEpisode] 加载失败: ' + String(e));
      this.errorMessage = e instanceof Error ? e.message : '网络错误';
    } finally {
      this.isLoading = false;
    }
  }

  private pickEpisode(detail: BangumiSeason): void {
    if (detail.episodes.length === 0) {
      this.ep = null;
      return;
    }
    let idx: number = this.epIndex;
    if (idx < 0 || idx >= detail.episodes.length) {
      idx = 0;
    }
    this.ep = detail.episodes[idx];
    this.epIndex = idx;
    this.cacheKey = this.buildCacheKey(this.ep, this.qn);
  }

  private buildCacheKey(ep: BangumiEpisode, qn: number): string {
    return 'pgc_' + ep.epId.toString() + '_' + ep.cid.toString() + '_' + qn.toString();
  }

  private episodeTitle(ep: BangumiEpisode): string {
    if (ep.showTitle !== '') {
      return ep.showTitle;
    }
    if (ep.longTitle !== '') {
      return ep.longTitle;
    }
    return '第' + ep.title + '话';
  }

  private currentQnName(): string {
    for (let i: number = 0; i < this.QN_LIST.length; i++) {
      if (this.QN_LIST[i].qn === this.qn) {
        return this.QN_LIST[i].name;
      }
    }
    return this.qn.toString() + 'P';
  }

  private refreshCacheState(): void {
    if (this.ep === null) {
      return;
    }
    this.cacheKey = this.buildCacheKey(this.ep, this.qn);
    let exist: CacheEntry | null = offlineCache.find(this.cacheKey);
    if (exist !== null) {
      this.cacheState = 'done';
      this.cachePercent = 100;
      this.cacheMessage = '已缓存 ' + this.formatSize(exist.sizeBytes);
      return;
    }
    let p: CacheProgress = offlineCache.progressOf(this.cacheKey);
    this.cacheState = p.state;
    this.cacheMessage = p.message;
    if (p.state === 'downloading') {
      this.cachePercent = p.totalBytes > 0 ? Math.floor(p.receivedBytes * 100 / p.totalBytes) : 0;
      this.startProgressTimer();
    } else {
      this.cachePercent = 0;
    }
  }

  private startProgressTimer(): void {
    this.stopProgressTimer();
    this.progressTimer = setInterval(() => {
      if (this.ep === null) {
        return;
      }
      let p: CacheProgress = offlineCache.progressOf(this.cacheKey);
      this.cacheState = p.state;
      this.cacheMessage = p.message;
      if (p.totalBytes > 0) {
        this.cachePercent = Math.floor(p.receivedBytes * 100 / p.totalBytes);
      }
      if (p.state !== 'downloading') {
        this.stopProgressTimer();
        this.refreshCacheState();
      }
    }, 800);
  }

  private formatSize(bytes: number): string {
    if (bytes <= 0) {
      return '0MB';
    }
    let mb: number = bytes / 1024 / 1024;
    if (mb >= 1024) {
      return (mb / 1024).toFixed(2) + 'GB';
    }
    return mb.toFixed(1) + 'MB';
  }

  private onPlay(): void {
    if (this.ep === null || this.season === null) {
      return;
    }
    let decision: AccessDecision = evaluateEpisodeAccess(this.ep, this.vip);
    if (!decision.allowed) {
      this.showToast(decision.reason);
      return;
    }
    let ep: BangumiEpisode = this.ep;
    let card: VideoCard = new VideoCard(
      this.episodeTitle(ep),
      this.season.title,
      '',
      ep.cover !== '' ? ep.cover : this.season.cover,
      ep.aid,
      ep.bvid
    );
    let param: Record<string, Object> = {
      'source': 'pgc',
      'epId': ep.epId,
      'cid': ep.cid,
      'videoCard': card,
      'qn': this.qn
    };
    console.info('[BangumiEpisode] 播放 epId=' + ep.epId + ' qn=' + this.qn);
    this.pageStack.pushPath({ name: 'VideoPlayer', param: param });
  }

  private async onCache(): Promise<void> {
    if (this.ep === null || this.season === null) {
      return;
    }
    if (this.cacheState === 'downloading') {
      this.showToast('正在缓存 ' + this.cachePercent + '%');
      return;
    }
    let decision: AccessDecision = evaluateEpisodeAccess(this.ep, this.vip);
    if (!decision.allowed) {
      this.showToast(decision.reason);
      return;
    }

    let ep: BangumiEpisode = this.ep;
    this.cacheKey = this.buildCacheKey(ep, this.qn);
    this.cacheState = 'downloading';
    this.cacheMessage = '解析播放地址';
    this.cachePercent = 0;
    this.startProgressTimer();

    try {
      let result: DashPlayUrlResult = await getPgDashPlayUrl(ep.epId, ep.cid, this.qn);
      if (result.videoUrl === '') {
        throw new Error('取播放地址失败');
      }
      let qnName: string = this.currentQnName();
      for (let i: number = 0; i < result.acceptQuality.length; i++) {
        if (result.acceptQuality[i] === this.qn && i < result.acceptDescription.length) {
          qnName = result.acceptDescription[i];
          break;
        }
      }

      let entry: CacheEntry = new CacheEntry();
      entry.key = this.cacheKey;
      entry.title = this.season.title;
      entry.subTitle = this.episodeTitle(ep);
      entry.cover = ep.cover !== '' ? ep.cover : this.season.cover;
      entry.qn = this.qn;
      entry.qnName = qnName;
      entry.durationMs = ep.duration;
      entry.source = 'pgc';
      entry.seasonId = this.seasonId;
      entry.epId = ep.epId;
      entry.cid = ep.cid;
      entry.aid = ep.aid;
      entry.bvid = ep.bvid;

      let ok: boolean = await offlineCache.download(entry, result.videoUrl,
        result.isDash ? result.audioUrl : '');
      if (ok) {
        this.showToast('已缓存到「我的缓存」');
      } else {
        let p: CacheProgress = offlineCache.progressOf(this.cacheKey);
        if (p.state !== 'canceled') {
          this.showToast('缓存失败: ' + p.message);
        }
      }
    } catch (e) {
      this.cacheState = 'failed';
      this.cacheMessage = e instanceof Error ? e.message : '缓存失败';
      this.showToast(this.cacheMessage);
    } finally {
      this.stopProgressTimer();
      this.refreshCacheState();
    }
  }

  private onSwitchEpisode(idx: number): void {
    if (this.season === null) {
      return;
    }
    if (idx < 0 || idx >= this.season.episodes.length) {
      return;
    }
    this.epIndex = idx;
    this.ep = this.season.episodes[idx];
    this.refreshCacheState();
  }

  private showToast(msg: string): void {
    try {
      this.getUIContext().getPromptAction().showToast({ message: msg, duration: 2000 });
    } catch (_e) { /* ignore */ }
  }

  private badgeColor(badge: string): string {
    if (badge.indexOf('大会员') >= 0) {
      return '#FB7299';
    }
    if (badge.indexOf('预告') >= 0 || badge.indexOf('限免') >= 0) {
      return '#5B8FF9';
    }
    return '#666666';
  }

  build() {
    NavDestination() {
      Stack() {
        Column() {
          if (this.isLoading) {
            Column() {
              LoadingProgress().width(40).height(40).color('#FB7299')
              Text('加载中...').fontSize(15).fontColor('#666666').margin({ top: 12 })
            }
            .width('100%').height('100%')
            .justifyContent(FlexAlign.Center)
            .alignItems(HorizontalAlign.Center)
          } else if (this.season === null || this.ep === null) {
            Column() {
              Text('TRACK LOST').fontSize(24).fontColor(fgOnBg(this.customBgKey))
              Text(this.errorMessage).fontSize(13).fontColor('#888888').margin({ top: 8 })
              Text('点击刷新').fontSize(13).fontColor('#FB7299').margin({ top: 16 })
                .onClick(() => {
                  this.loadDetail();
                })
            }
            .width('100%').height('100%')
            .justifyContent(FlexAlign.Center)
            .alignItems(HorizontalAlign.Center)
          } else {
            List({ space: 8 }) {
              // ── 封面 + 播放按钮 ──
              ListItem() {
                Stack({ alignContent: Alignment.Center }) {
                  Image(this.ep!.cover !== '' ? this.ep!.cover : this.season!.cover)
                    .width('100%')
                    .height(120)
                    .objectFit(ImageFit.Cover)
                    .borderRadius(10)
                    .alt($r('app.media.placeholder'))
                  Column() {
                    SymbolGlyph($r('sys.symbol.play_fill'))
                      .fontSize(28)
                      .fontColor(['#FFFFFF'])
                  }
                  .width(48).height(48)
                  .borderRadius(24)
                  .backgroundColor('rgba(0,0,0,0.45)')
                  .justifyContent(FlexAlign.Center)
                  .alignItems(HorizontalAlign.Center)
                }
                .width('100%')
                .onClick(() => {
                  this.onPlay();
                })
              }

              // ── 标题 / 单集信息 ──
              ListItem() {
                Column() {
                  Text(this.season!.title)
                    .fontSize(14)
                    .fontColor('#EEEEEE')
                    .fontWeight(FontWeight.Bold)
                    .maxLines(2)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .width('100%')
                  Row({ space: 6 }) {
                    Text(this.episodeTitle(this.ep!))
                      .fontSize(11)
                      .fontColor('#FB7299')
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                      .layoutWeight(1)
                    if (this.ep!.badge !== '') {
                      Text(this.ep!.badge)
                        .fontSize(9)
                        .fontColor('#FFFFFF')
                        .backgroundColor(this.badgeColor(this.ep!.badge))
                        .padding({ left: 5, right: 5, top: 1, bottom: 1 })
                        .borderRadius(4)
                    }
                  }
                  .width('100%')
                  .margin({ top: 4 })
                  if (this.ep!.duration > 0) {
                    Text(formatTime(this.ep!.duration))
                      .fontSize(10)
                      .fontColor('#999999')
                      .width('100%')
                      .margin({ top: 3 })
                  }
                }
                .width('100%')
                .padding(10)
                .backgroundColor('rgba(22,22,22,0.8)')
                .borderRadius(10)
                .alignItems(HorizontalAlign.Start)
              }

              // ── 清晰度 ──
              ListItem() {
                Column() {
                  Text('清晰度（缓存也按这一档）')
                    .fontSize(10)
                    .fontColor('#999999')
                    .width('100%')
                    .margin({ bottom: 6 })
                  Row({ space: 8 }) {
                    ForEach(this.QN_LIST, (item: QnOption) => {
                      Text(item.name)
                        .fontSize(11)
                        .fontColor(this.qn === item.qn ? '#FFFFFF' : '#AAAAAA')
                        .backgroundColor(this.qn === item.qn ? '#FB7299' : 'rgba(255,255,255,0.10)')
                        .padding({ left: 10, right: 10, top: 5, bottom: 5 })
                        .borderRadius(10)
                        .onClick(() => {
                          this.qn = item.qn;
                          this.refreshCacheState();
                        })
                    }, (item: QnOption) => item.qn.toString())
                  }
                  .width('100%')
                }
                .width('100%')
                .alignItems(HorizontalAlign.Start)
              }

              // ── 简介 ──
              if (this.season!.evaluate !== '') {
                ListItem() {
                  Column() {
                    Text('简介')
                      .fontSize(10)
                      .fontColor('#999999')
                      .width('100%')
                      .margin({ bottom: 4 })
                    Text(this.season!.evaluate)
                      .fontSize(11)
                      .fontColor('#BBBBBB')
                      .lineHeight(16)
                      .width('100%')
                      .maxLines(6)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                  }
                  .width('100%')
                  .padding(10)
                  .backgroundColor('rgba(22,22,22,0.8)')
                  .borderRadius(10)
                  .alignItems(HorizontalAlign.Start)
                }
              }

              // ── 播放 / 缓存 ──
              ListItem() {
                Row({ space: 8 }) {
                  Row() {
                    SymbolGlyph($r('sys.symbol.play_fill')).fontSize(16).fontColor(['#FFFFFF'])
                    Text('播放').fontSize(12).fontColor('#FFFFFF').margin({ left: 4 })
                  }
                  .layoutWeight(1)
                  .height(38)
                  .justifyContent(FlexAlign.Center)
                  .backgroundColor('#FB7299')
                  .borderRadius(10)
                  .onClick(() => {
                    this.onPlay();
                  })

                  Row() {
                    SymbolGlyph($r('sys.symbol.arrowshape_down_to_line_fill'))
                      .fontSize(16)
                      .fontColor([this.cacheState === 'done' ? '#FB7299' : '#FFFFFF'])
                    Text(this.cacheButtonText())
                      .fontSize(11)
                      .fontColor(this.cacheState === 'done' ? '#FB7299' : '#FFFFFF')
                      .margin({ left: 4 })
                      .maxLines(1)
                  }
                  .layoutWeight(1)
                  .height(38)
                  .justifyContent(FlexAlign.Center)
                  .backgroundColor(this.cacheState === 'downloading' ? '#444444' : 'rgba(255,255,255,0.12)')
                  .borderRadius(10)
                  .onClick(() => {
                    this.onCache();
                  })
                }
                .width('100%')
              }

              // ── 选集 ──
              ListItem() {
                Column() {
                  Text('选集 ')
                    .fontSize(10)
                    .fontColor('#999999')
                    .width('100%')
                    .margin({ bottom: 6 })
                  Scroll() {
                    Row({ space: 6 }) {
                      ForEach(this.season!.episodes, (item: BangumiEpisode, index: number) => {
                        Text(item.title !== '' ? item.title : (index + 1).toString())
                          .fontSize(11)
                          .fontColor(this.epIndex === index ? '#FFFFFF' : '#AAAAAA')
                          .backgroundColor(this.epIndex === index ? '#FB7299' : 'rgba(255,255,255,0.10)')
                          .padding({ left: 10, right: 10, top: 6, bottom: 6 })
                          .borderRadius(8)
                          .onClick(() => {
                            this.onSwitchEpisode(index);
                          })
                      }, (item: BangumiEpisode) => item.epId.toString())
                    }
                  }
                  .scrollable(ScrollDirection.Horizontal)
                  .scrollBar(BarState.Off)
                  .width('100%')
                }
                .width('100%')
                .alignItems(HorizontalAlign.Start)
              }
            }
            .width('100%')
            .height('100%')
            .edgeEffect(EdgeEffect.Spring)
            .fadingEdge(true)
            .focusable(true)
            .focusOnTouch(true)
            .defaultFocus(true)
            .cachedCount(1)
          }
        }
        .width('100%').height('100%')
        .padding({ left: 16, right: 16, top: 8, bottom: 16 })

        Row() {
          Text('<').fontSize(18).fontColor('#FB7299').width(24).textAlign(TextAlign.Center)
          Text('返回').fontSize(15).fontColor(fgOnBg(this.customBgKey)).margin({ left: 4 })
        }
        .width('30%').position({ x: 80, y: 8 })
        .padding({ left: 2, top: 8, bottom: 8 })
        .borderRadius(10).backgroundColor('rgba(22,22,22,0.6)')
        .onClick(() => {
          if (this.pageStack) {
            this.pageStack.pop();
          }
        })
      }
      .width('100%').height('100%')
    }
    .height('100%').width('100%')
    .backgroundImage(bgImageByKey(this.customBgKey)).backgroundImageSize(ImageSize.Cover)
    .hideBackButton(true).hideTitleBar(true)
    .onReady((context: NavDestinationContext) => {
      let param = context.pathInfo.param as Record<string, Object>;
      if (param) {
        if (param['seasonId'] !== undefined) {
          this.seasonId = Number(param['seasonId'].toString());
        }
        if (param['epIndex'] !== undefined) {
          this.epIndex = Number(param['epIndex'].toString());
        }
        if (param['qn'] !== undefined) {
          this.qn = Number(param['qn'].toString());
        }
      }
      if (!(this.qn > 0)) {
        this.qn = getPreferredQn();
      }
      try {
        let ctx = AppStorage.get<common.UIAbilityContext>('UiAbilityContext');
        if (ctx) {
          offlineCache.init(ctx as common.Context);
        }
      } catch (_e) { /* ignore */ }
      this.loadDetail();
    })
  }

  /** 缓存按钮文案：已缓存 / 进度 / 重试 / 缓存 */
  private cacheButtonText(): string {
    if (this.cacheState === 'done') {
      return '已缓存';
    }
    if (this.cacheState === 'downloading') {
      return this.cachePercent + '%';
    }
    if (this.cacheState === 'failed') {
      return '重试';
    }
    return '缓存';
  }
}
