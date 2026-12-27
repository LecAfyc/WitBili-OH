/**
 * 导航菜单组件
 *
 * 手表圆屏使用 Column 菜单替代底部 Tab。
 * NavPathStack 由父组件通过参数传入，用于页面跳转。
 */
import { ArcList, ArcListItem } from "@ohos.arkui.ArcList";
import { LengthMetrics } from "@kit.ArkUI";
import { UserCard } from "../model/UserCard";
import { getMyAccountInfo, MyAccountInfo } from "../api/LoginApi";


@Component
export struct NavMenu {
  @Consume('pageStack') pageStack: NavPathStack;

  build() {
    NavDestination() {
      ArcList({ initialIndex: 1 }) {
        ArcListItem() {
          Row() {
            SymbolGlyph($r("sys.symbol.discover_fill")).fontSize(20).fontColor(['#FB7299']).width(32)
            Text('推荐').fontSize(17).fontColor('#EEEEEE').margin({ left: 8 })
          }
          .width('80%')
          .padding({ top: 14, bottom: 14, left: 16 })
          .borderRadius(10)
          .backgroundColor('#161616')
          .onClick(() => {
            this.navigateTo('Rcmd')
          })
        }

        ArcListItem() {
          Row() {
            SymbolGlyph($r("sys.symbol.play_fill")).fontSize(20).fontColor(['#FB7299']).width(32)
            Text('番剧').fontSize(17).fontColor('#EEEEEE').margin({ left: 8 })
          }
          .width('80%')
          .padding({ top: 14, bottom: 14, left: 16 })
          .borderRadius(10)
          .backgroundColor('#161616')
          .onClick(() => {
            this.navigateTo('BangumiIndex')
          })
        }

        ArcListItem() {
          Row() {
            SymbolGlyph($r("sys.symbol.worldclock")).fontSize(20).fontColor(['#FB7299']).width(32)
            Text('动态').fontSize(17).fontColor('#EEEEEE').margin({ left: 8 })
          }
          .width('80%')
          .padding({ top: 14, bottom: 14, left: 16 })
          .borderRadius(10)
          .backgroundColor('#161616')
          .onClick(() => {
            let accountData: string = AppStorage.get<string>('AccountData') || '';
            console.info('[NavMenu]data = ' + accountData);
            if (accountData === 'null') {
              console.info('[NavMenu] 未登录，前往Loginpage ');
              this.navigateTo('Login');
            } else {
              console.info('[NavMenu] 已登录 ');
              getMyAccountInfo().then((my: MyAccountInfo | null) => {
                if (my !== null && my !== undefined) {
                  this.navigateTo('DynamicListPage')
                }
              })
            }
          })
        }

        ArcListItem() {
          Row() {
            SymbolGlyph($r("sys.symbol.magnifyingglass")).fontSize(20).fontColor(['#FB7299']).width(32)
            Text('搜索').fontSize(17).fontColor('#EEEEEE').margin({ left: 8 })
          }
          .width('80%')
          .padding({ top: 14, bottom: 14, left: 16 })
          .borderRadius(10)
          .backgroundColor('#161616')
          .onClick(() => {
            this.navigateTo('SearchPage');
          })
        }

        ArcListItem() {
          Row() {
            SymbolGlyph($r("sys.symbol.person")).fontSize(20).fontColor(['#FB7299']).width(32)
            Text('个人').fontSize(17).fontColor('#EEEEEE').margin({ left: 8 })
          }
          .width('80%')
          .padding({ top: 14, bottom: 14, left: 16 })
          .borderRadius(10)
          .backgroundColor('#161616')
          .onClick(() => {
            let accountData: string = AppStorage.get<string>('AccountData') || '';
            console.info('[NavMenu]data = ' + accountData);
            if (accountData === 'null') {
              console.info('[NavMenu] 未登录，前往Loginpage ');
              this.navigateTo('Login');
            } else {
              console.info('[NavMenu] 已登录 ');
              getMyAccountInfo().then((my: MyAccountInfo | null) => {
                if (my !== null && my !== undefined) {
                  this.navigateTo('UserDetailPage', new UserCard(my.uname, "", my.mid));
                }
              })
            }
          })
        }

        ArcListItem() {
          Row() {
            SymbolGlyph($r("sys.symbol.envelope")).fontSize(20).fontColor(['#FB7299']).width(32)
            Text('私信').fontSize(17).fontColor('#EEEEEE').margin({ left: 8 })
          }
          .width('80%')
          .padding({ top: 14, bottom: 14, left: 16 })
          .borderRadius(10)
          .backgroundColor('#161616')
          .onClick(() => {
            let accountData: string = AppStorage.get<string>('AccountData') || '';
            console.info('[NavMenu]data = ' + accountData);
            if (accountData === 'null') {
              console.info('[NavMenu] 未登录，前往Loginpage ');
              this.navigateTo('Login');
            } else {
              console.info('[NavMenu] 已登录 ');
              getMyAccountInfo().then((my: MyAccountInfo | null) => {
                if (my !== null && my !== undefined) {
                  this.navigateTo('MessageListPage')
                }
              })
            }
          })
        }

        ArcListItem() {
          Row() {
            SymbolGlyph($r("sys.symbol.gearshape")).fontSize(20).fontColor(['#FB7299']).width(32)
            Text('设置').fontSize(17).fontColor('#EEEEEE').margin({ left: 8 })
          }
          .width('80%')
          .padding({ top: 14, bottom: 14, left: 16 })
          .borderRadius(10)
          .backgroundColor('#161616')
          .onClick(() => {
            // 一级页：replacePath 顶替当前层，和「推荐 / 番剧」同一套跳转
            this.navigateTo('Settings');
          })
        }

        ArcListItem() {
          Row() {
            SymbolGlyph($r("sys.symbol.arrowshape_down_to_line_fill")).fontSize(20).fontColor(['#FB7299']).width(32)
            Text('缓存').fontSize(17).fontColor('#EEEEEE').margin({ left: 8 })
          }
          .width('80%')
          .padding({ top: 14, bottom: 14, left: 16 })
          .borderRadius(10)
          .backgroundColor('#161616')
          .onClick(() => {
            // 一级页：进「我的缓存」，离线可看
            this.navigateTo('CacheList');
          })
        }
      }
      .width('100%')
      .space(LengthMetrics.px(22))
      .opacity(0.8)
      .focusable(true)
      .focusOnTouch(true)
      .defaultFocus(true)
    }
    .width('100%')
    .height('100%')
    .hideBackButton(true)
    .hideTitleBar(true)
    .mode(NavDestinationMode.DIALOG)
    .systemTransition(NavigationSystemTransitionType.FADE)
    // 不用 backgroundBlurStyle：DIALOG 弹层的背景模糊与祖先容器的圆角裁切叠加会触发原生崩溃
    .backgroundColor('rgba(18,18,18,0.9)')
  }

  /**
   * 从菜单跳转。
   * 推荐 / 番剧 / 动态 / 搜索 / 个人 / 私信 / 设置 / 缓存 都是一级菜单：
   * 跳过去之后页面栈始终只有一层，左滑 / 返回就是退出应用，和推荐页行为一致，
   * 也不会出现「某个页面变成二层页面」。
   * 做法是先把栈收回到当前一级页（只 pop 到 0，不 pop 到空，避免触发退出拦截），
   * 再用 replacePath 让目标页顶替这一层。
   */
  private navigateTo(targetPageName: string, param?: Object) {
    if (this.pageStack.size() <= 1) {
      console.warn('[NavMenu] 页面不足，无法执行操作');
      return;
    }
    this.pageStack.popToIndex(0);
    const baseName: string = this.pageStack.getAllPathName()[0] || '';
    if (baseName === targetPageName) {
      return;
    }
    this.pageStack.replacePath({ name: targetPageName, param: param }, false);
  }
}
