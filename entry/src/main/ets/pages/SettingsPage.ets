/**
 * 设置页面
 *
 * 入口：侧边菜单「设置」。
 * 分组：显示与外观（屏幕形状）/ 个性化（自定义背景）/ 播放 / 关于。
 * 所有偏好写入 AppStorage + PersistentStorage，重启保留。
 */

import { getScreenSideVp, resolveEffectiveShape } from '../utils/ShapeUtils';
import {
  bgImageByKey,
  bgLabelByKey,
  BG_THEMES,
  BG_DEFAULT_KEY,
  BgTheme,
  fgOnBg,
  fgSubOnBg,
  fgCardOf,
  fgCardSubOf,
  dividerOf,
  chipBgOf,
  fgMutedOf,
  strokeOf,
  cardBgOf
} from '../utils/BgUtil';

interface ShapeOption {
  value: string;
  label: string;
}

@Component
export struct SettingsPage {
  @Consume('pageStack') pageStack: NavPathStack;
  // 设置页是唯一写入方，必须用 StorageLink，StorageProp 单向绑定写不回去
  @StorageLink('customBgKey') customBgKey: string = BG_DEFAULT_KEY;
  @StorageLink('screenShape') screenShape: string = 'auto';
  /** 始终使用低分辨率（720P）观看视频 */
  @StorageLink('preferLowQuality') preferLowQuality: boolean = false;
  /** 始终开启弹幕（默认关闭：关闭时沿用播放页自己的弹幕开关） */
  @StorageLink('alwaysDanmaku') alwaysDanmaku: boolean = false;
  /** 永不记录历史记录（默认关闭：关闭时按节流上报观看进度） */
  @StorageLink('neverRecordHistory') neverRecordHistory: boolean = false;

  private shapeOptions: ShapeOption[] = [
    { value: 'auto', label: '自动' },
    { value: 'round', label: '圆形' },
    { value: 'rect', label: '方形' }
  ];

  aboutToAppear(): void {
    const valid: boolean = this.shapeOptions.some((opt: ShapeOption) => opt.value === this.screenShape);
    if (!valid) {
      this.screenShape = 'auto';
    }
    // 背景键非法（旧版本残留）时回落到默认的鸿蒙白
    const bgValid: boolean = BG_THEMES.some((t: BgTheme) => t.key === this.customBgKey);
    if (!bgValid) {
      this.customBgKey = BG_DEFAULT_KEY;
    }
  }

  private shapeLabel(value: string): string {
    const hit: ShapeOption | undefined = this.shapeOptions.find((opt: ShapeOption) => opt.value === value);
    return hit ? hit.label : '自动';
  }

  /**
   * 切换屏幕形状：直接写 AppStorage 的 effectiveShape，
   * 根布局通过 @StorageProp 绑定，立刻重排，无需重启应用。
   */
  private applyShape(value: string): void {
    if (value === this.screenShape) {
      return;
    }
    this.screenShape = value;
    AppStorage.setOrCreate<string>('effectiveShape', resolveEffectiveShape(value));
    this.toast('已切换为' + this.shapeLabel(value) + '布局');
  }

  /** 切换背景主题：@StorageLink 立刻广播到所有 @StorageProp 页面 */
  private applyBg(key: string): void {
    if (key === this.customBgKey) {
      return;
    }
    this.customBgKey = key;
    this.toast('背景已切换为' + bgLabelByKey(key));
  }

  /**
   * 返回：设置和「推荐」一样是一级页，栈里只有它自己，直接 pop 会清空页面栈导致闪退。
   * 所以这里和推荐页用同一套做法——不 pop，点标题打开侧边菜单，从菜单换页。
   */

  private toast(msg: string): void {
    try {
      this.getUIContext().getPromptAction().showToast({ message: msg, duration: 1500 });
    } catch (e) {
      console.warn('[SettingsPage] Toast 失败:', String(e));
    }
  }

  @Builder
  SectionTitle(title: string) {
    Row() {
      Column()
        .width(4)
        .height(16)
        .borderRadius(2)
        .backgroundColor('#FB7299')
      Text(title)
        .fontSize(15)
        .fontWeight(FontWeight.Medium)
        .fontColor(fgOnBg(this.customBgKey))
        .margin({ left: 8 })
    }
    .width('100%')
    .margin({ bottom: 12 })
  }

