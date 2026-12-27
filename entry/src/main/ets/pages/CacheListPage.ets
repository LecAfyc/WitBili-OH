/**
 * 我的缓存
 *
 * 列出应用沙箱里已经缓存的剧集 / 稿件：点一条就直接用本地文件播放（断网也能看），
 * 右侧删除按钮清掉这一集（连文件带清单记录）。
 * 缓存是应用内缓存，不会进系统相册（手表没有相册写入权限，详见说明）。
 */

import { VideoCard } from '../model/ContentCard';
import { offlineCache, CacheEntry, CacheProgress } from '../utils/OfflineCache';
import { bgImageByKey, BG_DEFAULT_KEY, fgOnBg, fgSubOnBg } from '../utils/BgUtil';
import { common } from '@kit.AbilityKit';

@Component
export struct CacheListPage {
  @StorageProp('customBgKey') customBgKey: string = BG_DEFAULT_KEY;
  @Consume('pageStack') pageStack: NavPathStack;
  @State entries: CacheEntry[] = [];
  /** 正在下载、还没落进清单的条目 */
  @State pendingList: CacheEntry[] = [];
  @State downloadingKeys: string[] = [];
  @State totalSizeText: string = '';

  private refreshTimer: number | undefined = undefined;

  aboutToAppear(): void {
    try {
      let ctx = AppStorage.get<common.UIAbilityContext>('UiAbilityContext');
      if (ctx) {
        offlineCache.init(ctx as common.Context);
      }
    } catch (_e) { /* ignore */ }
    this.reload();
    this.startTimer();
  }

  aboutToDisappear(): void {
    this.stopTimer();
  }

  private startTimer(): void {
    this.stopTimer();
    this.refreshTimer = setInterval(() => {
      this.reload();
    }, 1000);
  }

  private stopTimer(): void {
    if (this.refreshTimer !== undefined) {
      clearInterval(this.refreshTimer);
      this.refreshTimer = undefined;
    }
  }

