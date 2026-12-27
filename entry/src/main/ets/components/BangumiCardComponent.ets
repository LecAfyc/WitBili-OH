/**
 * 番剧卡片组件（放送表 / 搜索结果共用）
 */

import { BangumiCard } from '../model/Bangumi';

@Component
export struct BangumiCardComponent {
  @Prop card: BangumiCard;
  @Consume('pageStack') pageStack: NavPathStack;

  build() {
    Row() {
      Stack() {
        Image(this.card.cover)
          .width('100%')
          .height(57)
          .objectFit(ImageFit.Cover)
          .borderRadius(6)
          .alt($r('app.media.placeholder'))
        if (this.card.badge) {
          Text(this.card.badge)
            .fontSize(8)
            .fontColor('#FFFFFF')
            .backgroundColor('#FB7299')
            .padding({ left: 4, right: 4, top: 1, bottom: 1 })
            .borderRadius(3)
            .position({ x: 3, y: 3 })
        }
      }
      .width('41%')
      .height(57)
      .align(Alignment.TopStart)

      Column() {
        Text(this.card.title)
          .fontSize(11)
          .fontColor('#EEEEEE')
          .fontWeight(FontWeight.Medium)
          .lineHeight(18)
          .maxLines(3)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
          .textAlign(TextAlign.Start)
        Blank()
        Text(this.card.subtitle)
          .fontSize(9)
          .fontColor('#999999')
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
          .textAlign(TextAlign.Start)
      }
      .height(70)
      .padding({ left: 8 })
      .layoutWeight(1)
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
    .padding(8)
    .backgroundColor('rgba(22,22,22,0.8)')
    .borderRadius(10)
    .onClick(() => {
      console.info('[BangumiCard] 点击: seasonId=' + this.card.seasonId, this.card.title);
      this.pageStack.pushPath({ name: 'BangumiDetail', param: this.card.seasonId.toString() });
    })
  }
}
