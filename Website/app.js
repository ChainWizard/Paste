(() => {
  const dict = {
    "zh-Hans": {
      "nav.overview": "概览",
      "nav.commands": "命令与识别",
      "nav.shortcuts": "快捷键",
      "nav.privacy": "隐私",
      "nav.download": "获取",
      "nav.themeDark": "深色",
      "nav.themeLight": "浅色",
      "hero.title": "一种更好的复制和粘贴方式。",
      "hero.lead": "专为 macOS 打造的剪贴板历史工具。留住你复制过的文本、链接、图片、文件和常用命令，随时找回，直接回到手头的工作。",
      "hero.cta": "获取 macOS 版",
      "hero.source": "浏览源码",
      "hero.meta": "macOS 14 及以上 · Apple Silicon 与 Intel 通用 · 原生 Swift / SwiftUI / AppKit · 零第三方依赖",
      "shot.light": "剪贴板面板",
      "shot.search": "展开搜索",
      "shot.commands": "命令标签页",
      "shot.dark": "深色外观",
      "shot.lightCap": "以上均为 Paste.app 原生实拍界面。全宽通透面板贴靠屏幕边缘，支持底部或顶部位置，以及鼠标滚轮横向浏览。",
      "shot.searchCap": "按 ⌘F 展开胶囊搜索框，可叠加类型、来源应用、日期与收藏筛选；再次按 ⌘F 取消搜索并清空。",
      "shot.commandsCap": "「命令」标签页自动汇总常用终端命令与脚本，提供等宽语法高亮并默认独立保留 365 天。",
      "shot.darkCap": "完整适配系统深色外观、深色代码片段与高对比度选中态。",
      "overview.title": "一眼认出你要找的那一条。",
      "overview.lead": "每张卡片按来源应用与内容类型清楚排版：文本保留原有富文本样式，图片铺满棋盘格并标注尺寸，链接突出域名，文件保留真实系统图标而不复制原文件。",
      "ov.n1Title": "原生材质与流畅动效",
      "ov.n1Desc": "在 macOS 26 上直接使用 AppKit 原生 Liquid Glass，旧版系统回退原生模糊材质；尊重系统“减少动态效果”与“减少透明度”偏好。",
      "ov.n2Title": "组合搜索，不打断浏览",
      "ov.n2Desc": "后台索引支持中英文多关键词，并与类型、来源应用、今天/昨天/本周及只看收藏组合筛选；面板打开时新复制的内容不会把你正在看的卡片推走。",
      "ov.n3Title": "分类板与智能规则",
      "ov.n3Desc": "手动分类板支持工具栏内联命名、选色和拖放排序；智能分类板则按文本、图片、色值、代码、JSON 或网站域名自动动态汇总。",
      "cmd.title": "常用命令和代码，值得被认真对待。",
      "cmd.p1": "「剪贴板」旁内置独立的「命令」标签页，在本机自动识别 Git、Go、Rust、Docker、Kubernetes 与服务器运维命令及脚本，并在卡片和预览中提供等宽语法高亮。",
      "cmd.p2": "命令默认独立保留 365 天（可按需改为永久），不会随普通 30 天历史一起被清掉；色值、JSON 和代码同样在本地识别，提供格式预览与显式转换，但默认复制始终原封不动。",
      "cmd.l1": "命令独立保留期限",
      "cmd.m1": "默认 365 天，可设为永久",
      "cmd.l2": "本地内容识别",
      "cmd.m2": "Shell 命令 · 色值 · JSON · 代码 · 域名",
      "cmd.l3": "默认复制策略",
      "cmd.m3": "保持原文，不执行代码或命令",
      "pv.cmd": "Shell 命令",
      "pv.json": "JSON 格式化",
      "pv.color": "色值转换",
      "keys.title": "双手留在键盘上，所有键位都能自己定。",
      "keys.lead": "唤起面板、搜索、收藏、复制、删除、新建与切换分类板都有顺手的默认按键；如果不合习惯，在设置里可以直接重新录制、停用或一键恢复默认。",
      "k.open": "唤起或收起面板",
      "k.fav": "保存到收藏（永不过期）",
      "k.find": "展开搜索 / 再次按下取消清空",
      "k.copy": "复制所选卡片并收起",
      "k.quick": "快速复制前九项（加 Shift 纯文本）",
      "k.board": "切换剪贴板、命令、收藏与分类板",
      "priv.title": "数据留在你的 Mac 上，隐私边界清清楚楚。",
      "priv.p1": "Paste 以本地存储为第一原则：历史记录以原子事务写入本机 Application Support 目录，文件只保存路径引用，绝不备份或改动原文件。",
      "priv.p2": "系统「密码」与「钥匙串访问」默认永久排除，同时跳过可识别的机密与瞬时剪贴板类型；需要时可按 15 分钟至 8 小时定时暂停，或启用基于你个人私有 CloudKit 数据库的可选 iCloud 同步。",
      "priv.l1": "应用与敏感过滤",
      "priv.m1": "默认排除密码管理器，可自定义忽略列表",
      "priv.l2": "可选 iCloud 同步",
      "priv.m2": "仅用个人私有 CloudKit，无第三方服务器",
      "priv.l3": "系统跟随多语言",
      "priv.m3": "简中 · English · 日本語 · 한국어 · العربية (RTL)",
      "dl.title": "开源、本地、零订阅。",
      "dl.lead": "在终端克隆仓库并执行本地打包脚本，几秒钟就能构建出通用架构的 Paste.app。",
      "dl.term": "终端",
      "dl.copy": "复制命令",
      "dl.copied": "已复制",
      "dl.github": "在 GitHub 上查看",
      "dl.readme": "阅读完整说明",
      "dl.note": "需要 macOS 14+ 与 Xcode 26+。iPhone / iPad 客户端及公证分发包仍在后续规划中。",
      "footer.copy": "Paste for macOS · 本地优先的开源剪贴板管理工具",
      "footer.tasks": "开发进度",
      "footer.rec": "内容识别",
      "footer.icloud": "iCloud 配置",
      "footer.perf": "性能记录"
    },
    en: {
      "nav.overview": "Overview",
      "nav.commands": "Commands",
      "nav.shortcuts": "Shortcuts",
      "nav.privacy": "Privacy",
      "nav.download": "Get Paste",
      "nav.themeDark": "Dark",
      "nav.themeLight": "Light",
      "hero.title": "A better way to copy and paste.",
      "hero.lead": "A local-first clipboard manager crafted for macOS. Keep the text, links, images, files, and commands you copy—and bring them back the second you need them.",
      "hero.cta": "Get for macOS",
      "hero.source": "View source",
      "hero.meta": "macOS 14+ · Universal Apple Silicon & Intel · Native Swift / SwiftUI / AppKit · Zero dependencies",
      "shot.light": "Clipboard",
      "shot.search": "Search",
      "shot.commands": "Commands",
      "shot.dark": "Dark Mode",
      "shot.lightCap": "Real screenshots captured from Paste.app. Full-width translucent panel anchored to the bottom or top edge, with horizontal mouse-wheel scrolling.",
      "shot.searchCap": "Press ⌘F to expand the capsule search bar with type, source app, date, and favorites filters. Press ⌘F again to cancel and clear.",
      "shot.commandsCap": "The built-in Commands tab automatically surfaces shell commands and scripts with monospaced highlighting and 365-day independent retention.",
      "shot.darkCap": "Adapts seamlessly to system Dark Mode, dark code blocks, and high-contrast card selection.",
      "overview.title": "Recognize what you need at a glance.",
      "overview.lead": "Each card reflects its source app and type: rich text keeps its formatting, images sit on a checkerboard with dimensions, links highlight their host, and files show real macOS icons without duplicating originals.",
      "ov.n1Title": "Native materials & calm motion",
      "ov.n1Desc": "Uses AppKit Liquid Glass on macOS 26 with graceful blur fallback on macOS 14 and 15, respecting Reduce Motion and Reduce Transparency.",
      "ov.n2Title": "Fast search that never steals your place",
      "ov.n2Desc": "Background search combines multi-word queries with type, source app, date, and favorites—while new copies never shift the card you are browsing.",
      "ov.n3Title": "Pinboards & dynamic smart boards",
      "ov.n3Desc": "Create custom pinboards inline with colors and drag-and-drop ordering, or set smart rules by kind, color, code, JSON, or domain.",
      "cmd.title": "Commands and code deserve a place of their own.",
      "cmd.p1": "Right next to Clipboard sits a built-in Commands tab that recognizes Git, Go, Rust, Docker, Kubernetes, and shell commands locally—highlighting them cleanly in both cards and preview.",
      "cmd.p2": "Commands stay for 365 days by default (or forever) even when regular history clears every month. Colors, JSON, and code are also recognized locally, while default copy always stays verbatim.",
      "cmd.l1": "Command retention",
      "cmd.m1": "365 days by default, or unlimited",
      "cmd.l2": "Local recognition",
      "cmd.m2": "Shell · Colors · JSON · Code · Domains",
      "cmd.l3": "Default copy behavior",
      "cmd.m3": "Always verbatim; never executes code",
      "pv.cmd": "Shell Command",
      "pv.json": "JSON Format",
      "pv.color": "Color Values",
      "keys.title": "Keep your hands on the keyboard.",
      "keys.lead": "Every global trigger, pinboard switcher, and panel action comes with sensible defaults—and every single one can be recorded, cleared, or reset in Settings.",
      "k.open": "Show or hide panel",
      "k.fav": "Save to Favorites (never expires)",
      "k.find": "Search / press again to clear",
      "k.copy": "Copy selected card and hide",
      "k.quick": "Quick copy 1–9 (add Shift for plain text)",
      "k.board": "Cycle Clipboard, Commands, Favorites & Boards",
      "priv.title": "Private by default. Stored on your Mac.",
      "priv.p1": "Paste is local-first: history is written atomically to Application Support on your Mac, and file items only keep path references without touching or backing up original files.",
      "priv.p2": "Apple Passwords and Keychain Access are excluded automatically alongside confidential and transient pasteboard types. Pause capture for 15 minutes to 8 hours, or opt in to private CloudKit sync with zero third-party servers.",
      "priv.l1": "Sensitive content filtering",
      "priv.m1": "Password managers excluded + custom ignore list",
      "priv.l2": "Optional iCloud sync",
      "priv.m2": "Personal CloudKit private DB only",
      "priv.l3": "System languages",
      "priv.m3": "zh-Hans · English · 日本語 · 한국어 · العربية (RTL)",
      "dl.title": "Open source, local, no subscriptions.",
      "dl.lead": "Clone the repository and run the local packaging script to build a universal Paste.app on your Mac.",
      "dl.term": "Terminal",
      "dl.copy": "Copy",
      "dl.copied": "Copied",
      "dl.github": "View on GitHub",
      "dl.readme": "Read documentation",
      "dl.note": "Requires macOS 14+ and Xcode 26+. iPhone / iPad apps and notarized public releases are on the roadmap.",
      "footer.copy": "Paste for macOS · Local-first open-source clipboard manager",
      "footer.tasks": "Roadmap",
      "footer.rec": "Recognition",
      "footer.icloud": "iCloud Setup",
      "footer.perf": "Performance"
    }
  };

  const heroShots = {
    light: { src: "./assets/panel-light.png", cap: "shot.lightCap", dark: false },
    search: { src: "./assets/panel-search.png", cap: "shot.searchCap", dark: false },
    commands: { src: "./assets/panel-commands.png", cap: "shot.commandsCap", dark: false },
    dark: { src: "./assets/panel-dark.png", cap: "shot.darkCap", dark: true }
  };

  const previewShots = {
    command: "./assets/preview-command.png",
    json: "./assets/preview-json.png",
    color: "./assets/preview-color.png"
  };

  let lang = "zh-Hans";
  let theme = window.matchMedia("(prefers-color-scheme: dark)").matches ? "dark" : "light";
  let currentHero = theme === "dark" ? "dark" : "light";

  const t = (key) => (dict[lang] && dict[lang][key]) || dict["zh-Hans"][key] || key;

  function applyTheme() {
    document.documentElement.setAttribute("data-theme", theme);
    const btn = document.getElementById("themeToggle");
    if (btn) btn.textContent = t(theme === "dark" ? "nav.themeLight" : "nav.themeDark");
  }

  function applyLang() {
    document.documentElement.lang = lang;
    document.title = lang === "en" ? "Paste — Native macOS Clipboard Manager" : "Paste — 原生 macOS 剪贴板管理工具";
    document.querySelectorAll("[data-i18n]").forEach((el) => {
      el.textContent = t(el.getAttribute("data-i18n"));
    });
    const langBtn = document.getElementById("langToggle");
    if (langBtn) langBtn.textContent = lang === "en" ? "中文" : "EN";
    applyTheme();
    updateHeroShot(currentHero);
  }

  function updateHeroShot(key) {
    const info = heroShots[key] || heroShots.light;
    currentHero = key;
    const img = document.getElementById("heroShot");
    const frame = document.getElementById("heroStageFrame");
    const cap = document.getElementById("heroCaption");
    if (img) img.src = info.src;
    if (frame) frame.classList.toggle("is-dark-shot", info.dark);
    if (cap) cap.textContent = t(info.cap);
    document.querySelectorAll("#heroSwitch button").forEach((b) => {
      const active = b.dataset.shot === key;
      b.classList.toggle("active", active);
      b.setAttribute("aria-selected", String(active));
    });
  }

  document.querySelectorAll("#heroSwitch button").forEach((btn) => {
    btn.addEventListener("click", () => updateHeroShot(btn.dataset.shot));
  });

  document.querySelectorAll("#previewSwitch button").forEach((btn) => {
    btn.addEventListener("click", () => {
      const key = btn.dataset.preview;
      const img = document.getElementById("previewShot");
      if (img && previewShots[key]) img.src = previewShots[key];
      document.querySelectorAll("#previewSwitch button").forEach((b) => {
        const active = b.dataset.preview === key;
        b.classList.toggle("active", active);
        b.setAttribute("aria-selected", String(active));
      });
    });
  });

  document.getElementById("themeToggle")?.addEventListener("click", () => {
    theme = theme === "dark" ? "light" : "dark";
    applyTheme();
  });

  document.getElementById("langToggle")?.addEventListener("click", () => {
    lang = lang === "en" ? "zh-Hans" : "en";
    applyLang();
  });

  const copyBtn = document.getElementById("copyBuildCmd");
  if (copyBtn) {
    copyBtn.addEventListener("click", () => {
      const text = document.getElementById("buildCmdCode")?.innerText || "";
      if (navigator.clipboard && navigator.clipboard.writeText) {
        navigator.clipboard.writeText(text).catch(() => {});
      }
      copyBtn.textContent = t("dl.copied");
      setTimeout(() => { copyBtn.textContent = t("dl.copy"); }, 1600);
    });
  }

  applyLang();
})();
