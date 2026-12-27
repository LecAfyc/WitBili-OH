/**
 * 离线缓存
 *
 * 手表端没有「下载中心」这种东西，所以缓存完全在应用沙箱里：
 *   filesDir/offline/<key>/video.m4s
 *   filesDir/offline/<key>/audio.m4s
 *   filesDir/offline/index.json（清单）
 *
 * 只缓存 DASH 的两条流（视频 + 音频），播放时仍然走 ijk 双实例，
 * 所以音画同步、倍速这些逻辑和在线播放完全一致，只是把 URL 换成本地文件。
 *
 * 下载用 http 的流式接口 + 分块写文件，避免一次性把几百 MB 读进内存（手表内存很小）。
 */

import fs from '@ohos.file.fs';
import http from '@ohos.net.http';
import { common } from '@kit.AbilityKit';

/** 缓存清单里的一条 */
export class CacheEntry {
  /** 唯一键：源_epId或bvid_cid_qn */
  key: string = '';
  title: string = '';
  subTitle: string = '';
  cover: string = '';
  /** 清晰度名称，如 720P */
  qnName: string = '';
  qn: number = 0;
  /** 视频+音频总字节 */
  sizeBytes: number = 0;
  durationMs: number = 0;
  /** 'pgc' 番剧 / 'video' 普通稿件 */
  source: string = 'pgc';
  seasonId: number = 0;
  epId: number = 0;
  cid: number = 0;
  aid: number = 0;
  bvid: string = '';
  createdAt: number = 0;
}

/** 下载进度（内存态，不落盘） */
export class CacheProgress {
  key: string = '';
  /** idle / downloading / done / failed / canceled */
  state: string = 'idle';
  receivedBytes: number = 0;
  totalBytes: number = 0;
  message: string = '';
}

const UA: string = 'Mozilla/5.0 (Linux; HarmonyOS) AppleWebKit/537.36 (KHTML, like Gecko) '
  + 'Chrome/120.0.0.0 Safari/537.36';
const REFERER: string = 'https://www.bilibili.com';

class OfflineCacheManager {
  private baseDir: string = '';
  private indexFile: string = '';
  private entries: CacheEntry[] = [];
  private progressMap: Map<string, CacheProgress> = new Map<string, CacheProgress>();
  /** 正在跑的下载：key -> http 请求（用于取消） */
  private activeRequests: Map<string, http.HttpRequest> = new Map<string, http.HttpRequest>();
  /** 正在下载但还没写进清单的条目（用于「我的缓存」里显示进度） */
  private pendingEntries: Map<string, CacheEntry> = new Map<string, CacheEntry>();
  private canceledKeys: Set<string> = new Set<string>();

  /** 初始化，必须在页面里传 context 调一次（重复调用安全） */
  init(context: common.Context): void {
    if (this.baseDir !== '') {
      return;
    }
    this.baseDir = context.filesDir + '/offline';
    this.indexFile = this.baseDir + '/index.json';
    try {
      fs.mkdirSync(this.baseDir);
    } catch (_e) {
      // 目录已存在
    }
    this.loadIndex();
  }

  private loadIndex(): void {
    try {
      if (!fs.accessSync(this.indexFile)) {
        this.entries = [];
        return;
      }
      let text: string = fs.readTextSync(this.indexFile);
      if (text === '') {
        this.entries = [];
        return;
      }
      let arr: CacheEntry[] = JSON.parse(text) as CacheEntry[];
      this.entries = arr === null || arr === undefined ? [] : arr;
    } catch (e) {
      console.warn('[OfflineCache] 读清单失败: ' + String(e));
      this.entries = [];
    }
  }

  private saveIndex(): void {
    try {
      let text: string = JSON.stringify(this.entries);
      let file = fs.openSync(this.indexFile, fs.OpenMode.CREATE | fs.OpenMode.READ_WRITE | fs.OpenMode.TRUNC);
      fs.writeSync(file.fd, text);
      fs.closeSync(file);
    } catch (e) {
      console.error('[OfflineCache] 写清单失败: ' + String(e));
    }
  }

  /** 已缓存列表（新的在前） */
  list(): CacheEntry[] {
    let copy: CacheEntry[] = this.entries.slice();
    copy.sort((a: CacheEntry, b: CacheEntry) => b.createdAt - a.createdAt);
    return copy;
  }

