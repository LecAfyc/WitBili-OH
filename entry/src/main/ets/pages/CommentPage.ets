import { SingleComment } from "../model/CommentCard";
import { CommentCardComponent } from "../components/CommentCardComponent";
import { getCommentReplies, sendComment } from "../api/CommentApi";
import { LengthMetrics } from "@kit.ArkUI";
import { BasicDataSource } from "../utils/BasicDataSource";

import { bgImageByKey, BG_DEFAULT_KEY, fgSubOnBg } from '../utils/BgUtil';

@Component
export struct CommentPage {
  @StorageProp('customBgKey') customBgKey: string = BG_DEFAULT_KEY;
  @Consume('pageStack') pageStack: NavPathStack;
  pageParam: SingleComment = new SingleComment(); //由父页面传入
  @State replyCount: number = 0;
  private replyDS: BasicDataSource<SingleComment> = new BasicDataSource<SingleComment>();
  @State isLoading: boolean = false;
  @State hasMore: boolean = true;
  private currentPage: number = 1;
  private totalReplies: number = 0;
  // ===== 回复输入栏 =====
  @State draft: string = '';
  @State posting: boolean = false;
  /** 被回复的那条评论 rpid（默认是根评论，点楼中楼会切换） */
  @State replyToRpid: string = '';
  @State replyToName: string = '';

  build() {
    NavDestination() {
      Stack({ alignContent: Alignment.Bottom }) {
        List({ space: 0 }) {
        ListItem() {
          Column().height('14%')
        }

        // 根评论
        ListItem() {
          CommentCardComponent({
            comment: this.pageParam,
            isExpand: true,
            showReplies: false,
            onReplyTap: (c: SingleComment) => {
              this.beginReply(c, true);
            }
          })
        }

        // 回复标题
        if (this.replyCount > 0) {
          ListItem() {
            Text("回复 " + this.totalReplies + " 条")
              .fontSize(13)
              .fontColor("#888888")
              .padding({ left: 12, top: 8, bottom: 4 })
          }
        }

        // 回复列表
        LazyForEach(this.replyDS, (item: SingleComment) => {
          ListItem() {
            CommentCardComponent({
              comment: item,
              isExpand: true,
              showReplies: false,
              onReplyTap: (c: SingleComment) => {
                this.beginReply(c, false);
              }
            })
          }
          .onClick(() => {
            // 点整条回复 = 回复这条楼中楼
            this.beginReply(item, false);
          })
        }, (item: SingleComment) => item.rpid.toString())

        // 加载更多 / 没有更多
        if (this.replyCount > 0) {
          ListItem() {
            Row() {
              if (this.isLoading) {
                LoadingProgress().width(18).height(18).color("#FB7299")
                Text("加载更多...").fontSize(12).fontColor("#777777").margin({ left: 6 })
              } else if (!this.hasMore) {
                Text("— 没有更多了 —").fontSize(12).fontColor("#555555")
              }
            }
            .width("100%").justifyContent(FlexAlign.Center)
            .padding({ top: 12, bottom: 16 })
          }
        }

        // 首次加载中
        if (this.isLoading && this.replyCount === 0) {
          ListItem() {
            Row() {
              LoadingProgress().width(18).height(18).color("#FB7299")
              Text("加载中...").fontSize(12).fontColor("#777777").margin({ left: 6 })
            }
            .width("100%").justifyContent(FlexAlign.Center)
            .padding({ top: 16, bottom: 16 })
          }
        }

        // 暂无回复
        if (!this.isLoading && this.replyCount === 0 && this.pageParam.rpid !== '') {
          ListItem() {
            Text("暂无回复").fontColor(fgSubOnBg(this.customBgKey))
              .fontSize(13)
              .fontColor("#555555")
              .width("100%")
              .textAlign(TextAlign.Center)
              .padding({ top: 32, bottom: 32 })
          }
        }

        ListItem() {
          Column().height('14%')
        }
      }
      .width("100%")
      .height("110%")
      .onReachEnd(() => {
        this.loadReplies(false);
      })
      .edgeEffect(EdgeEffect.Spring)
      .fadingEdge(true, { fadingEdgeLength: LengthMetrics.vp(20) })
      .padding({ left: 14, right: 14 })
      .focusable(true)
      .focusOnTouch(true)
      .defaultFocus(true)
        .cachedCount(1)

        // ── 底部回复输入栏：回复根评论或某条楼中楼 ──
        Column() {
          this.ComposeBar()
        }
        .width("100%")
      }
      .width("100%")
      .height("100%")
    }
    .height("100%")
    .width("100%")
    .backgroundImage(bgImageByKey(this.customBgKey)).backgroundImageSize(ImageSize.Cover)
    .hideBackButton(true)
    .hideTitleBar(true)
    .onReady((context: NavDestinationContext) => {
      let incoming = context.pathInfo.param as SingleComment;
      if (incoming) {
        this.pageParam = incoming;
        this.replyToRpid = incoming.rpid;
        this.replyToName = '';
        this.loadReplies(true);
        console.info("[CommentPage] param: rpid=" + incoming.rpid + " oid=" + incoming.oid);
      }
    })
  }