  build() {
    NavDestination() {
      Stack() {
        Scroll() {
          Column() {
            // ===== 头部：和推荐页一致，点标题打开侧边菜单 =====
            Row() {
              Row() {
                Circle().width(8).height(8).fill('#FB7299')
                Text('设置')
                  .fontSize(16)
                  .fontColor(fgOnBg(this.customBgKey))
                  .fontWeight(FontWeight.Medium)
                  .margin({ left: 4 })
              }
              .alignItems(VerticalAlign.Center)
              .onClick(() => {
                this.pageStack.pushPath({ name: 'Menu' });
              })
            }
            .width('100%')
            .padding({ top: 10, bottom: 6 })
            .justifyContent(FlexAlign.Center)

            Text('显示 · 外观 · 播放 · 关于')
              .fontSize(13)
              .fontColor(fgSubOnBg(this.customBgKey))
              .margin({ bottom: 20 })

            // ===== 显示与外观 =====
            this.SectionTitle('显示与外观')

            Column() {
              Row() {
                Text('屏幕形状')
                  .fontSize(17)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(fgCardOf(this.customBgKey))
                Blank()
                Text(this.shapeLabel(this.screenShape))
                  .fontSize(14)
                  .fontColor('#FB7299')
              }
              .width('100%')
              .padding({ top: 12, bottom: 12 })

              Row({ space: 10 }) {
                ForEach(this.shapeOptions, (opt: ShapeOption) => {
                  Text(opt.label)
                    .fontSize(15)
                    .fontColor(this.screenShape === opt.value ? '#FFFFFF' : fgMutedOf(this.customBgKey))
                    .fontWeight(this.screenShape === opt.value ? FontWeight.Medium : FontWeight.Normal)
                    .padding({ top: 10, bottom: 10, left: 14, right: 14 })
                    .borderRadius(20)
                    .backgroundColor(this.screenShape === opt.value ? '#FB7299' : chipBgOf(this.customBgKey))
                    .layoutWeight(1)
                    .textAlign(TextAlign.Center)
                    .onClick(() => {
                      this.applyShape(opt.value);
                    })
                }, (opt: ShapeOption) => opt.value)
              }
              .width('100%')
              .padding({ bottom: 12 })
            }
            .width('100%')
            .padding({ left: 16, right: 16 })
            .borderRadius(16)
            .backgroundColor(cardBgOf(this.customBgKey))

            Text('圆形按华为 Watch 5 圆盘 466×466 铺满并裁成圆形（不出黑边）；方形占满整屏不裁切')
              .fontSize(12)
              .fontColor(fgSubOnBg(this.customBgKey))
              .width('100%')
              .margin({ top: 10, bottom: 18 })

            // ===== 个性化：自定义背景 =====
            this.SectionTitle('个性化')

            Column() {
              Row() {
                Column() {
                  Text('自定义背景')
                    .fontSize(17)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(fgCardOf(this.customBgKey))
                  Text('直接切换背景颜色，原有纹路图案保持不变')
                    .fontSize(12)
                    .fontColor(fgCardSubOf(this.customBgKey))
                    .margin({ top: 4 })
                    .width('100%')
                }
                .layoutWeight(1)
                .alignItems(HorizontalAlign.Start)

                Text(bgLabelByKey(this.customBgKey))
                  .fontSize(14)
                  .fontColor('#FB7299')
              }
              .width('100%')
              .padding({ top: 14, bottom: 12 })
              .alignItems(VerticalAlign.Center)

              Divider()
                .color(dividerOf(this.customBgKey))
                .strokeWidth(1)

              Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.Start }) {
                ForEach(BG_THEMES, (theme: BgTheme) => {
                  Column({ space: 5 }) {
                    Column()
                      .width(30)
                      .height(30)
                      .borderRadius(15)
                      .backgroundColor(theme.color)
                      .border({
                        width: this.customBgKey === theme.key ? 2 : 1,
                        color: this.customBgKey === theme.key ? '#FB7299' : strokeOf(this.customBgKey)
                      })
                    Text(theme.label)
                      .fontSize(11)
                      .fontColor(this.customBgKey === theme.key ? '#FB7299' : fgMutedOf(this.customBgKey))
                  }
                  .padding({ top: 12, bottom: 12, right: 14 })
                  .onClick(() => {
                    this.applyBg(theme.key);
                  })
                }, (theme: BgTheme) => theme.key)
              }
              .width('100%')
            }
            .width('100%')
            .padding({ left: 16, right: 16 })
            .borderRadius(16)
            .backgroundColor(cardBgOf(this.customBgKey))

            Text('默认「原版深色」，关掉自定义后就是之前那个黑；其他颜色只换色不换纹理')
              .fontSize(12)
              .fontColor(fgSubOnBg(this.customBgKey))
              .width('100%')
              .margin({ top: 10, bottom: 18 })

            // ===== 播放 =====
            this.SectionTitle('播放')

            Column() {
              Row() {
                Column() {
                  Text('始终使用低分辨率观看')
                    .fontSize(17)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(fgCardOf(this.customBgKey))
                  Text('开启后所有视频默认 720P，仍可在视频详情或播放页单独改清晰度')
                    .fontSize(12)
                    .fontColor(fgCardSubOf(this.customBgKey))
                    .margin({ top: 4 })
                    .width('100%')
                }
                .layoutWeight(1)
                .alignItems(HorizontalAlign.Start)

                Toggle({ type: ToggleType.Switch, isOn: this.preferLowQuality })
                  .selectedColor('#FB7299')
                  .switchPointColor('#FFFFFF')
                  .onChange((isOn: boolean) => {
                    this.preferLowQuality = isOn;
                    this.toast(isOn ? '已默认 720P 播放' : '已恢复默认清晰度');
                  })
              }
              .width('100%')
              .padding({ top: 14, bottom: 14 })
              .alignItems(VerticalAlign.Center)

              Divider()
                .color(dividerOf(this.customBgKey))
                .strokeWidth(1)

              Row() {
                Column() {
                  Text('始终开启弹幕')
                    .fontSize(17)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(fgCardOf(this.customBgKey))
                  Text('关闭时播放自动不带弹幕；开启后始终开启，播放页弹幕按钮不可关')
                    .fontSize(12)
                    .fontColor(fgCardSubOf(this.customBgKey))
                    .margin({ top: 4 })
                    .width('100%')
                }
                .layoutWeight(1)
                .alignItems(HorizontalAlign.Start)

                Toggle({ type: ToggleType.Switch, isOn: this.alwaysDanmaku })
                  .selectedColor('#FB7299')
                  .switchPointColor('#FFFFFF')
                  .onChange((isOn: boolean) => {
                    this.alwaysDanmaku = isOn;
                    this.toast(isOn ? '已始终开启弹幕' : '弹幕恢复为手动开关');
                  })
              }
              .width('100%')
              .padding({ top: 14, bottom: 14 })
              .alignItems(VerticalAlign.Center)

              Divider()
                .color(dividerOf(this.customBgKey))
                .strokeWidth(1)

              Row() {
                Column() {
                  Text('永不记录历史记录')
                    .fontSize(17)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(fgCardOf(this.customBgKey))
                  Text('开启后看视频不再向服务器上报进度，也不会写入 B 站历史；网络差时更省流量')
                    .fontSize(12)
                    .fontColor(fgCardSubOf(this.customBgKey))
                    .margin({ top: 4 })
                    .width('100%')
                }
                .layoutWeight(1)
                .alignItems(HorizontalAlign.Start)

                Toggle({ type: ToggleType.Switch, isOn: this.neverRecordHistory })
                  .selectedColor('#FB7299')
                  .switchPointColor('#FFFFFF')
                  .onChange((isOn: boolean) => {
                    this.neverRecordHistory = isOn;
                    this.toast(isOn ? '已关闭历史记录上报' : '已恢复记录历史记录');
                  })
              }
              .width('100%')
              .padding({ top: 14, bottom: 14 })
              .alignItems(VerticalAlign.Center)
            }
            .width('100%')
            .padding({ left: 16, right: 16 })
            .borderRadius(16)
            .backgroundColor(cardBgOf(this.customBgKey))

            Text('关闭「永久记录」后，进度按 60 秒一次上报；暂停、缓冲、拖动时不会发请求')
              .fontSize(12)
              .fontColor(fgSubOnBg(this.customBgKey))
              .width('100%')
              .margin({ top: 10, bottom: 18 })

            // ===== 关于 =====
            this.SectionTitle('关于')

            Column() {
              Row() {
                Text('WitBili-OH')
                  .fontSize(17)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(fgCardOf(this.customBgKey))
                Blank()
                Text('二次分发版')
                  .fontSize(12)
                  .fontColor('#FB7299')
                  .padding({ left: 8, right: 8, top: 2, bottom: 2 })
                  .borderRadius(8)
                  .border({ width: 1, color: '#FB7299' })
              }
              .width('100%')
              .padding({ top: 14, bottom: 8 })
              .alignItems(VerticalAlign.Center)

              Text('此版本为 @0o0社区 基枫丹 的二次分发版本')
                .fontSize(13)
                .fontColor(fgCardOf(this.customBgKey))
                .width('100%')
                .margin({ bottom: 6 })

              Text('基于原作者 LecAfyc 的 WitBili-OH 修改分发，遵循 GPLv3 协议；' +
                '本版本与原作者无关，使用中遇到的问题请反馈给分发者，不要打扰原作者。')
                .fontSize(12)
                .fontColor(fgCardSubOf(this.customBgKey))
                .width('100%')
                .margin({ bottom: 14 })
            }
            .width('100%')
            .padding({ left: 16, right: 16 })
            .borderRadius(16)
            .backgroundColor(cardBgOf(this.customBgKey))

            Text('反馈渠道：@0o0社区 基枫丹')
              .fontSize(12)
              .fontColor(fgSubOnBg(this.customBgKey))
              .width('100%')
              .margin({ top: 10, bottom: 4 })
              .textAlign(TextAlign.Center)
          }
          .width('100%')
          .padding({ left: 16, right: 16, top: 8, bottom: 16 })
        }
        .width('100%')
        .height('100%')
        .scrollBar(BarState.Off)
      }
      .width('100%').height('100%')
    }
    .height('100%').width('100%')
    .backgroundImage(bgImageByKey(this.customBgKey))
    .backgroundImageSize(ImageSize.Cover)
    .hideBackButton(true).hideTitleBar(true)
  }
}
