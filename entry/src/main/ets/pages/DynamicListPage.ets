import { DynamicSection } from "../components/DynamicSection";

import { bgImageByKey, BG_DEFAULT_KEY, fgOnBg } from '../utils/BgUtil';

@Component
export struct DynamicListPage {
  @StorageProp('customBgKey') customBgKey: string = BG_DEFAULT_KEY;
  @Consume('pageStack') pageStack: NavPathStack;
  

  build() {
    NavDestination() {
      this.HeaderBar()
      DynamicSection({ mid: 0 })
    }
    .height('100%')
    .width('100%')
    .backgroundImage(bgImageByKey(this.customBgKey)).backgroundImageSize(ImageSize.Cover)
    .title("QRCodeView")
    .hideBackButton(true)
    .hideTitleBar(true)
  }

  @Builder
  HeaderBar() {
    Row() {
      Row() {
        Circle().width(8).height(8).fill('#FB7299')
        Text('动态').fontSize(16).fontColor(fgOnBg(this.customBgKey))
          .fontWeight(FontWeight.Medium).margin({ left: 4 })
      }
      .onClick(() => {
        this.showNavMenu();
      })
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .padding({ top: 8, bottom: 4 })
    .justifyContent(FlexAlign.Center)
  }

  private showNavMenu(): void {
    this.pageStack.pushPath({ name: 'Menu' });
  }
}