  // ===== 回复输入栏 =====

  @Builder
  ComposeBar() {
    Column() {
      Row() {
        Text(this.replyToName === '' ? '回复 @' + this.rootAuthorName() : '回复 @' + this.replyToName)
          .fontSize(11)
          .fontColor('#FB7299')
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
        if (this.replyToRpid !== '' && this.replyToRpid !== this.pageParam.rpid) {
          Text('改回回复楼主')
            .fontSize(11)
            .fontColor('#999999')
            .onClick(() => {
              this.beginReply(this.pageParam, true);
            })
        }
      }
      .width('100%')
      .padding({ bottom: 6 })

      Row({ space: 8 }) {
        TextInput({ text: this.draft, placeholder: '回复 @' + this.currentTargetName() + '…' })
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
            this.onSendReply();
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
          this.onSendReply();
        })
      }
      .width('100%')
    }
    .width('100%')
    .padding({ top: 8, bottom: 10, left: 14, right: 14 })
    .backgroundColor('rgba(16,16,16,0.92)')
  }

  private rootAuthorName(): string {
    const s = this.pageParam.sender;
    return (s !== undefined && s.name !== '') ? s.name : '该用户';
  }

  private currentTargetName(): string {
    return this.replyToName === '' ? this.rootAuthorName() : this.replyToName;
  }

  /** isRoot=true 表示回复根评论本身，否则回复某条楼中楼 */
  private beginReply(target: SingleComment, isRoot: boolean): void {
    if (isRoot || target.rpid === this.pageParam.rpid) {
      this.replyToRpid = this.pageParam.rpid;
      this.replyToName = '';
      return;
    }
    this.replyToRpid = target.rpid;
    this.replyToName = (target.sender !== undefined && target.sender.name !== '') ? target.sender.name : '该用户';
  }

  private isLoggedIn(): boolean {
    const account: string = AppStorage.get<string>('AccountData') || 'null';
    const mid: number = AppStorage.get<number>('mid') || 0;
    return account !== 'null' && mid !== 0;
  }

  private async onSendReply(): Promise<void> {
    const text: string = this.draft.trim();
    if (text === '') {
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
      // root 始终是这条根评论，parent 是被回复的那条（默认等于 root）
      const parent: string = this.replyToRpid === '' ? this.pageParam.rpid : this.replyToRpid;
      const result = await sendComment(this.pageParam.type, this.pageParam.oid, text,
        this.pageParam.rpid, parent);
      this.toast(result.message);
      if (result.success) {
        this.draft = '';
        this.replyToRpid = this.pageParam.rpid;
        this.replyToName = '';
        this.currentPage = 1;
        this.hasMore = true;
        this.loadReplies(true);
      }
    } finally {
      this.posting = false;
    }
  }

  private toast(msg: string): void {
    try {
      this.getUIContext().getPromptAction().showToast({ message: msg, duration: 1500 });
    } catch (_e) { /* ignore */
    }
  }

  private async loadReplies(reset: boolean): Promise<void> {
    if (this.isLoading || this.pageParam.rpid === '' || this.pageParam.oid === '') {
      return;
    }
    if (!reset && !this.hasMore) {
      return;
    }
    this.isLoading = true;

    try {
      let pn: number = reset ? 1 : this.currentPage;
      let result = await getCommentReplies(this.pageParam.type, this.pageParam.oid, this.pageParam.rpid, pn, 20);
      this.totalReplies = result.total;

      // 按 rpid 去重，避免翻页追加时出现重复回复
      const existing: Set<string> = new Set<string>();
      if (!reset) {
        for (let i = 0; i < this.replyDS.totalCount(); i++) {
          const old: SingleComment = this.replyDS.getData(i);
          if (old.rpid !== '') {
            existing.add(old.rpid);
          }
        }
      }
      const seen: Set<string> = new Set<string>();
      const fresh: SingleComment[] = [];
      for (let i = 0; i < result.list.length; i++) {
        const c: SingleComment = result.list[i];
        if (c.rpid !== '') {
          if (seen.has(c.rpid) || existing.has(c.rpid)) {
            continue;
          }
          seen.add(c.rpid);
        }
        fresh.push(c);
      }

      if (reset) {
        this.replyDS.resetData(fresh);
      } else {
        this.replyDS.appendData(fresh);
      }
      this.replyCount = this.replyDS.totalCount();
      this.hasMore = this.replyCount < result.total;
      this.currentPage = pn + 1;
      console.info("[CommentPage] replies loaded: page=" + pn + " count=" + result.list.length + " total=" + result.total);
    } catch (e) {
      console.error("[CommentPage] load fail:", JSON.stringify(e));
    } finally {
      this.isLoading = false;
    }
  }
}
