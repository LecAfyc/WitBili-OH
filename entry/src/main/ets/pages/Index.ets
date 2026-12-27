import { NavMenu } from '../components/NavMenu';
import { ImageViewPage } from './ImageViewPage';
import { LoginPage } from './LoginPage';
import { OobePage } from './OobePage';
import { QRCodePage } from './QrCodePage';
import { RcmdPage } from './RcmdPage';
import {
  restoreCookiesFromStorage,
  checkCookieRefreshIfNeeded,
  checkLoginStatus,
  getMyAccountInfo,
  LoginCheckStatus,
  MyAccountInfo
} from '../api/LoginApi';
import { common } from '@kit.AbilityKit';
import { VideoDetailPage } from './VideoDetailPage';
import { CommentPage } from './CommentPage';
import { SearchPage } from './SearchPage';
import { SearchResultPage } from './SearchResultPage';
import { UserDetailPage } from './UserDetailPage';
import { DynamicListPage } from './DynamicListPage';
import { DynamicDetailPage } from './DynamicDetailPage';
import { ArticleDetailPage } from './ArticleDetailPage';
import { VideoPlayerPage } from './VideoPlayerPage';
import { BangumiIndexPage } from './BangumiIndexPage';
import { BangumiDetailPage } from './BangumiDetailPage';
import { BangumiEpisodePage } from './BangumiEpisodePage';
import { CacheListPage } from './CacheListPage';
import { VideoListPage } from './VideoListPage';
import { MessageListPage } from './MessageListPage';
import { ChatPage } from './ChatPage';
import { SettingsPage } from './SettingsPage';
import { resolveEffectiveShape, getShapeLayout, EffectiveShape } from '../utils/ShapeUtils';

PersistentStorage.persistProp('AccountData', 'null');
PersistentStorage.persistProp('isAgreementAccepted', false);
PersistentStorage.persistProp('refresh_token', '');
PersistentStorage.persistProp('SearchHistory', '[]');
PersistentStorage.persistProp('ignoredUpdateVersionCode', 0);
PersistentStorage.persistProp('shownBroadcastTimestamps', '[]');
PersistentStorage.persistProp('screenShape', 'auto');
// 始终使用低分辨率（720P）观看视频
PersistentStorage.persistProp('preferLowQuality', false);
// 始终开启弹幕（开启后播放页不再允许关闭弹幕）
PersistentStorage.persistProp('alwaysDanmaku', false);
// 永不记录历史记录（开启后播放页不再上报观看进度）
PersistentStorage.persistProp('neverRecordHistory', false);
// 背景主题键（默认原版深色，设置页「个性化」可切换）
PersistentStorage.persistProp('customBgKey', 'dark');
/** 背景默认值迁移标记：只在升级到带此标记的版本时强制回一次鸿蒙白 */
PersistentStorage.persistProp('bgDefaultVersion', 0);
AppStorage.setOrCreate<number>('mid', 0);
AppStorage.setOrCreate<MyAccountInfo | null>('myself', null);

@Entry
@Component
struct Index {
  @Provide('pageStack') pageStack: NavPathStack = new NavPathStack();
  @State initialized: boolean = false
  /** 当前生效的屏幕形状，由设置页写入，变更后立即重排根布局 */
  @StorageProp('effectiveShape') effectiveShape: string = 'round';

  // ==========================
  //        路由映射表
  // ==========================
  @Builder
  pageMap(name: string, _param: Object) {
    if (name === 'Menu') {
      // 侧边菜单
      Column() {
        NavMenu()
      }
      .width('100%').height('100%')
      .padding({ top: 64, left: 16, right: 16 })
    } else if (name === 'OOBE') {
      OobePage()
    } else if (name === 'QrCode') {
      QRCodePage()
    } else if (name ===
      'Rcmd') {
      RcmdPage()
    } else if (name === 'Login') {
      LoginPage()
    } else if (name ===
      'ImageViewer') {
      ImageViewPage();
    } else if (name === 'VideoDetail') {
      VideoDetailPage();
    } else if (name ===
      'CommentPage') {
      CommentPage();
    } else if (name === 'SearchPage') {
      SearchPage();
    } else if (name ===
      'SearchResultPage') {
      SearchResultPage();
    } else if (name === 'UserDetailPage') {
      UserDetailPage();
    } else if (name ===
      'DynamicListPage') {
      DynamicListPage();
    } else if (name ===
      'DynamicDetailPage') {
      DynamicDetailPage();
    } else if (name ===
      'ArticleDetailPage') {
      ArticleDetailPage();
    } else if (name === 'VideoPlayer') {
      VideoPlayerPage();
    } else if (name === 'BangumiIndex') {
      BangumiIndexPage();
    } else if (name === 'BangumiDetail') {
      BangumiDetailPage();
    } else if (name === 'BangumiEpisode') {
      BangumiEpisodePage();
    } else if (name === 'CacheList') {
      CacheListPage();
    } else if (name === 'VideoListPage') {
      VideoListPage();
    } else if (name === 'MessageListPage') {
      MessageListPage();
    } else if (name === 'ChatPage') {
      ChatPage();
    } else if (name === 'Settings') {
      SettingsPage();
    }
  }

