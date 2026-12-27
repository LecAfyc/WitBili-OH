/**
 * 登录页面（NavDestination）
 *
 * 两种登录方式：
 *   1. 扫码登录：官方 qrcode 接口 + 轮询
 *   2. 电脑版登录：内嵌官方桌面网页版登录页（桌面 UA）。
 *      桌面版默认提供扫码入口，可完全绕开极验人机校验；仍需人机校验时，
 *      一旦识别到极验弹窗，自动把页面其余文字全部隐藏、只把验证图层放大铺满屏幕，
 *      点选目标更大更好点。登录成功后取回 Cookie 写入本地登录态。
 *
 * 返回按钮逻辑：
 *   页面栈内只有本页 → 回到推荐页
 *   页面栈内有多页   → pop() 出栈
 */

import {
  checkCookies,
  generateQRCode,
  pollLoginState,
  saveLoginCookies,
  restoreCookiesFromStorage,
  requestSSOs,
  importWebLoginCookies,
  PollResult
} from '../api/LoginApi';
import { webview } from '@kit.ArkWeb';

const POLL_INTERVAL: number = 2000;
const QR_EXPIRE_MS: number = 180000;
const COOKIE_POLL_INTERVAL: number = 1500;
/** 电脑版（桌面网页版）登录页地址 */
const WEB_LOGIN_URL: string =
  'https://passport.bilibili.com/login?gourl=https%3A%2F%2Fwww.bilibili.com';
const COOKIE_CHECK_URLS: string[] = ['https://www.bilibili.com', 'https://passport.bilibili.com'];

/**
 * 内嵌登录页的 UA：伪装成桌面 Chrome。
 * 电脑版登录页默认带扫码登录，扫码可完全绕开极验人机校验；
 * 同时桌面排版下表单 / 按钮的点击区域比 H5 移动版更大。
 */
const DESKTOP_UA: string =
  'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) ' +
  'Chrome/126.0.0.0 Safari/537.36';

/**
 * 强制页面按 CSS 布局宽度排版，再由内核整体缩放贴合屏幕。
 * 电脑版页面按 ~980px 桌面宽度排版，手表上整体缩到 24% 根本看不清；
 * 固定 460px 布局宽度可让登录卡片基本铺满屏幕。
 */
const WEB_LAYOUT_WIDTH: number = 460;

/** 手动「放大」时使用的布局宽度（460 → 300，约 1.5 倍） */
const ZOOM_LAYOUT_WIDTH: number = 300;

@Component
export struct LoginPage {
  @Consume('pageStack') pageStack: NavPathStack;
  @State mode: string = 'qr';           // 'qr' | 'web'
  @State qrUrl: string = '';
  @State statusText: string = '获取二维码中...';
  @State isScanning: boolean = false;
  @State isExpired: boolean = false;
  @State isSuccess: boolean = false;
  @State smsText: string = '电脑版登录，可直接扫码';
  private qrcodeKey: string = '';
  private timerId: number = -1;
  private smsTimerId: number = -1;
  private startTime: number = 0;
  private webController: webview.WebviewController = new webview.WebviewController();
  private completing: boolean = false;
  private pageReady: boolean = false;
  private promptNotified: boolean = false;
  /** 当前注入的 CSS 布局宽度：460 为常规排版，300 为手动放大 */
  private viewWidth: number = WEB_LAYOUT_WIDTH;
  /** 是否处于手动放大态（参与渲染，按钮文案依赖它） */
  @State captchaZoomed: boolean = false;
  /** 验证弹窗是否已进入「只显示验证图层」的隔离态 */
  @State captchaIsolated: boolean = false;
  /** 验证结束后连续多少次读不到弹窗文案 */
  private captchaMissCount: number = 0;

  aboutToAppear(): void {
    this.startQRLogin();
  }

  aboutToDisappear(): void {
    this.stopPolling();
    this.stopSmsPolling();
  }

  build() {
    NavDestination() {
      Column() {
        this.ModeBar()

        if (this.mode === 'qr') {
          this.QrContent()
        } else {
          this.SmsContent()
        }
      }
      .width('100%')
      .height('100%')
    }
    .width('100%')
    .height('100%')
    .hideBackButton(true)
    .hideTitleBar(true)
  }