  find(key: string): CacheEntry | null {
    for (let i: number = 0; i < this.entries.length; i++) {
      if (this.entries[i].key === key) {
        return this.entries[i];
      }
    }
    return null;
  }

  /** 正在下载的条目（还没进清单） */
  pendingList(): CacheEntry[] {
    let arr: CacheEntry[] = [];
    this.pendingEntries.forEach((v: CacheEntry) => {
      if (this.progressOf(v.key).state === 'downloading') {
        arr.push(v);
      }
    });
    return arr;
  }

  progressOf(key: string): CacheProgress {
    let p: CacheProgress | undefined = this.progressMap.get(key);
    if (p === undefined) {
      let empty: CacheProgress = new CacheProgress();
      empty.key = key;
      return empty;
    }
    return p;
  }

  isDownloading(key: string): boolean {
    let p: CacheProgress | undefined = this.progressMap.get(key);
    return p !== undefined && p.state === 'downloading';
  }

  private dirOf(key: string): string {
    return this.baseDir + '/' + key;
  }

  videoPathOf(key: string): string {
    return this.dirOf(key) + '/video.m4s';
  }

  audioPathOf(key: string): string {
    return this.dirOf(key) + '/audio.m4s';
  }

  private setProgress(key: string, progress: CacheProgress): void {
    this.progressMap.set(key, progress);
  }

  /** 取消下载（会删掉半成品） */
  cancel(key: string): void {
    this.canceledKeys.add(key);
    let req: http.HttpRequest | undefined = this.activeRequests.get(key);
    if (req !== undefined) {
      try {
        req.destroy();
      } catch (_e) { /* ignore */ }
    }
    let p: CacheProgress = this.progressOf(key);
    p.state = 'canceled';
    p.message = '已取消';
    this.setProgress(key, p);
    this.removeFiles(key);
  }

  /**
   * 下载一集。
   *
   * @param entry 清单信息（key / 标题 / 清晰度等）
   * @param videoUrl 视频流地址
   * @param audioUrl 音频流地址（可为空，空则按 MP4 单流处理）
   */
  async download(entry: CacheEntry, videoUrl: string, audioUrl: string): Promise<boolean> {
    if (entry.key === '' || videoUrl === '') {
      return false;
    }
    if (this.isDownloading(entry.key)) {
      return false;
    }
    this.canceledKeys.delete(entry.key);

    let dir: string = this.dirOf(entry.key);
    try {
      fs.mkdirSync(dir);
    } catch (_e) { /* 已存在 */ }

    let progress: CacheProgress = new CacheProgress();
    progress.key = entry.key;
    progress.state = 'downloading';
    progress.message = '准备中';
    this.setProgress(entry.key, progress);
    this.pendingEntries.set(entry.key, entry);

    let videoPath: string = this.videoPathOf(entry.key);
    let audioPath: string = this.audioPathOf(entry.key);

    try {
      // 视频占 0~88%，音频占 88~100%
      progress.message = '下载视频流';
      this.setProgress(entry.key, progress);
      await this.downloadToFile(entry.key, videoUrl, videoPath, (received: number, total: number) => {
        progress.receivedBytes = received;
        progress.totalBytes = Math.floor(total / 0.88);
        this.setProgress(entry.key, progress);
      });

      if (this.canceledKeys.has(entry.key)) {
        return false;
      }

      if (audioUrl !== '') {
        progress.message = '下载音频流';
        this.setProgress(entry.key, progress);
        let videoSize: number = this.fileSize(videoPath);
        await this.downloadToFile(entry.key, audioUrl, audioPath, (received: number, total: number) => {
          progress.receivedBytes = videoSize + received;
          progress.totalBytes = videoSize + total;
          this.setProgress(entry.key, progress);
        });
      }

      if (this.canceledKeys.has(entry.key)) {
        return false;
      }

      let finalSize: number = this.fileSize(videoPath);
      if (audioUrl !== '') {
        finalSize += this.fileSize(audioPath);
      }
      if (finalSize <= 0) {
        throw new Error('文件为空');
      }

      entry.sizeBytes = finalSize;
      entry.createdAt = Date.now();
      // 同 key 覆盖旧记录
      this.entries = this.entries.filter((e: CacheEntry) => e.key !== entry.key);
      this.entries.push(entry);
      this.saveIndex();

      progress.receivedBytes = finalSize;
      progress.totalBytes = finalSize;
      progress.state = 'done';
      progress.message = '已缓存';
      this.setProgress(entry.key, progress);
      return true;
    } catch (e) {
      if (this.canceledKeys.has(entry.key)) {
        progress.state = 'canceled';
        progress.message = '已取消';
      } else {
        progress.state = 'failed';
        progress.message = '下载失败: ' + (e instanceof Error ? e.message : String(e));
        console.error('[OfflineCache] ' + entry.key + ' ' + progress.message);
      }
      this.setProgress(entry.key, progress);
      this.removeFiles(entry.key);
      return false;
    } finally {
      this.activeRequests.delete(entry.key);
      this.pendingEntries.delete(entry.key);
    }
  }

