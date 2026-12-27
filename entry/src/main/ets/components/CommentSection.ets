/**
 * 评论区页面组件
 *
 */

import { SingleComment } from '../model/CommentCard';
import { CommentCardComponent } from './CommentCardComponent';
import { getCommentList, getCommentCount, sendComment } from '../api/CommentApi';
import { formatCount } from '../api/CommonApi';
import { LengthMetrics } from '@kit.ArkUI';
import { BasicDataSource } from '../utils/BasicDataSource';

@Component
export struct CommentSection {
  @Consume('pageStack') pageStack: NavPathStack;
  @Prop @Watch('onAidChanged') aid: string = '';
  @Prop type: number[] = [1];
  @State commentCount: number = 0;
  private commentDS: BasicDataSource<SingleComment> = new BasicDataSource<SingleComment>();
  @State totalCount: number = 0;
  @State isLoading: boolean = false;
  @State isRefreshing: boolean = false;
  @State hasMore: boolean = true;
  @State firstLoad: boolean = true;
  @State errorMessage: string = '';
  @State currentSort: number = 1; // 1=按热度(赞)  0=按时间
  @State currentPage: number = 1;
  @State draft: string = '';
  @State posting: boolean = false;
  /** 正在回复的根评论 rpid / 用户名：为空表示发顶层评论 */
  @State replyRoot: string = '';
  @State replyName: string = '';
  /** 底部输入栏是否显示：手指上滑（继续往下看评论）立即收起，直到手指下滑才恢复 */
  @State composeVisible: boolean = true;
  /** 同一方向上的累计位移，用于过滤轻微抖动 */
  private composeAccum: number = 0;

  // sort 值：API 中 0=时间 1=赞 2=回复
  // UI 按热度 → API sort=1；UI 按时间 → API sort=0

  aboutToAppear(): void {
    if (this.type === undefined || this.type === null) {
      this.type = [1];
    }
    console.info('[CommentSection] aboutToAppear, aid=' + this.aid);
    if (this.aid !== '') {
      this.loadComments(true);
    }
  }

  onAidChanged(): void {
    console.info('[CommentSection] onAidChanged, aid=' + this.aid + ', firstLoad=' + this.firstLoad);
    if (this.aid !== '' && this.firstLoad) {
      this.loadComments(true);
    }
  }

  // ===== 数据加载 =====

  build() {
    Column() {
      this.MainContent()
    }
    .width('100%').height('100%')
  }

