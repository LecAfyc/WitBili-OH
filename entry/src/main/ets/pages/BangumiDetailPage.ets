/**
 * 番剧详情页
 *
 * 展示整部番剧信息与单集列表；点击单集前先依据官方下发的角标 / 会员状态做门禁：
 * - 大会员专享单集：非大会员账号拦截并提示，不发起播放；
 * - 未更新单集：拦截；
 * - 其余单集进入播放器，最终是否可播仍以服务端 playurl 返回为准。
 */

import { VideoCard } from '../model/ContentCard';
import {
  BangumiEpisode,
  BangumiSeason,
  VipStatus,
  AccessDecision
} from '../model/Bangumi';
import { getSeasonDetail, getCurrentVipStatus, evaluateEpisodeAccess } from '../api/BangumiApi';
import { getPreferredQn } from '../utils/VideoPlayerUtils';
import { bgImageByKey, BG_DEFAULT_KEY, fgOnBg } from '../utils/BgUtil';


@Component
export struct BangumiDetailPage {
  @StorageProp('customBgKey') customBgKey: string = BG_DEFAULT_KEY;
  @Consume('pageStack') pageStack: NavPathStack;
  @State seasonId: number = 0;
  @State season: BangumiSeason | null = null;
  @State vip: VipStatus = { isLogin: false, vipStatus: 0, vipType: 0, isVip: false };
  @State isLoading: boolean = true;
  @State errorMessage: string = '';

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
      let vipStatus: VipStatus = await getCurrentVipStatus();
      this.season = detail;
      this.vip = vipStatus;
    } catch (e) {
      console.error('[BangumiDetail] 加载失败:', String(e));
      this.errorMessage = e instanceof Error ? e.message : '网络错误';
    } finally {
      this.isLoading = false;
    }
  }

  private onEpisodeClick(ep: BangumiEpisode, index: number): void {
    if (!this.season) {
      return;
    }
    let decision: AccessDecision = evaluateEpisodeAccess(ep, this.vip);
    if (!decision.allowed) {
      this.showToast(decision.reason);
      return;
    }

    // 先落到单集详情页（形态对齐普通视频详情页）：可以挑清晰度、看简介、缓存；
    // 真正开播由详情页的「播放」按钮发起。
    let param: Record<string, Object> = {
      'seasonId': this.seasonId,
      'epIndex': index,
      'qn': getPreferredQn()
    };
    console.info('[BangumiDetail] 进入单集详情, seasonId=' + this.seasonId + ' index=' + index);
    this.pageStack.pushPath({ name: 'BangumiEpisode', param: param });
  }

  private showToast(msg: string): void {
    try {
      this.getUIContext().getPromptAction().showToast({ message: msg, duration: 2000 });
    } catch (e) {
      console.warn('[BangumiDetail] Toast 失败: ' + String(e));
    }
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
          } else if (!this.season) {
            Column() {
              Text('TRACK LOST').fontSize(28).fontColor(fgOnBg(this.customBgKey))
              Text(this.errorMessage).fontSize(14).fontColor('#888888').margin({ top: 8 })
              Text('点击刷新').fontSize(13).fontColor('#FB7299').margin({ top: 16 })
                .onClick(() => { this.loadDetail(); })
            }
            .width('100%').height('100%')
            .justifyContent(FlexAlign.Center)
            .alignItems(HorizontalAlign.Center)
          } else {
            List({ space: 8 }) {
              // 剧集信息头
              ListItem() {
                Column() {
                  Row() {
                    Image(this.season!.cover)
                      .width(64).height(84).objectFit(ImageFit.Cover).borderRadius(6)
                      .alt($r('app.media.placeholder'))
                    Column() {
                      Text(this.season!.title)
                        .fontSize(14).fontColor('#EEEEEE').fontWeight(FontWeight.Bold)
                        .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
                        .width('100%').textAlign(TextAlign.Start)
                      if (this.season!.styles.length > 0) {
                        Text(this.season!.styles.join(' / '))
                          .fontSize(10).fontColor('#999999').margin({ top: 4 })
                          .width('100%').textAlign(TextAlign.Start)
                      }
                      if (this.season!.followText) {
                        Text(this.season!.followText)
                          .fontSize(10).fontColor('#FB7299').margin({ top: 4 })
                          .width('100%').textAlign(TextAlign.Start)
                      }
                      if (this.season!.latestDesc) {
                        Text(this.season!.latestDesc)
                          .fontSize(10).fontColor('#999999').margin({ top: 4 })
                          .width('100%').textAlign(TextAlign.Start)
                      }
                    }
                    .layoutWeight(1).padding({ left: 10 }).alignItems(HorizontalAlign.Start)
                  }
                  .width('100%').alignItems(VerticalAlign.Top)

                  if (this.season!.evaluate) {
                    Text(this.season!.evaluate)
                      .fontSize(11).fontColor('#BBBBBB').lineHeight(16)
                      .margin({ top: 10 }).width('100%').textAlign(TextAlign.Start)
                  }
                }
                .width('100%').padding(10)
                .backgroundColor('rgba(22,22,22,0.8)').borderRadius(10)
              }

              // 单集列表
              ForEach(this.season!.episodes, (ep: BangumiEpisode, index: number) => {
                ListItem() {
                  Row() {
                    Column() {
                      Text(ep.showTitle || ep.longTitle || ('第' + ep.title + '话'))
                        .fontSize(12).fontColor('#EEEEEE').fontWeight(FontWeight.Medium)
                        .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
                        .width('100%').textAlign(TextAlign.Start)
                      if (ep.subtitle) {
                        Text(ep.subtitle)
                          .fontSize(9).fontColor('#999999').margin({ top: 2 })
                          .width('100%').textAlign(TextAlign.Start)
                      }
                    }
                    .layoutWeight(1).alignItems(HorizontalAlign.Start)

                    if (ep.badge) {
                      Text(ep.badge)
                        .fontSize(9).fontColor('#FFFFFF')
                        .backgroundColor(this.badgeColor(ep.badge))
                        .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                        .borderRadius(4).margin({ left: 8 })
                    } else if (ep.status === 0) {
                      SymbolGlyph($r("sys.symbol.lock_fill"))
                        .fontSize(14).fontColor(['#666666']).margin({ left: 8 })
                    }
                  }
                  .width('100%').alignItems(VerticalAlign.Center).padding(10)
                  .backgroundColor('rgba(22,22,22,0.8)').borderRadius(10)
                  .onClick(() => { this.onEpisodeClick(ep, index); })
                }
              }, (ep: BangumiEpisode) => ep.epId.toString())
            }
            .width('100%').height('100%')
            .edgeEffect(EdgeEffect.Spring).fadingEdge(true)
            .focusable(true).focusOnTouch(true).defaultFocus(true).cachedCount(1)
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
          if (this.pageStack) { this.pageStack.pop(); }
        })
      }
      .width('100%').height('100%')
    }
    .height('100%').width('100%')
    .backgroundImage(bgImageByKey(this.customBgKey)).backgroundImageSize(ImageSize.Cover)
    .hideBackButton(true).hideTitleBar(true)
    .onReady((context: NavDestinationContext) => {
      let param: Object = context.pathInfo.param as Object;
      if (typeof param === 'number') {
        this.seasonId = param;
      } else if (typeof param === 'string' && param !== '') {
        this.seasonId = Number(param);
      } else if (param !== null && param !== undefined) {
        this.seasonId = Number(param);
      }
      this.loadDetail();
    })
  }
}