  // ===== 顶部方式切换 =====

  @Builder
  ModeBar() {
    Row({ space: 8 }) {
      Text('扫码登录')
        .fontSize(14)
        .fontColor(this.mode === 'qr' ? '#FFFFFF' : '#999999')
        .fontWeight(this.mode === 'qr' ? FontWeight.Medium : FontWeight.Normal)
        .textAlign(TextAlign.Center)
        .layoutWeight(1)
        .padding({ top: 8, bottom: 8 })
        .borderRadius(16)
        .backgroundColor(this.mode === 'qr' ? '#FB7299' : '#2A2A2A')
        .onClick(() => {
          this.switchMode('qr');
        })

      Text('电脑版登录')
        .fontSize(14)
        .fontColor(this.mode === 'web' ? '#FFFFFF' : '#999999')
        .fontWeight(this.mode === 'web' ? FontWeight.Medium : FontWeight.Normal)
        .textAlign(TextAlign.Center)
        .layoutWeight(1)
        .padding({ top: 8, bottom: 8 })
        .borderRadius(16)
        .backgroundColor(this.mode === 'web' ? '#FB7299' : '#2A2A2A')
        .onClick(() => {
          this.switchMode('web');
        })
    }
    .width('90%')
    .margin({ top: 10, bottom: 8 })
  }

  // ===== 扫码登录 =====

  @Builder
  QrContent() {
    List() {
      ListItem() {
        Stack() {
          if (this.qrUrl) {
            QRCode(this.qrUrl)
              .width(150)
              .height(150)
              .backgroundColor('#FFFFFF')
          } else {
            LoadingProgress().width(36).height(36).color('#FB7299')
          }

          if (this.isSuccess) {
            Column() {
              Text('✓').fontSize(64).fontColor('#FB7299').fontWeight(FontWeight.Bold)
              Text('登录成功，即将返回').fontSize(16).fontColor('#FFFFFF').margin({ top: 8 })
            }
            .width(200)
            .height(200)
            .justifyContent(FlexAlign.Center)
            .alignItems(HorizontalAlign.Center)
            .backgroundColor('#CC000000')
            .borderRadius(12)
          }
        }
        .width('100%').height(170)
        .align(Alignment.Center)
        .margin({ bottom: 4 })
      }
      .align(Alignment.Center)

      ListItem() {
        Text(this.statusText)
          .fontSize(13)
          .fontColor('#999999')
          .width('100%')
          .textAlign(TextAlign.Center)
          .margin({ bottom: 4 })
          .onClick(() => {
            if (this.isExpired) {
              this.refreshQR();
            }
          })
      }
      .align(Alignment.Center)

      ListItem() {
        Row() {
          Button('返回')
            .fontSize(14)
            .fontColor('#999999')
            .backgroundColor('#2A2A2A')
            .borderRadius(20)
            .width(80)
            .height(36)
            .onClick(() => {
              this.exitLogin();
            })
        }
        .width('100%')
        .justifyContent(FlexAlign.Center)
      }
      .align(Alignment.Center)
    }
    .width('100%')
    .layoutWeight(1)
    .focusable(true)
    .focusOnTouch(true)
    .defaultFocus(true)
  }

  // ===== 电脑版网页登录 =====

