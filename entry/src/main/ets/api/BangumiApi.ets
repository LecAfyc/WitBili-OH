/**
 * 番剧（PGC）API
 *
 * 权限合规说明：
 * - 本模块只读取 B 站官方接口下发的角标（badge）、rights、会员状态等标识做门禁；
 * - 大会员专享 / 未购买 / 受限单集，非对应身份账号不发起播放，更不做破解或伪造；
 * - 最终是否可播仍以 PGC playurl 服务端返回为准（见 VideoStreamApi.getPgDashPlayUrl）。
 */

import { ApiResponse, httpGet, decodeHTML } from './CommonApi';
import {
  BangumiCard,
  BangumiEpisode,
  BangumiSeason,
  VipStatus,
  AccessDecision
} from '../model/Bangumi';

// ===== 工具 =====

function safeStr(val: Object | undefined | null, fallback: string): string {
  if (val === undefined || val === null) {
    return fallback;
  }
  return String(val);
}

function safeNum(val: Object | undefined | null, fallback: number): number {
  if (val === undefined || val === null) {
    return fallback;
  }
  if (typeof val === 'number') {
    return val;
  }
  let n: number = Number(val);
  return isNaN(n) ? fallback : n;
}

// ===== 番剧时间表（追番放送表） =====

/**
 * 获取近期番剧放送时间表
 * GET https://api.bilibili.com/pgc/web/timeline?types=1&before=6&after=6
 *
 * @returns 按天聚合后的番剧卡片（每集一条）
 */
export async function getBangumiTimeline(): Promise<BangumiCard[]> {
  let url: string = 'https://api.bilibili.com/pgc/web/timeline?types=1&before=6&after=6';
  let resp: ApiResponse = await httpGet(url, { logTag: '[BangumiApi]' });
  if (resp.code !== 0 || !resp.data) {
    console.warn('[BangumiApi] 时间表获取失败: code=' + resp.code + ' msg=' + resp.message);
    return [];
  }

  let raw: Object | null = resp.data;
  let resultArr: Object[] | undefined;
  if (Array.isArray(raw)) {
    resultArr = raw;
  } else if (raw) {
    let dataObj: Record<string, Object> = raw as Record<string, Object>;
    resultArr = dataObj['result'] as Object[] | undefined;
  }
  if (!resultArr || resultArr.length === 0) {
    return [];
  }

  let cards: BangumiCard[] = [];
  for (let i: number = 0; i < resultArr.length; i++) {
    let day: Record<string, Object> = resultArr[i] as Record<string, Object>;
    let eps: Object[] | undefined = day['episodes'] as Object[] | undefined;
    if (!eps) {
      continue;
    }
    for (let j: number = 0; j < eps.length; j++) {
      let item: Record<string, Object> = eps[j] as Record<string, Object>;
      let seasonId: number = safeNum(item['season_id'], 0);
      let epId: number = safeNum(item['episode_id'], 0);
      if (seasonId <= 0) {
        continue;
      }
      let card: BangumiCard = new BangumiCard();
      card.seasonId = seasonId;
      card.epId = epId;
      card.title = decodeHTML(safeStr(item['title'], ''));
      card.cover = safeStr(item['cover'], '');
      card.subtitle = safeStr(item['pub_index'], '') || safeStr(item['subtitle'], '');
      card.pubTime = safeNum(item['pub_ts'], 0);
      let iconFont: Record<string, Object> | undefined = item['icon_font'] as Record<string, Object>;
      if (iconFont) {
        card.badge = safeStr(iconFont['text'], '');
      }
      cards.push(card);
    }
  }
  console.info('[BangumiApi] 时间表条目数: ' + cards.length);
  return cards;
}

// ===== 剧集详情 =====

/** 解析单集 */
function parseEpisode(raw: Record<string, Object>): BangumiEpisode {
  let ep: BangumiEpisode = new BangumiEpisode();
  ep.epId = safeNum(raw['ep_id'], 0) || safeNum(raw['id'], 0);
  ep.aid = safeNum(raw['aid'], 0);
  ep.bvid = safeStr(raw['bvid'], '');
  ep.cid = safeNum(raw['cid'], 0);
  ep.cover = safeStr(raw['cover'], '');
  ep.duration = safeNum(raw['duration'], 0);
  ep.title = safeStr(raw['title'], '');
  ep.longTitle = decodeHTML(safeStr(raw['long_title'], ''));
  ep.showTitle = decodeHTML(safeStr(raw['show_title'], '') || safeStr(raw['share_copy'], ''));
  ep.badge = safeStr(raw['badge'], '');
  ep.badgeType = safeNum(raw['badge_type'], 0);
  ep.pubTime = safeNum(raw['pub_time'], 0);
  ep.status = safeNum(raw['status'], 0);
  ep.subtitle = safeStr(raw['subtitle'], '');

  let badgeInfo: Record<string, Object> | undefined = raw['badge_info'] as Record<string, Object>;
  if (badgeInfo && !ep.badge) {
    ep.badge = safeStr(badgeInfo['text'], '');
  }

  let rights: Record<string, Object> | undefined = raw['rights'] as Record<string, Object>;
  if (rights) {
    ep.allowBp = safeNum(rights['allow_bp'], 0);
  }
  ep.isPreview = safeNum(raw['is_preview'], 0) === 1;
  return ep;
}