  /** 删除一集缓存（含清单记录） */
  remove(key: string): void {
    this.cancel(key);
    this.progressMap.delete(key);
    this.entries = this.entries.filter((e: CacheEntry) => e.key !== key);
    this.saveIndex();
    this.removeFiles(key);
  }

  private removeFiles(key: string): void {
    let dir: string = this.dirOf(key);
    try {
      if (fs.accessSync(dir)) {
        fs.rmdirSync(dir);
      }
    } catch (e) {
      console.warn('[OfflineCache] 删除目录失败: ' + String(e));
    }
  }

  private fileSize(path: string): number {
    try {
      if (!fs.accessSync(path)) {
        return 0;
      }
      return fs.statSync(path).size;
    } catch (_e) {
      return 0;
    }
  }

  /**
   * 把一条流下载到指定文件。
   * 用 requestInStream 分块收数据，边收边写，内存占用固定。
   */
  private downloadToFile(key: string, url: string, destPath: string, onBytes: (received: number, total: number) => void): Promise<void> {
    return new Promise<void>((resolve: (v: void) => void, reject: (e: Error) => void) => {
      let req: http.HttpRequest = http.createHttp();
      this.activeRequests.set(key, req);

      let fd: number = -1;
      let received: number = 0;
      let total: number = 0;
      let closed: boolean = false;

      const closeFd = () => {
        if (fd >= 0 && !closed) {
          closed = true;
          try {
            fs.closeSync(fd);
          } catch (_e) { /* ignore */ }
        }
      };

      try {
        let file = fs.openSync(destPath, fs.OpenMode.CREATE | fs.OpenMode.READ_WRITE | fs.OpenMode.TRUNC);
        fd = file.fd;
      } catch (e) {
        req.destroy();
        reject(new Error('无法创建文件'));
        return;
      }

      let header: Record<string, string> = {
        'Referer': REFERER,
        'User-Agent': UA,
        'Accept': '*/*',
        'Accept-Encoding': 'identity'
      };

      req.on('headersReceive', (headers: Object) => {
        try {
          let map: Record<string, Object> = headers as Record<string, Object>;
          let cl: Object | undefined = map['content-length'];
          if (cl !== undefined && cl !== null) {
            total = Number(cl.toString());
          }
        } catch (_e) { /* ignore */ }
      });

      req.on('dataReceive', (data: ArrayBuffer) => {
        if (this.canceledKeys.has(key)) {
          return;
        }
        try {
          if (fd >= 0 && data !== undefined && data.byteLength > 0) {
            fs.writeSync(fd, data);
            received += data.byteLength;
            onBytes(received, total > 0 ? total : 0);
          }
        } catch (e) {
          console.error('[OfflineCache] 写文件失败: ' + String(e));
        }
      });

      req.requestInStream(url, {
        method: http.RequestMethod.GET,
        header: header,
        connectTimeout: 30000,
        readTimeout: 0,
        expectDataType: http.HttpDataType.ARRAY_BUFFER
      }, (err: Error, code: http.ResponseCode | number) => {
        closeFd();
        if (this.canceledKeys.has(key)) {
          reject(new Error('已取消'));
          return;
        }
        if (err !== undefined && err !== null) {
          reject(new Error('网络异常'));
          return;
        }
        if (code !== 200 && code !== 206) {
          reject(new Error('HTTP ' + code));
          return;
        }
        resolve();
      });
    });
  }
}

export const offlineCache: OfflineCacheManager = new OfflineCacheManager();