  // ==========================
  @Builder
  MainContent() {
    // 输入框固定在底部、浮在评论列表之上，避免和页面顶部的返回按钮重叠
    Stack({ alignContent: Alignment.Bottom }) {
      Column() {
      if (this.firstLoad && this.isLoading && this.commentCount === 0) {
      // 首次加载中
      Column() {
        LoadingProgress().width(40).height(40).color('#FB7299')
        Text('加载中...').fontSize(15).fontColor('#666666').margin({ top: 12 })
      }
      .width('100%').height('100%')
      .justifyContent(FlexAlign.Center)
      .alignItems(HorizontalAlign.Center)
    } else if (this.commentCount === 0) {
      // 没有评论
      Column() {
        Text('暂无评论').fontSize(14).fontColor('#888888')
          .textAlign(TextAlign.Center).lineHeight(20)
        Text('点击刷新').fontSize(13).fontColor('#FB7299').margin({ top: 16 })
          .onClick(() => {
            this.handleRefresh();
          })
      }
      .width('100%').height('100%')
      .justifyContent(FlexAlign.Center)
      .alignItems(HorizontalAlign.Center)
    } else {
      Refresh({ refreshing: this.isRefreshing }) {
        List({ space: 0 }) {
          ListItem() {
            Column().height('14%')
          }

          // ─── 顶部：评论数 + 排序（垂直摆放，放在 List 第一项） ───
          ListItem() {
            Column() {
              Text('评论'
                + (this.totalCount > 0 ? ' ' + formatCount(this.totalCount) : ''))
                .fontSize(15)
                .fontColor('#EEEEEE')

              Row({ space: 10 }) {
                Text('按热度')
                  .fontSize(12)
                  .fontColor(this.currentSort === 1 ? '#FB7299' : '#777777')
                  .fontWeight(this.currentSort === 1 ? FontWeight.Medium : FontWeight.Regular)
                  .onClick(() => {
                    this.toggleSort(1);
                  })

                Text('按时间')
                  .fontSize(12)
                  .fontColor(this.currentSort === 0 ? '#FB7299' : '#777777')
                  .fontWeight(this.currentSort === 0 ? FontWeight.Medium : FontWeight.Regular)
                  .onClick(() => {
                    this.toggleSort(0);
                  })
              }
              .margin({ top: 6 })
            }
            .width('100%')
            .alignItems(HorizontalAlign.Center)
            .padding({ top: 8, bottom: 8 })
          }

          // ─── 评论卡片（紧凑模式） ───
          LazyForEach(this.commentDS, (item: SingleComment) => {
            ListItem() {
              CommentCardComponent({
                comment: item,
                isExpand: false,
                onReplyTap: (c: SingleComment) => {
                  this.beginReply(c);
                }
              })
            }
            .onClick(() => {
              this.onCommentTap(item);
            })
          }, (item: SingleComment) => item.rpid.toString())

          // ─── 底部加载更多指示 ───
          ListItem() {
            Row() {
              if (this.isLoading) {
                LoadingProgress().width(18).height(18).color('#FB7299')
                Text('加载更多...').fontSize(12).fontColor('#777777').margin({ left: 6 })
              } else if (!this.hasMore && this.commentCount > 0) {
                Text('— 没有更多了 —').fontSize(12).fontColor('#555555')
              }
            }
            .width('100%').justifyContent(FlexAlign.Center)
            .padding({ top: 8, bottom: 16 })
          }

          ListItem() {
            Column().height('14%')
          }
        }
        .width('100%')
        .height('110%')
        .onReachEnd(() => {
          this.handleLoadMore();
        })
        .edgeEffect(EdgeEffect.Spring)
        .fadingEdge(true, { fadingEdgeLength: LengthMetrics.vp(20) })
        .padding({ left: 14, right: 14 })
        .cachedCount(1)
        .onDidScroll((scrollOffset: number, _scrollState: ScrollState) => {
          // scrollOffset 是每帧位移：内容向上滚动（手指上滑）为正，向下滚动（手指下滑）为负
          if (scrollOffset > 0) {
            // 手指上滑：累计到 8vp 判为有效上滑，立刻收起输入栏
            this.composeAccum = (this.composeAccum > 0 ? this.composeAccum : 0) + scrollOffset;
            if (this.composeAccum >= 8) {
              if (this.composeVisible) {
                this.composeVisible = false;
              }
              this.composeAccum = 0;
            }
          } else if (scrollOffset < 0) {
            // 手指下滑：累计到 5vp 判为有效下滑，恢复输入栏
            this.composeAccum = (this.composeAccum < 0 ? this.composeAccum : 0) + scrollOffset;
            if (this.composeAccum <= -5) {
              if (!this.composeVisible) {
                this.composeVisible = true;
              }
              this.composeAccum = 0;
            }
          }
        })
      }
      .onRefreshing(() => {
        this.handleRefresh();
      })
      .refreshOffset(60)
      .width('100%').height('100%')
    }
    }
    .width('100%')
    .height('100%')

      // 固定悬浮在列表底部的输入栏：向下翻评论时向下收起，向上翻时滑回
      Column() {
        this.ComposeBar()
      }
      .width('100%')
      .translate({ y: this.composeVisible ? 0 : 120 })
      .opacity(this.composeVisible ? 1 : 0)
      .animation({ duration: 200, curve: Curve.EaseOut })
      .hitTestBehavior(this.composeVisible ? HitTestMode.Default : HitTestMode.None)
    }
    .width('100%')
    .height('100%')
  }

  // ==========================
  @Builder
  ComposeBar() {
    Column() {
      // 回复某人时，顶部显示一条可取消的提示
      if (this.replyRoot !== '') {
        Row() {
          Text('回复 @' + this.replyName)
            .fontSize(11)
            .fontColor('#FB7299')
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
          Text('取消')
            .fontSize(11)
            .fontColor('#999999')
            .onClick(() => {
              this.replyRoot = '';
              this.replyName = '';
            })
        }
        .width('100%')
        .padding({ left: 2, bottom: 6 })
      }

      Row({ space: 8 }) {
        TextInput({ text: this.draft, placeholder: this.replyRoot === '' ? '发表评论…' : '回复 @' + this.replyName + '…' })
          .height(40)
          .layoutWeight(1)
          .backgroundColor('#33FFFFFF')
          .placeholderColor('#888888')
          .fontColor('#EEEEEE')
          .borderRadius(8)
          .maxLength(200)
          .onChange((value: string) => {
            this.draft = value;
          })
          .onSubmit(() => {
            this.onSendComment();
          })

        Button() {
          if (this.posting) {
            LoadingProgress().width(16).height(16).color('#FFFFFF')
          } else {
            SymbolGlyph($r('sys.symbol.paperplane_fill'))
              .fontSize(18)
              .fontColor(['#FFFFFF'])
          }
        }
        .height(40)
        .width(40)
        .backgroundColor(this.draft.trim() === '' ? '#555555' : '#FB7299')
        .borderRadius(20)
        .onClick(() => {
          this.onSendComment();
        })
      }
      .width('100%')
    }
    .width('100%')
    .padding({ top: 8, bottom: 10, left: 14, right: 14 })
    .backgroundColor('rgba(16,16,16,0.92)')
  }

