import { ArcSwiper } from '@kit.ArkUI';
import { searchVideos, searchUsers, searchArticles, searchBangumi } from '../api/SearchApi';
import { VideoCardComponent } from '../components/VideoCardComponent';
import { UserCardComponent } from '../components/UserCardComponent';
import { ArticleCardComponent } from '../components/ArticleCardComponent';
import { BangumiCardComponent } from '../components/BangumiCardComponent';
import { VideoCard, ArticleCard } from '../model/ContentCard';
import { UserCard } from '../model/UserCard';
import { BangumiCard } from '../model/Bangumi';
import { BasicDataSource } from '../utils/BasicDataSource';


import { bgImageByKey, BG_DEFAULT_KEY, fgOnBg } from '../utils/BgUtil';

@Component
export struct SearchResultPage {
  @StorageProp('customBgKey') customBgKey: string = BG_DEFAULT_KEY;
  @Consume('pageStack') pageStack: NavPathStack;
  @State keyword: string = "";
  @State videoCount: number = 0;
  @State articleCount: number = 0;
  @State userCount: number = 0;
  private videoDS: BasicDataSource<VideoCard> = new BasicDataSource<VideoCard>();
  private articleDS: BasicDataSource<ArticleCard> = new BasicDataSource<ArticleCard>();
  private userDS: BasicDataSource<UserCard> = new BasicDataSource<UserCard>();
  private bangumiDS: BasicDataSource<BangumiCard> = new BasicDataSource<BangumiCard>();
  @State videoLoading: boolean = false;
  @State userLoading: boolean = false;
  @State bangumiLoading: boolean = false;
  @State videoHasMore: boolean = true;
  @State articleHasMore: boolean = true;
  @State userHasMore: boolean = true;
  @State bangumiHasMore: boolean = true;
  @State currentVideoPage: number = 1;
  @State currentArticlePage: number = 1;
  @State currentUserPage: number = 1;
  @State currentBangumiPage: number = 1;
  @State articleLoading: boolean = false;

  async loadVideoResults(): Promise<void> {
    if (this.videoLoading || !this.videoHasMore || this.keyword === "") {
      return;
    }
    this.videoLoading = true;
    let newResults: VideoCard[] = await searchVideos(this.keyword, this.currentVideoPage);
    if (newResults.length > 0) {
      this.videoDS.appendData(newResults);
      this.videoDS.trimTo(50);
      this.videoCount = this.videoDS.totalCount();
      this.currentVideoPage++;
      if (newResults.length < 20) {
        this.videoHasMore = false;
      }
    } else {
      this.videoHasMore = false;
    }
    this.videoLoading = false;
  }

  async loadArticleResults(): Promise<void> {
    if (this.articleLoading || !this.articleHasMore || this.keyword === '') {
      return;
    }
    this.articleLoading = true;
    let newResults: ArticleCard[] = await searchArticles(this.keyword, this.currentArticlePage);
    if (newResults.length > 0) {
      this.articleDS.appendData(newResults);
      this.articleDS.trimTo(50);
      this.articleCount = this.articleDS.totalCount();
      this.currentArticlePage++;
      if (newResults.length < 20) {
        this.articleHasMore = false;
      }
    } else {
      this.articleHasMore = false;
    }
    this.articleLoading = false;
  }

  async loadUserResults(): Promise<void> {
    if (this.userLoading || !this.userHasMore || this.keyword === "") {
      return;
    }
    this.userLoading = true;
    let newResults: UserCard[] = await searchUsers(this.keyword, this.currentUserPage);
    if (newResults.length > 0) {
      this.userDS.appendData(newResults);
      this.userDS.trimTo(50);
      this.userCount = this.userDS.totalCount();
      this.currentUserPage++;
      if (newResults.length < 20) {
        this.userHasMore = false;
      }
    } else {
      this.userHasMore = false;
    }
    this.userLoading = false;
  }

  async loadBangumiResults(): Promise<void> {
    if (this.bangumiLoading || !this.bangumiHasMore || this.keyword === "") {
      return;
    }
    this.bangumiLoading = true;
    let newResults: BangumiCard[] = await searchBangumi(this.keyword, this.currentBangumiPage);
    if (newResults.length > 0) {
      this.bangumiDS.appendData(newResults);
      this.bangumiDS.trimTo(50);
      this.currentBangumiPage++;
      if (newResults.length < 20) {
        this.bangumiHasMore = false;
      }
    } else {
      this.bangumiHasMore = false;
    }
    this.bangumiLoading = false;
  }