/**
 * 获取番剧剧集详情（含单集列表与服务端权限标识）
 * GET https://api.bilibili.com/pgc/view/web/season?season_id=
 */
export async function getSeasonDetail(seasonId: number): Promise<BangumiSeason> {
  let url: string = 'https://api.bilibili.com/pgc/view/web/season?season_id=' + seasonId.toString();
  let resp: ApiResponse = await httpGet(url, { logTag: '[BangumiApi]' });
  if (resp.code !== 0 || !resp.data) {
    throw new Error('获取番剧详情失败: code=' + resp.code + ' msg=' + resp.message);
  }

  let d: Record<string, Object> = resp.data as Record<string, Object>;
  let season: BangumiSeason = new BangumiSeason();
  season.seasonId = safeNum(d['season_id'], seasonId);
  season.title = decodeHTML(safeStr(d['title'], ''));
  season.cover = safeStr(d['cover'], '');
  season.evaluate = decodeHTML(safeStr(d['evaluate'], '') || safeStr(d['desc'], ''));
  season.total = safeNum(d['total'], 0);

  // 题材标签
  let stylesRaw: Object[] | undefined = d['styles'] as Object[] | undefined;
  if (stylesRaw) {
    for (let i: number = 0; i < stylesRaw.length; i++) {
      let s: string = safeStr(stylesRaw[i], '');
      if (s) {
        season.styles.push(s);
      }
    }
  }

  // 统计信息
  let stat: Record<string, Object> | undefined = d['stat'] as Record<string, Object>;
  if (stat) {
    season.views = safeNum(stat['views'], 0);
    season.followText = safeStr(stat['follow_text'], '');
  }

  // 最新话说明
  let newEp: Record<string, Object> | undefined = d['new_ep'] as Record<string, Object>;
  if (newEp) {
    season.latestDesc = safeStr(newEp['desc'], '');
  }

  // 整部权限标识
  let rights: Record<string, Object> | undefined = d['rights'] as Record<string, Object>;
  if (rights) {
    season.canWatch = safeNum(rights['can_watch'], 1);
    season.isPreview = safeNum(rights['is_preview'], 0) === 1;
  }

  // 单集列表
  let epsRaw: Object[] | undefined = d['episodes'] as Object[] | undefined;
  if (epsRaw) {
    for (let i: number = 0; i < epsRaw.length; i++) {
      season.episodes.push(parseEpisode(epsRaw[i] as Record<string, Object>));
    }
  }

  console.info('[BangumiApi] 剧集: ' + season.title + ' 单集数=' + season.episodes.length);
  return season;
}

// ===== 会员状态 =====

/**
 * 查询当前账号会员状态
 * GET https://api.bilibili.com/x/web-interface/nav
 *
 * vipStatus: 0 非大会员 / 1 大会员；vipType: 0 无 / 1 月度 / 2 年度（以服务端为准）
 */
export async function getCurrentVipStatus(): Promise<VipStatus> {
  let fallback: VipStatus = { isLogin: false, vipStatus: 0, vipType: 0, isVip: false };
  try {
    let resp: ApiResponse = await httpGet('https://api.bilibili.com/x/web-interface/nav',
      { logTag: '[BangumiApi]' });
    if (resp.code !== 0 || !resp.data) {
      return fallback;
    }
    let d: Record<string, Object> = resp.data as Record<string, Object>;
    let isLogin: boolean = (d['isLogin'] as boolean) ?? false;
    let vipStatus: number = safeNum(d['vipStatus'], 0);
    let vipType: number = safeNum(d['vipType'], 0);
    let isVip: boolean = isLogin && vipStatus === 1 && vipType > 0;
    return { isLogin: isLogin, vipStatus: vipStatus, vipType: vipType, isVip: isVip };
  } catch (e) {
    console.warn('[BangumiApi] 会员状态查询异常: ' + String(e));
    return fallback;
  }
}

// ===== 权限判定（客户端门禁，不绕过服务端限制） =====

/** 判断单集是否为大会员专享（依据服务端 badge / badge_type） */
function isVipOnlyEpisode(ep: BangumiEpisode): boolean {
  if (ep.badge) {
    if (ep.badge.indexOf('大会员') >= 0 || ep.badge.indexOf('VIP') >= 0
      || ep.badge.indexOf('vip') >= 0) {
      return true;
    }
  }
  // badge_type=1 通常对应大会员角标；仅在 badge 未标注时作为辅助判断
  if (!ep.badge && ep.badgeType === 1) {
    return true;
  }
  return false;
}

/**
 * 播放前权限判定
 *
 * 规则（保守、只认官方标识）：
 * 1. 未上线单集（status=0）禁止播放；
 * 2. 大会员专享单集：仅大会员账号可播，否则拦截并提示；
 * 3. 其余单集放行，最终以 PGC playurl 服务端返回为准。
 */
export function evaluateEpisodeAccess(ep: BangumiEpisode, vip: VipStatus): AccessDecision {
  if (ep.status === 0) {
    return { allowed: false, reason: '该集尚未更新' };
  }
  if (isVipOnlyEpisode(ep) && !vip.isVip) {
    return { allowed: false, reason: '本集为大会员专享，当前账号无权限观看' };
  }
  return { allowed: true, reason: '' };
}