  private reload(): void {
    this.entries = offlineCache.list();
    this.pendingList = offlineCache.pendingList();
    let total: number = 0;
    for (let i: number = 0; i < this.entries.length; i++) {
      total += this.entries[i].sizeBytes;
    }
    this.totalSizeText = this.entries.length.toString() + ' 个 · ' + this.formatSize(total);
    // 只保留仍在下载中的 key（用于显示进度）
    let keys: string[] = [];
    for (let i: number = 0; i < this.entries.length; i++) {
      keys.push(this.entries[i].key);
    }
    this.downloadingKeys = keys;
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

  private progressText(entry: CacheEntry): string {
    let p: CacheProgress = offlineCache.progressOf(entry.key);
    if (p.state === 'downloading' && p.totalBytes > 0) {
      return '缓存中 ' + Math.floor(p.receivedBytes * 100 / p.totalBytes) + '%';
    }
    return entry.qnName + ' · ' + this.formatSize(entry.sizeBytes);
  }

  private playEntry(entry: CacheEntry): void {
    let videoPath: string = offlineCache.videoPathOf(entry.key);
    let audioPath: string = offlineCache.audioPathOf(entry.key);
    let card: VideoCard = new VideoCard(
      entry.subTitle !== '' ? entry.subTitle : entry.title,
      entry.title,
      '',
      entry.cover,
      entry.aid,
      entry.bvid
    );
    let param: Record<string, Object> = {
      'source': entry.source,
      'epId': entry.epId,
      'cid': entry.cid,
      'videoCard': card,
      'qn': entry.qn,
      'localVideo': videoPath,
      'localAudio': audioPath
    };
    console.info('[CacheList] 本地播放 key=' + entry.key);
    this.pageStack.pushPath({ name: 'VideoPlayer', param: param });
  }

  private onDelete(entry: CacheEntry): void {
    offlineCache.remove(entry.key);
    this.reload();
    this.showToast('已删除缓存');
  }

  private showToast(msg: string): void {
    try {
      this.getUIContext().getPromptAction().showToast({ message: msg, duration: 1500 });
    } catch (_e) { /* ignore */ }
  }

  build() {
    NavDestination() {
      Stack() {
        Column() {
          List({ space: 8 }) {
            ListItem() {
              Row() {
                Text('我的缓存')
                  .fontSize(15)
                  .fontColor(fgOnBg(this.customBgKey))
                  .fontWeight(FontWeight.Bold)
                  .layoutWeight(1)
                Text(this.totalSizeText)
                  .fontSize(10)
                  .fontColor(fgSubOnBg(this.customBgKey))
              }
              .width('100%')
              .padding({ left: 2, top: 4, bottom: 4 })
            }

            if (this.entries.length === 0) {
              ListItem() {
                Column() {
                  Text('还没有缓存')
                    .fontSize(13)
                    .fontColor('#888888')
                  Text('在番剧单集页点「缓存」即可离线保存')
                    .fontSize(10)
                    .fontColor('#666666')
                    .margin({ top: 6 })
                    .textAlign(TextAlign.Center)
                }
                .width('100%')
                .padding({ top: 40, bottom: 40 })
                .alignItems(HorizontalAlign.Center)
              }
            }

            // 正在缓存中的条目（还没写进清单）
            ForEach(this.pendingList, (item: CacheEntry) => {
              ListItem() {
                Row() {
                  Image(item.cover)
                    .width(46)
                    .height(60)
                    .objectFit(ImageFit.Cover)
                    .borderRadius(6)
                    .alt($r('app.media.placeholder'))
                  Column() {
                    Text(item.title)
                      .fontSize(12)
                      .fontColor('#EEEEEE')
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                      .width('100%')
                    if (item.subTitle !== '') {
                      Text(item.subTitle)
                        .fontSize(10)
                        .fontColor('#999999')
                        .maxLines(1)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                        .width('100%')
                        .margin({ top: 2 })
                    }
                    Text(this.progressText(item))
                      .fontSize(9)
                      .fontColor('#FB7299')
                      .width('100%')
                      .margin({ top: 4 })
                  }
                  .layoutWeight(1)
                  .padding({ left: 8 })
                  .alignItems(HorizontalAlign.Start)

                  Column() {
                    Text('取消')
                      .fontSize(10)
                      .fontColor('#FB7299')
                      .padding(6)
                  }
                  .onClick(() => {
                    offlineCache.cancel(item.key);
                    this.reload();
                  })
                }
                .width('100%')
                .padding(8)
                .backgroundColor('rgba(22,22,22,0.8)')
                .borderRadius(10)
              }
            }, (item: CacheEntry) => 'pending_' + item.key)

            ForEach(this.entries, (item: CacheEntry) => {
              ListItem() {
                Row() {
                  Image(item.cover)
                    .width(46)
                    .height(60)
                    .objectFit(ImageFit.Cover)
                    .borderRadius(6)
                    .alt($r('app.media.placeholder'))
                  Column() {
                    Text(item.title)
                      .fontSize(12)
                      .fontColor('#EEEEEE')
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                      .width('100%')
                    if (item.subTitle !== '') {
                      Text(item.subTitle)
                        .fontSize(10)
                        .fontColor('#999999')
                        .maxLines(1)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                        .width('100%')
                        .margin({ top: 2 })
                    }
                    Text(this.progressText(item))
                      .fontSize(9)
                      .fontColor(offlineCache.isDownloading(item.key) ? '#FB7299' : '#777777')
                      .width('100%')
                      .margin({ top: 4 })
                  }
                  .layoutWeight(1)
                  .padding({ left: 8 })
                  .alignItems(HorizontalAlign.Start)

                  Column() {
                    Text('删除')
                      .fontSize(10)
                      .fontColor('#FB7299')
                      .padding(6)
                  }
                  .onClick(() => {
                    this.onDelete(item);
                  })
                }
                .width('100%')
                .padding(8)
                .backgroundColor('rgba(22,22,22,0.8)')
                .borderRadius(10)
                .onClick(() => {
                  if (offlineCache.isDownloading(item.key)) {
                    this.showToast('这一集还在缓存中');
                    return;
                  }
                  this.playEntry(item);
                })
              }
            }, (item: CacheEntry) => item.key)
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
          if (this.pageStack.size() > 1) {
            this.pageStack.pop();
          }
        })
      }
      .width('100%').height('100%')
    }
    .height('100%').width('100%')
    .backgroundImage(bgImageByKey(this.customBgKey)).backgroundImageSize(ImageSize.Cover)
    .hideBackButton(true).hideTitleBar(true)
  }
}