  @Builder
  SmsContent() {
    Column() {
      Text(this.smsText)
        .fontSize(12)
        .fontColor('#999999')
        .width('100%')
        .textAlign(TextAlign.Center)
        .padding({ left: 8, right: 8, bottom: 4 })

      if (this.isSuccess) {
        Column() {
          Text('✓').fontSize(48).fontColor('#FB7299').fontWeight(FontWeight.Bold)
          Text('登录成功').fontSize(15).fontColor('#FFFFFF').margin({ top: 6 })
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
        .alignItems(HorizontalAlign.Center)
        .backgroundColor('#11000000')
      } else {
        Web({ src: WEB_LOGIN_URL, controller: this.webController })
          .width('100%')
          .layoutWeight(1)
          .javaScriptAccess(true)
          .domStorageAccess(true)
          .databaseAccess(true)
          .zoomAccess(true)
          .metaViewport(true)
          .mixedMode(MixedMode.Compatible)
          .overScrollMode(OverScrollMode.NEVER)
          .darkMode(WebDarkMode.Off)
          .onControllerAttached(() => {
            try {
              this.webController.setCustomUserAgent(DESKTOP_UA);
            } catch (e) {
              console.warn('[Login] 设置 UA 失败:', JSON.stringify(e));
            }
          })
          .onPageEnd(() => {
            this.fitPage();
            this.checkWebLogin();
          })
      }

      Row({ space: 8 }) {
        Button(this.captchaIsolated ? '还原页面' : (this.captchaZoomed ? '还原' : '放大'))
          .fontSize(13)
          .fontColor((this.captchaZoomed || this.captchaIsolated) ? '#FB7299' : '#999999')
          .backgroundColor('#2A2A2A')
          .borderRadius(20)
          .width(80)
          .height(36)
          .onClick(() => {
            if (this.captchaIsolated) {
              // 手动退出「只显示验证图层」：还原页面，手机号不会丢
              this.toggleCaptchaLayer();
            } else {
              this.toggleCaptchaZoom();
            }
          })

        Button('刷新')
          .fontSize(14)
          .fontColor('#999999')
          .backgroundColor('#2A2A2A')
          .borderRadius(20)
          .width(72)
          .height(36)
          .onClick(() => {
            this.reloadPage();
          })

        Button('返回')
          .fontSize(14)
          .fontColor('#999999')
          .backgroundColor('#2A2A2A')
          .borderRadius(20)
          .width(72)
          .height(36)
          .onClick(() => {
            this.exitLogin();
          })
      }
      .width('100%')
      .justifyContent(FlexAlign.Center)
      .padding({ top: 6, bottom: 6 })
    }
    .width('100%')
    .layoutWeight(1)
    .padding({ left: 6, right: 6 })
  }

  // ===== 模式切换 =====

  private switchMode(target: string): void {
    if (this.mode === target || this.isSuccess) {
      return;
    }
    this.mode = target;
    if (target === 'web') {
      // 进入电脑版登录：停止扫码轮询，开始轮询登录态
      this.stopPolling();
      this.startCookiePolling();
    } else {
      this.stopSmsPolling();
      if (this.qrUrl) {
        this.statusText = '请使用 B 站扫码';
        this.startTime = Date.now();
        this.startPolling();
      } else {
        this.startQRLogin();
      }
    }
  }

  // ===== 电脑版登录：登录态轮询 =====

  private startCookiePolling(): void {
    this.stopSmsPolling();
    let tick: () => void = () => {
      if (this.mode !== 'web' || this.isSuccess) {
        return;
      }
      this.checkWebLogin();
      this.detectWebPrompt();
      this.smsTimerId = setTimeout(tick, COOKIE_POLL_INTERVAL);
    };
    this.smsTimerId = setTimeout(tick, COOKIE_POLL_INTERVAL);
  }

  private stopSmsPolling(): void {
    if (this.smsTimerId !== -1) {
      clearTimeout(this.smsTimerId);
      this.smsTimerId = -1;
    }
  }

  /** 检查 WebView 中是否已产生登录态，有则回填并结束流程 */
  private async checkWebLogin(): Promise<void> {
    if (this.isSuccess || this.completing) {
      return;
    }
    try {
      let raw: string = '';
      for (let i: number = 0; i < COOKIE_CHECK_URLS.length; i++) {
        try {
          let part: string = await webview.WebCookieManager.fetchCookie(COOKIE_CHECK_URLS[i]);
          if (part && part.length > 0) {
            raw = raw.length > 0 ? (raw + '; ' + part) : part;
          }
        } catch (e2) {
          console.debug('[Login] 读取 ' + COOKIE_CHECK_URLS[i] + ' 的 Cookie 失败');
        }
      }

      if (!raw || raw.indexOf('SESSDATA=') < 0) {
        return;
      }

      this.completing = true;
      let ok: boolean = importWebLoginCookies(raw);
      if (!ok) {
        this.completing = false;
        return;
      }

      this.isSuccess = true;
      this.smsText = '登录成功';
      this.stopSmsPolling();

      requestSSOs().then(() => {
        console.info('[Login] 验证码登录 SSO 扩散完成');
      }).catch((e: Error) => {
        console.warn('[Login] 验证码登录 SSO 扩散异常:', JSON.stringify(e));
      });

      setTimeout(() => {
        this.pageStack.pop();
      }, 900);
    } catch (e) {
      console.warn('[Login] checkWebLogin 异常:', JSON.stringify(e));
    }
  }

  /**
   * 页面适配：把视口宽度固定为指定 CSS 布局宽度，由内核整体缩放到屏幕宽度。
   * 布局宽度越小，元素在屏幕上越大：常规 460，手动放大 300。
   * 电脑版页面按桌面宽度排版，横向会超出屏幕，这里自动把滚动位置对准页面中缝，
   * 让登录卡片直接落在视野里，用户可再横向拖动。
   */
  private async fitPage(): Promise<void> {
    let w: string = this.viewWidth.toString();
    let scrollTop: string = this.captchaZoomed ? '' :
      'try{var sw=document.documentElement.scrollWidth||0;var iw=window.innerWidth||0;' +
      'window.scrollTo(sw>iw?(sw-iw)/2:0,0);}catch(e){}';
    let script: string =
      '(function(){try{' +
      'var W=' + w + ';' +
      'var vw=window.innerWidth||W;' +
      'var s=vw/W;' +
      'var ms=document.getElementsByTagName("meta");' +
      'var hit=false;' +
      'for(var i=0;i<ms.length;i++){' +
      'var nm=(ms[i].getAttribute("name")||"").toLowerCase();' +
      'if(nm==="viewport"){' +
      'ms[i].setAttribute("content","width="+W+", initial-scale="+s+", user-scalable=yes");' +
      'hit=true;}' +
      '}' +
      'if(!hit){' +
      'var m=document.createElement("meta");m.setAttribute("name","viewport");' +
      'm.setAttribute("content","width="+W+", initial-scale="+s+", user-scalable=yes");' +
      'document.head.appendChild(m);}' +
      '}catch(e){}' +
      scrollTop +
      'return "ok";})();';
    try {
      await this.webController.runJavaScript(script);
      this.pageReady = true;
    } catch (e) {
      console.warn('[Login] 页面适配脚本执行失败:', JSON.stringify(e));
    }
  }

  /** 手动放大 / 还原：放大时缩小布局宽度，让整页元素在屏幕上变大 */
  private toggleCaptchaZoom(): void {
    this.captchaZoomed = !this.captchaZoomed;
    this.captchaMissCount = 0;
    this.viewWidth = this.captchaZoomed ? ZOOM_LAYOUT_WIDTH : WEB_LAYOUT_WIDTH;
    this.smsText = this.captchaZoomed ? '已放大，可拖动页面查看' : '电脑版登录，可直接扫码';
    this.fitPage();
  }

  /**
   * 进入 / 退出「只显示验证图层」的隔离态。
   * 进入：找出 z-index 最高的居中浮层（极验弹窗），把它铺到屏幕中央放大，
   *       同时把页面上其余文字、表单全部隐藏，屏幕上只剩验证图和提示词。
   * 退出：把隐藏的元素、被改写的样式原样还原，页面回到验证前的状态，手机号不丢。
   */
  private async toggleCaptchaLayer(): Promise<void> {
    let script: string =
      '(function(){try{' +
      // ── 还原分支 ──
      'var st=window.__witCap;' +
      'if(st&&st.on){' +
      'for(var i=0;i<st.hidden.length;i++){var h=st.hidden[i];try{h.style.display=h.__witOld||"";}catch(e){}}' +
      'var e0=st.el;' +
      'try{e0.style.transform=st.tf;e0.style.position=st.pos;e0.style.left=st.left;e0.style.top=st.top;' +
      'e0.style.margin=st.margin;e0.style.transformOrigin=st.org;e0.style.zIndex=st.z;}catch(e){}' +
      'try{document.documentElement.style.background=st.bg1;}catch(e){}' +
      'try{if(document.body)document.body.style.background=st.bg2;}catch(e){}' +
      'window.__witCap=null;return "off";}' +
      // ── 隔离分支：找最高的浮层 ──
      'var b=document.body;if(!b)return "nobody";' +
      'var all=b.getElementsByTagName("*");var best=null;var bestArea=0;' +
      'for(var j=0;j<all.length;j++){' +
      'var el=all[j];var cs;try{cs=getComputedStyle(el);}catch(e){continue;}' +
      'if(cs.position!=="fixed"&&cs.position!=="absolute")continue;' +
      'var z=parseInt(cs.zIndex||"0",10);if(!(z>=60))continue;' +
      'var r=el.getBoundingClientRect();if(r.width<140||r.height<90)continue;' +
      'var area=r.width*r.height;if(area>bestArea){bestArea=area;best=el;}' +
      '}' +
      'if(!best)return "none";' +
      'var hidden=[];var node=best;' +
      'while(node&&node!==b){var p=node.parentElement;' +
      'if(p){var kids=p.children;for(var k=0;k<kids.length;k++){var sib=kids[k];' +
      'if(sib!==node){hidden.push(sib);try{sib.__witOld=sib.style.display;sib.style.display="none";}catch(e){}}}}' +
      'node=p;}' +
      'var r2=best.getBoundingClientRect();' +
      'var s=window.innerWidth/r2.width;if(s>2.6)s=2.6;if(s<0.7)s=0.7;' +
      'window.__witCap={on:true,el:best,hidden:hidden,' +
      'tf:best.style.transform,pos:best.style.position,left:best.style.left,top:best.style.top,' +
      'margin:best.style.margin,org:best.style.transformOrigin,z:best.style.zIndex,' +
      'bg1:document.documentElement.style.background,bg2:b.style.background};' +
      'best.style.position="fixed";best.style.left="50%";best.style.top="50%";' +
      'best.style.margin="0";best.style.transformOrigin="50% 50%";' +
      'best.style.transform="translate(-50%,-50%) scale("+s+")";' +
      'best.style.zIndex="999999";' +
      'document.documentElement.style.background="#000";b.style.background="#000";' +
      'return "ok";}catch(e){return "err";}})();';
    try {
      let res: string = await this.webController.runJavaScript(script);
      this.captchaIsolated = !(res === 'off');
      this.smsText = this.captchaIsolated ? '按提示词点选验证' : '电脑版登录，可直接扫码';
    } catch (e) {
      console.warn('[Login] 验证图层切换失败:', JSON.stringify(e));
    }
  }

  /** 读取页面文字，识别验证弹窗与「请下载最新版本 B 站 App」这类服务端拦截提示 */
  private async detectWebPrompt(): Promise<void> {
    if (this.isSuccess || !this.pageReady) {
      return;
    }
    try {
      let text: string = await this.webController.runJavaScript(
        '(function(){try{return (document.body&&document.body.innerText||"").slice(0,600);}catch(e){return "";}})();');
      if (!text) {
        return;
      }
      // 极验弹窗的关键文案（注意不能只用「验证」两字，登录表单自带「验证码」会误判）
      let hasCaptcha: boolean = text.indexOf('依次点选') >= 0 || text.indexOf('请依次点击') >= 0 ||
        text.indexOf('拖动滑块') >= 0 || text.indexOf('请按住滑块') >= 0 ||
        text.indexOf('请完成验证') >= 0 || text.indexOf('请完成下列验证') >= 0;

      if (hasCaptcha) {
        this.captchaMissCount = 0;
        // 弹窗出现：首次自动进入隔离态，页面文字全部隐藏，只留验证图 + 提示词
        if (!this.captchaIsolated) {
          this.toggleCaptchaLayer();
        }
        return;
      }

      // 验证结束（连续两次读不到弹窗文案）后自动还原页面
      if (this.captchaIsolated) {
        this.captchaMissCount++;
        if (this.captchaMissCount >= 2) {
          this.captchaMissCount = 0;
          this.toggleCaptchaLayer();
        }
        return;
      }

      if (this.promptNotified) {
        return;
      }
      if (text.indexOf('下载最新版本') >= 0 || text.indexOf('前往应用商店') >= 0 ||
        text.indexOf('完成注册') >= 0) {
        this.promptNotified = true;
        this.smsText = '该手机号需先在 B 站 App 内注册，建议改用扫码登录';
      }
    } catch (e) {
      console.debug('[Login] 读取页面提示失败');
    }
  }

  /** 重新加载内嵌登录页，用于页面卡死或白屏时自救 */
  private reloadPage(): void {
    this.pageReady = false;
    this.promptNotified = false;
    this.captchaZoomed = false;
    this.captchaIsolated = false;
    this.captchaMissCount = 0;
    this.viewWidth = WEB_LAYOUT_WIDTH;
    this.smsText = '电脑版登录，可直接扫码';
    try {
      this.webController.refresh();
    } catch (e) {
      console.warn('[Login] 刷新页面失败:', JSON.stringify(e));
    }
    if (this.mode === 'web') {
      this.startCookiePolling();
    }
  }

  // ===== 扫码流程 =====

  private async startQRLogin(): Promise<void> {
    try {
      this.statusText = '初始化环境...';
      restoreCookiesFromStorage();
      await checkCookies();

      this.statusText = '获取二维码中...';
      let result = await generateQRCode();
      this.qrUrl = result.url;
      this.qrcodeKey = result.qrcodeKey;
      this.statusText = '请使用 B 站扫码';
      this.isExpired = false;
      this.startTime = Date.now();
      this.startPolling();
    } catch (e) {
      this.statusText = '获取二维码失败';
      console.error('[Login] 生成失败:', JSON.stringify(e));
    }
  }

  private startPolling(): void {
    this.stopPolling();
    this.isScanning = true;

    let poll: () => void = () => {
      if (!this.isScanning) {
        return;
      }
      if (this.mode !== 'qr') {
        return;
      }
      if (Date.now() - this.startTime > QR_EXPIRE_MS) {
        this.statusText = '二维码已过期，点击刷新';
        this.isExpired = true;
        this.isScanning = false;
        return;
      }

      pollLoginState(this.qrcodeKey).then(async (result: PollResult) => {
        if (result.code === 0) {
          console.info('[Login] 用户已确认登录，正在进行后处理');
          this.isScanning = false;
          this.isSuccess = true;
          this.statusText = '正在处理登录...';
          if (result.data) {
            try {
              saveLoginCookies(result.data);
            } catch (e) {
              console.error('[Login] saveLoginCookies 异常:', JSON.stringify(e));
            }
          }
          requestSSOs().then(() => {
            this.statusText = '登录成功！';
            console.info('[Login] 登录流程全部完成');
          }).catch((e: Error) => {
            console.warn('[Login] SSO 扩散异常:', JSON.stringify(e));
            this.statusText = '登录成功！';
          });
          setTimeout(() => {
            this.pageStack.pop();
          }, 800);
        } else if (result.code === 86090) {
          this.statusText = '已扫码，请在手机上确认';
          this.timerId = setTimeout(poll, POLL_INTERVAL);
        } else if (result.code === 86101) {
          this.statusText = '请使用 B 站扫码';
          this.timerId = setTimeout(poll, POLL_INTERVAL);
        } else if (result.code === 86038) {
          this.statusText = '二维码已过期，点击刷新';
          this.isExpired = true;
          this.isScanning = false;
        } else {
          this.statusText = '状态异常 (' + result.code + ')';
          this.isScanning = false;
        }
      }).catch((e: Error) => {
        let errStr: string = (e && e.message) || JSON.stringify(e);
        console.error('[Login] 轮询失败:', errStr);
        this.statusText = '网络异常，重试中...';
        this.timerId = setTimeout(poll, POLL_INTERVAL);
      });
    };

    this.timerId = setTimeout(poll, POLL_INTERVAL);
  }

  private stopPolling(): void {
    this.isScanning = false;
    if (this.timerId !== -1) {
      clearTimeout(this.timerId);
      this.timerId = -1;
    }
  }

  private refreshQR(): void {
    this.isExpired = false;
    this.statusText = '获取二维码中...';
    this.startQRLogin();
  }

  // ===== 退出 =====

  private exitLogin(): void {
    this.stopPolling();
    this.stopSmsPolling();
    if (this.pageStack.size() <= 1) this.pageStack.replacePath({ name: 'Rcmd', param: '' });
    else this.pageStack.pop();
  }
}