  /** 点某条评论的「回复」：把发送目标切到这条评论的根 rpid */
  private beginReply(comment: SingleComment): void {
    this.replyRoot = comment.rpid;
    this.replyName = comment.sender !== undefined && comment.sender.name !== '' ? comment.sender.name : '该用户';
    this.composeVisible = true;
  }

  private async loadComments(isRefresh: boolean): Promise<void> {
    if (this.isLoading || this.aid === '') {
      return;
    }
    this.isLoading = true;
    this.errorMessage = '';

    if (isRefresh) {
      this.currentPage = 1;
      this.commentDS.resetData([]);
      this.commentCount = 0;
      this.hasMore = true;
    }

    try {
      // 首次加载时获取总数
      if (isRefresh) {
        this.totalCount = await getCommentCount(this.aid, this.type);
      }

      const result = await getCommentList(this.aid, this.currentPage, 10, this.currentSort, this.type);

      const activeType: number = this.type[0];

      // 按 rpid 去重：追加时排除已在列表中的评论；刷新时排除批次内重复
      const existing: Set<string> = new Set<string>();
      if (!isRefresh) {
        for (let i = 0; i < this.commentDS.totalCount(); i++) {
          const old: SingleComment = this.commentDS.getData(i);
          if (old.rpid !== '') {
            existing.add(old.rpid);
          }
        }
      }
      const seen: Set<string> = new Set<string>();
      const fresh: SingleComment[] = [];
      for (let i = 0; i < result.list.length; i++) {
        const c: SingleComment = result.list[i];
        c.oid = this.aid;
        c.type = activeType;
        if (c.rpid !== '') {
          if (seen.has(c.rpid) || existing.has(c.rpid)) {
            continue;
          }
          seen.add(c.rpid);
        }
        fresh.push(c);
      }

      if (isRefresh) {
        this.commentDS.resetData(fresh);
      } else {
        this.commentDS.appendData(fresh);
      }
      this.commentCount = this.commentDS.totalCount();

      this.hasMore = result.list.length >= 10;
      this.currentPage++;
      this.firstLoad = false;
    } catch (e) {
      console.error('[Comment] 加载失败:', JSON.stringify(e));
      this.errorMessage = '评论加载失败';
    } finally {
      this.isLoading = false;
      this.isRefreshing = false;
    }
  }

  private handleRefresh(): void {
    this.isRefreshing = true;
    this.hasMore = true;
    this.errorMessage = '';
    this.loadComments(true);
  }

  private handleLoadMore(): void {
    if (!this.isLoading && this.hasMore) {
      this.loadComments(false);
    }
  }

  // ===== 构建 =====

  private toggleSort(sort: number): void {
    if (this.currentSort === sort) {
      return;
    }
    this.currentSort = sort;
    this.loadComments(true);
  }

  // ==========================
  //        主内容区

  private onCommentTap(comment: SingleComment): void {
    this.pageStack.pushPath({ name: 'CommentPage', param: comment });
    console.info('[Comment] tap rpid=' + comment.rpid);
  }

  // ===== 评论发布 =====

  private isLoggedIn(): boolean {
    const account: string = AppStorage.get<string>('AccountData') || 'null';
    const mid: number = AppStorage.get<number>('mid') || 0;
    return account !== 'null' && mid !== 0;
  }

  private async onSendComment(): Promise<void> {
    const text: string = this.draft.trim();
    if (text === '') {
      return;
    }
    if (this.aid === '') {
      this.toast('评论区未就绪');
      return;
    }
    if (!this.isLoggedIn()) {
      this.toast('请先登录');
      this.pageStack.pushPath({ name: 'Login' });
      return;
    }
    if (this.posting) {
      return;
    }
    this.posting = true;
    try {
      const activeType: number = this.type[0];
      // replyRoot 非空 = 回复评论（走 root + parent），为空 = 发顶层评论
      const root: string = this.replyRoot === '' ? '0' : this.replyRoot;
      const result = await sendComment(activeType, this.aid, text, root);
      this.toast(result.message);
      if (result.success) {
        this.draft = '';
        const wasReply: boolean = this.replyRoot !== '';
        this.replyRoot = '';
        this.replyName = '';
        this.loadComments(true);
        // 回复成功后顺手刷新一下回复列表（重进详情页就能看到）
        if (wasReply) {
          console.info('[CommentSection] 回复已提交 root=' + root);
        }
      }
    } finally {
      this.posting = false;
    }
  }

  private toast(msg: string): void {
    try {
      this.getUIContext().getPromptAction().showToast({ message: msg, duration: 1500 });
    } catch (e) {
      console.warn('[CommentSection] Toast 失败:', String(e));
    }
  }
}