  aboutToAppear(): void {
    // 背景默认值迁移：「鸿蒙白」这一档已取消，旧版本留下的 white / 天空蓝默认值
    // 在这里回落到原版深色；用户自己选的其他颜色不动。
    let bgVer: number = AppStorage.get<number>('bgDefaultVersion') || 0;
    if (bgVer < 2) {
      let curBg: string = AppStorage.get<string>('customBgKey') || '';
      if (curBg === '' || curBg === 'white' || curBg === 'sky') {
        AppStorage.setOrCreate<string>('customBgKey', 'dark');
      }
      AppStorage.setOrCreate<number>('bgDefaultVersion', 2);
      console.info('[Index] 背景默认值已回落为原版深色');
    }
    this.pageStack.setInterception({
      willShow: (_from: NavDestinationContext | NavBar, to: NavDestinationContext | NavBar,
        operation: NavigationOperation, _isAnimated: boolean) => {
        if (operation === NavigationOperation.POP && to === 'navBar') {
          // 只有页面栈真的清空了才退出；页面切换中途栈瞬时为空时不要误杀应用
          if (this.pageStack.size() > 0) {
            return;
          }
          AppStorage.get<common.UIAbilityContext>("UiAbilityContext")?.terminateSelf().catch(() => {
            this.pageStack.clear();
          });
        }
      }
    })
  }

  /** 圆表安全区让位（vp），方形为 0 */
  private contentInset(): number {
    const shape: EffectiveShape = this.effectiveShape === 'rect' ? 'rect' : 'round';
    return getShapeLayout(shape).insetVp;
  }

  /** 圆表内容区圆角半径（vp），方形为 0 */
  private contentCorner(): number {
    const shape: EffectiveShape = this.effectiveShape === 'rect' ? 'rect' : 'round';
    return getShapeLayout(shape).cornerVp;
  }

  build() {
    Column() {
      Navigation(this.pageStack) {
        Column()
      }
      .navDestination(this.pageMap)
      .width('100%')
      .height('100%')
      .onAppear(() => {
        if (this.initialized) {
          return;
        }
        this.initialized = true;
        // 解析当前生效的屏幕形状（自动跟随设备，或按手动偏好覆盖）
        const shapePref: string = AppStorage.get<string>('screenShape') || 'auto';
        AppStorage.setOrCreate<string>('effectiveShape', resolveEffectiveShape(shapePref));
        if (!AppStorage.get<boolean>('isAgreementAccepted')) {
          this.pageStack.pushPath({ name: "OOBE", param: "" });
        } else {
          if (AppStorage.get<string>('AccountData') !== 'null') {
            restoreCookiesFromStorage();
            checkCookieRefreshIfNeeded().then((refreshed: boolean) => {
              if (refreshed) {
                this.getUIContext().getPromptAction().showToast({ message: 'Cookie 已自动刷新' });
              }
            });
            checkLoginStatus().then((status: LoginCheckStatus) => {
              if (status === LoginCheckStatus.INVALID) {
                this.getUIContext().getPromptAction().showToast({ message: '登录状态已失效，请重新登录' });
                AppStorage.set<String>('AccountData', 'null');
                AppStorage.set<String>('refresh_token', "");
              } else if (status === LoginCheckStatus.VALID) {
                getMyAccountInfo().then((info: MyAccountInfo | null) => {
                  AppStorage.set<number>('mid', info?.mid)
                })
              } else if (status === LoginCheckStatus.ERROR) {
                this.getUIContext().getPromptAction().showToast({ message: '网络错误！' });
                AppStorage.set<number>('mid', 0)
              }
            });
          }
          this.pageStack.pushPath({ name: "Rcmd", param: "" });
        }
        console.info("[Index] 加载已完成！")
      })
    }
    .width('100%')
    .height('100%')
    .backgroundColor('#000000')
    // 圆表：内容收进安全区并按半边长裁成圆；方表：占满整屏
    .padding(this.contentInset())
    .clip(true)
    .borderRadius(this.contentCorner())
  }
}
