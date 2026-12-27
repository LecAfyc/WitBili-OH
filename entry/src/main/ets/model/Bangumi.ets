/**
 * 番剧（PGC）数据模型
 *
 * 字段均对应 B 站官方接口返回：
 * - 剧集时间表：/pgc/web/timeline
 * - 剧集详情：  /pgc/view/web/season
 * - 播放地址：  /pgc/player/web/playurl
 */

/** 单集信息（含服务端下发的权限/标识字段） */
export class BangumiEpisode {
  /** 剧集 ep_id（PGC 播放地址入参） */
  epId: number = 0;
  /** 稿件 aid（兼容稿件链路） */
  aid: number = 0;
  /** 稿件 bvid（兼容稿件链路） */
  bvid: string = '';
  /** 稿件 cid（弹幕 / 播放地址入参） */
  cid: number = 0;
  /** 单集封面 */
  cover: string = '';
  /** 时长（毫秒） */
  duration: number = 0;
  /** 集数序号文本，如 "1" */
  title: string = '';
  /** 副标题（单集标题） */
  longTitle: string = '';
  /** 完整展示名，如 "第1话 轻松烘焙" */
  showTitle: string = '';
  /** 服务端下发的角标文本，如 "大会员" / "预告" / "限免"，可能为空 */
  badge: string = '';
  /** 角标类型（0 无 / 1 大会员等，以服务端为准） */
  badgeType: number = 0;
  /** 发布时间戳（秒） */
  pubTime: number = 0;
  /** 单集状态（0 未上线 / 2 可播，以服务端为准） */
  status: number = 0;
  /** 辅助说明，如 "已观看89万次" */
  subtitle: string = '';
  /** 是否为预告 / 试看 */
  isPreview: boolean = false;
  /** 是否支持承包（服务端 rights.allow_bp） */
  allowBp: number = 0;

  constructor(epId?: number, cid?: number) {
    if (epId !== undefined) {
      this.epId = epId;
    }
    if (cid !== undefined) {
      this.cid = cid;
    }
  }
}

/** 番剧剧集（整部）信息 */
export class BangumiSeason {
  seasonId: number = 0;
  title: string = '';
  cover: string = '';
  /** 题材标签，如 ["原创", "少儿"] */
  styles: string[] = [];
  /** 简介 / 点评 */
  evaluate: string = '';
  /** 追番展示文案，如 "4.8万系列追番" */
  followText: string = '';
  /** 播放量 */
  views: number = 0;
  /** 最新话说明，如 "已完结, 全20话" */
  latestDesc: string = '';
  /** 总话数 */
  total: number = 0;
  /** 整部是否可看（服务端 rights.can_watch） */
  canWatch: number = 1;
  /** 整部是否为预告 / 试看（服务端 rights.is_preview） */
  isPreview: boolean = false;
  episodes: BangumiEpisode[] = [];
}

/** 番剧卡片（时间表 / 推荐流入口使用） */
export class BangumiCard {
  seasonId: number = 0;
  epId: number = 0;
  title: string = '';
  cover: string = '';
  badge: string = '';
  /** 辅助说明，如 "第15话~第16话" / "已观看89万次" */
  subtitle: string = '';
  pubTime: number = 0;
}

/** 当前账号会员状态（来自 nav 接口） */
export interface VipStatus {
  isLogin: boolean;
  vipStatus: number;
  vipType: number;
  isVip: boolean;
}

/** 播放权限判定结果（仅依据服务端下发的标识，不做任何破解） */
export interface AccessDecision {
  allowed: boolean;
  reason: string;
}