  build() {
    NavDestination() {
      ArcSwiper() {
        //视频搜索页
        Column() {
          List({ space: 8 }) {
            ListItem() {
              Column().height('14%')
            }

            LazyForEach(this.videoDS, (item: VideoCard) => {
              ListItem() {
                VideoCardComponent({ card: item })
              }
              .padding({ left: 14, right: 14 })
            }, (item: VideoCard) => item.bvid || item.aid.toString())
            ListItem() {
              Row() {
                if (this.videoLoading) {
                  LoadingProgress().width(18).height(18).color('#FB7299')
                  Text('加载中...').fontSize(13).fontColor('#777777').margin({ left: 6 })
                } else if (!this.videoHasMore) {
                  Text('— 没有更多了 —').fontSize(13).fontColor('#555555')
                }
              }
              .width('100%').justifyContent(FlexAlign.Center)
              .padding({ top: 8, bottom: 16 })
            }
          }
          .width('100%')
          .height('100%')
          .onReachEnd(() => {
            this.loadVideoResults();
          })
          .focusable(true)
          .focusOnTouch(true)
          .defaultFocus(true)
          .cachedCount(1)
        }

        //专栏搜索页
        Column() {
          List({ space: 8 }) {
            ListItem() {
              Column().height('14%')
            }

            LazyForEach(this.articleDS, (item: ArticleCard) => {
              ListItem() {
                ArticleCardComponent({ card: item })
              }
              .padding({ left: 14, right: 14 })
            }, (item: ArticleCard) => item.cvid.toString())
            ListItem() {
              Row() {
                if (this.articleLoading) {
                  LoadingProgress().width(18).height(18).color('#FB7299')
                  Text('加载中...').fontSize(13).fontColor('#777777').margin({ left: 6 })
                } else if (!this.articleHasMore) {
                  Text('— 没有更多了 —').fontSize(13).fontColor('#555555')
                }
              }
              .width('100%').justifyContent(FlexAlign.Center)
              .padding({ top: 8, bottom: 16 })
            }
          }
          .width('100%')
          .height('100%')
          .onReachEnd(() => {
            this.loadArticleResults();
          })
          .focusable(true)
          .focusOnTouch(true)
          .defaultFocus(true)
          .cachedCount(1)
        }

        //用户搜索页
        Column() {
          List({ space: 8 }) {
            ListItem() {
              Column().height('14%')
            }

            LazyForEach(this.userDS, (item: UserCard) => {
              ListItem() {
                UserCardComponent({ card: item, baseFontSize: 14, extraInfo: item.desc })
              }
              .padding({ left: 14, right: 14 })
            }, (item: UserCard) => item.mid.toString())
            ListItem() {
              Row() {
                if (this.userLoading) {
                  LoadingProgress().width(18).height(18).color('#FB7299')
                  Text('加载更多...').fontSize(13).fontColor('#777777').margin({ left: 6 })
                } else if (!this.userHasMore) {
                  Text('— 没有更多了 —').fontSize(13).fontColor('#555555')
                }
              }
              .width('100%').justifyContent(FlexAlign.Center)
              .padding({ top: 8, bottom: 16 })
            }
          }
          .width('100%')
          .height('100%')
          .onReachEnd(() => {
            this.loadUserResults();
          })
          .focusable(true)
          .focusOnTouch(true)
          .defaultFocus(true)
          .cachedCount(1)
        }

        //番剧搜索页
        Column() {
          List({ space: 8 }) {
            ListItem() {
              Column().height('14%')
            }

            LazyForEach(this.bangumiDS, (item: BangumiCard) => {
              ListItem() {
                BangumiCardComponent({ card: item })
              }
              .padding({ left: 14, right: 14 })
            }, (item: BangumiCard) => item.seasonId.toString())
            ListItem() {
              Row() {
                if (this.bangumiLoading) {
                  LoadingProgress().width(18).height(18).color('#FB7299')
                  Text('加载更多...').fontSize(13).fontColor('#777777').margin({ left: 6 })
                } else if (!this.bangumiHasMore) {
                  Text('— 没有更多了 —').fontSize(13).fontColor('#555555')
                }
              }
              .width('100%').justifyContent(FlexAlign.Center)
              .padding({ top: 8, bottom: 16 })
            }
          }
          .width('100%')
          .height('100%')
          .onReachEnd(() => {
            this.loadBangumiResults();
          })
          .focusable(true)
          .focusOnTouch(true)
          .defaultFocus(true)
          .cachedCount(1)
        }
      }
      .indicator(false)
      .height('100%')
      .width('100%')

      Row() {
        Text('<').fontSize(18).fontColor('#FB7299').width(24).textAlign(TextAlign.Center)
        Text('返回').fontSize(15).fontColor(fgOnBg(this.customBgKey)).margin({ left: 4 })
      }
      .width('30%')
      .position({ x: 80, y: 8 })
      .padding({ left: 2, top: 8, bottom: 8 })
      .borderRadius(10)
      .backgroundColor('rgba(22,22,22,0.6)')
      .onClick(() => {
        if (this.pageStack) {
          this.pageStack.pop();
        }
      })
    }
    .height('100%')
    .width('100%')
    .backgroundImage(bgImageByKey(this.customBgKey)).backgroundImageSize(ImageSize.Cover)
    .hideBackButton(true)
    .hideTitleBar(true)
    .onReady((context: NavDestinationContext) => {
      this.keyword = String(context.pathInfo.param ?? '').trim();
      this.loadVideoResults();
      this.loadArticleResults();
      this.loadUserResults();
      this.loadBangumiResults();
    })
  }
}
