/**
 * 番剧时间表页面（放送表）
 *
 * 入口：侧边菜单「番剧」。数据来自官方 PGC timeline 接口。
 * 点击条目进入番剧详情页选集。
 */

import { BangumiCard } from '../model/Bangumi';
import { BangumiCardComponent } from '../components/BangumiCardComponent';
import { getBangumiTimeline } from '../api/BangumiApi';
import { BasicDataSource } from '../utils/BasicDataSource';

import { bgImageByKey, BG_DEFAULT_KEY, fgOnBg } from '../utils/BgUtil';

@Component
export struct BangumiIndexPage {
  @StorageProp('customBgKey') customBgKey: string = BG_DEFAULT_KEY;
  @Consume('pageStack') pageStack: NavPathStack;
  
  private ds: BasicDataSource<BangumiCard> = new BasicDataSource<BangumiCard>();
  @State count: number = 0;
  @State isLoading: boolean = false;
  @State errorMessage: string = '';

  aboutToAppear(): void {
    this.loadTimeline();
  }

  private async loadTimeline(): Promise<void> {
    if (this.isLoading) {
      return;
    }
    this.isLoading = true;
    this.errorMessage = '';
    try {
      let items: BangumiCard[] = await getBangumiTimeline();
      this.ds.resetData(items);
      this.count = this.ds.totalCount();
      if (this.count === 0) {
        this.errorMessage = '暂无番剧更新';
      }
    } catch (e) {
      console.error('[BangumiIndex] 加载失败:', String(e));
      this.errorMessage = '网络错误';
    } finally {
      this.isLoading = false;
    }
  }

  build() {
    NavDestination() {
      Column() {
        // 顶栏：与推荐页一致的一级页头部（点标题打开侧边菜单），不再做成返回胶囊
        Row() {
          Row() {
            Circle().width(8).height(8).fill('#FB7299')
            Text('番剧').fontSize(16).fontColor(fgOnBg(this.customBgKey))
              .fontWeight(FontWeight.Medium).margin({ left: 4 })
          }
          .onClick(() => {
            this.pageStack.pushPath({ name: 'Menu' });
          })
          .alignItems(VerticalAlign.Center)
        }
        .width('100%')
        .padding({ top: 8, bottom: 4 })
        .justifyContent(FlexAlign.Center)
        .margin({ bottom: 8 })

        if (this.isLoading && this.count === 0) {
          Column() {
            LoadingProgress().width(40).height(40).color('#FB7299')
            Text('加载中...').fontSize(15).fontColor('#666666').margin({ top: 12 })
          }
          .width('100%')
          .layoutWeight(1)
          .justifyContent(FlexAlign.Center)
          .alignItems(HorizontalAlign.Center)
        } else if (this.count === 0) {
          Column() {
            Text('TRACK LOST').fontSize(28).fontColor(fgOnBg(this.customBgKey))
            Text(this.errorMessage).fontSize(14).fontColor('#888888').margin({ top: 8 })
            Text('点击刷新').fontSize(13).fontColor('#FB7299').margin({ top: 16 })
              .onClick(() => { this.loadTimeline(); })
          }
          .width('100%')
          .layoutWeight(1)
          .justifyContent(FlexAlign.Center)
          .alignItems(HorizontalAlign.Center)
        } else {
          List({ space: 8 }) {
            LazyForEach(this.ds, (item: BangumiCard) => {
              ListItem() {
                BangumiCardComponent({ card: item })
              }
            }, (item: BangumiCard) => item.seasonId.toString() + '_' + item.epId.toString())
          }
          .width('100%')
          .layoutWeight(1)
          .edgeEffect(EdgeEffect.Spring)
          .fadingEdge(true)
          .focusable(true).focusOnTouch(true).defaultFocus(true).cachedCount(1)
        }
      }
      .width('100%')
      .height('100%')
      .padding({ left: 16, right: 16, top: 8, bottom: 16 })
    }
    .height('100%').width('100%')
    .backgroundImage(bgImageByKey(this.customBgKey)).backgroundImageSize(ImageSize.Cover)
    .hideBackButton(true).hideTitleBar(true)
  }
}