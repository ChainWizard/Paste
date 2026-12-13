(() => {
  const i18n = {
    "zh-Hans": {
      "nav.features": "核心特性",
      "nav.shortcuts": "快捷键",
      "nav.privacy": "隐私与同步",
      "nav.download": "本地构建",
      "nav.github": "GitHub",
      "hero.eyebrow": "原生 macOS 14+ · Swift / SwiftUI / AppKit · 零第三方依赖",
      "hero.title1": "你复制的一切，",
      "hero.title2": "随时触手可及。",
      "hero.sub": "专为 macOS 打造的本地优先剪贴板管理工具。原生 Liquid Glass 通透面板、内置语法高亮「命令」标签页、智能内容识别与可自定义快捷键，让每一次复制都不再丢失。",
      "hero.ctaPrimary": "获取 macOS 版本",
      "hero.ctaSecondary": "浏览开源仓库",
      "hero.meta1": "支持 macOS 14 及以上（macOS 26 原生 Liquid Glass）",
      "hero.meta2": "Apple Silicon & Intel 通用架构",
      "hero.meta3": "中 / 英 / 日 / 韩 / 阿拉伯语（RTL）",
      "demo.menuFile": "编辑",
      "demo.menuView": "显示",
      "demo.tryIt": "直接交互体验：",
      "demo.hintSearch": "搜索/取消",
      "demo.hintMove": "选择",
      "demo.hintSave": "收藏",
      "demo.hintCopy": "复制",
      "demo.searchPlaceholder": "搜索文本、命令、网址或文件名…",
      "features.kicker": "原生体验 · 实用至上",
      "features.title": "为高频复制与开发者工作流而生",
      "features.sub": "从原生材质、横向卡片到命令语法高亮与动态智能分类，每一处交互都围绕“少一步操作、快一秒回到工作”设计。",
      "f.cmdTitle": "内置「命令」标签页与独立保留期限",
      "f.cmdDesc": "自动在本地识别 Git、Go、Rust、Docker、Kubernetes、Nginx 与系统运维命令（支持多行、管道、续行、环境变量与 Shell 脚本），在所有卡片与预览中提供等宽语法高亮。命令默认独立保留 365 天，普通历史按月清理时，常用命令依然安全留存。",
      "f.cmdTabLabel": "命令",
      "f.cmdBadge": "默认独立保留 365 天 · 原文复制",
      "f.glassTitle": "原生 Liquid Glass 全宽通透面板",
      "f.glassDesc": "macOS 26 直接采用 AppKit 原生 NSGlassEffectView 玻璃表面，macOS 14 / 15 平滑回退原生模糊材质。支持底部（贴底覆盖 Dock）与顶部（避让菜单栏）两种位置、边缘推入动画、减少动态效果适配，以及普通鼠标滚轮直接横向浏览卡片。",
      "f.pillWheel": "滚轮横向浏览",
      "f.pillPlacement": "底部 / 顶部可切换",
      "f.pillMotion": "尊重减少动态效果",
      "f.recTitle": "本地智能内容识别",
      "f.recDesc": "不依赖联网或 AI 服务，在后台索引中自动识别色值（HEX / RGB / HSL 显式转换）、代码语言、无损 JSON 格式化/压缩及链接域名，默认复制始终保持原文。",
      "f.boardTitle": "收藏、分类板与智能规则板",
      "f.boardDesc": "选中条目按 ⌘S 立即永久收藏；工具栏一键内联新建手动分类板并拖放排序；或创建按类型、色值、代码、JSON 与网站域名自动汇总的动态智能分类板。",
      "f.bFav": "收藏永不过期",
      "f.bSmart": "智能规则动态汇总",
      "f.bInline": "内联命名与拖放",
      "f.searchTitle": "四类全覆盖与毫秒级组合检索",
      "f.searchDesc": "完整采集纯文本（保留 RTF 富文本，支持按修饰键转纯文本）、HTTP/HTTPS 链接、图片（后台缩略图 + 棋盘格原尺寸悬浮标）与多文件引用（不拷贝原文件，失效自动提示）。支持多关键词、类型、来源应用、日期与收藏交集筛选。",
      "f.kText": "文本 & RTF",
      "f.kLink": "链接与域名",
      "f.kImg": "图片缩略图",
      "f.kFile": "多文件引用",
      "f.kFilter": "来源 / 日期 / 类型组合筛选",
      "keys.kicker": "全键盘流 · 完全可自定义",
      "keys.title": "双手不离键盘，所想即所贴",
      "keys.sub": "所有全局唤起、分类板切换与面板操作快捷键均可在「设置 → 键盘快捷键」中自由录制、停用或一键恢复默认。",
      "k.openName": "唤起 / 收起面板",
      "k.openDesc": "在任意应用中随时呼出，支持冲突检测",
      "k.saveName": "快捷保存到收藏",
      "k.saveDesc": "永久保护选中记录，不会随时间过期",
      "k.findName": "展开 / 取消搜索",
      "k.findDesc": "首次按下搜索，再次按下取消并清空",
      "k.copyName": "复制并收起",
      "k.copyDesc": "写入系统剪贴板后立即隐藏面板",
      "k.quickName": "前九项快速复制",
      "k.quickDesc": "按住修饰键显示角标，叠加 Shift 转纯文本",
      "k.boardName": "切换分类与标签",
      "k.boardDesc": "在剪贴板、命令、收藏与分类板间穿梭",
      "k.delName": "删除所选记录",
      "k.delDesc": "自动选中相邻卡片，绝不删除原文件",
      "k.newName": "新文本 / 新分类板",
      "k.newDesc": "直接创建常用模板片段或内联命名分类",
      "k.previewName": "预览与直接粘贴",
      "k.previewDesc": "空格打开完整预览，回车定向粘贴回原应用",
      "priv.kicker": "隐私边界清晰 · 性能可实测",
      "priv.title": "数据只属于你，速度快到无感",
      "priv.sub": "本地持久化优先、原子事务落盘、密码管理器默认排除，可选通过你自己的私有 iCloud 账户进行多设备同步。",
      "p.localTitle": "本机优先 & 隐私保护",
      "p.localDesc": "历史默认存放在本机 Application Support 目录；默认跳过“密码”“钥匙串访问”与机密/瞬时剪贴板类型；支持自定义忽略应用列表及 15 分钟至 8 小时定时暂停。",
      "p.syncTitle": "可选私有 iCloud 同步",
      "p.syncDesc": "内置基于 Apple CloudKit 私有数据库的同步模块与本地持久化队列，无第三方服务器；未配置开发者容器或手动关闭时完全离线运行，文件路径永不上传。",
      "p.i18nTitle": "原生五语言与阿拉伯语 RTL",
      "p.i18nDesc": "跟随系统语言自动切换简体中文、English、日本語、한국어、العربية，全面支持 RTL 镜像布局、物理方向键导航、复数规则与本地数字输入校验。",
      "stat.s1": "1,000 条历史搜索 P95",
      "stat.s2": "10,000 条历史搜索 P95",
      "stat.s3": "第三方依赖包",
      "stat.s4": "原生系统跟随语言",
      "dl.badge": "开源 · 免费本地构建",
      "dl.title": "在你的 Mac 上立即运行 Paste",
      "dl.desc": "项目当前提供完整的 macOS 源码与一键本地打包脚本（通用 Apple Silicon / Intel）。克隆仓库后即可直接编译出可运行的 Paste.app，无需订阅或账号登录。",
      "dl.githubBtn": "前往 GitHub 仓库",
      "dl.docsBtn": "阅读功能文档",
      "dl.note": "要求：macOS 14+ · Xcode 26+。iPhone / iPad 客户端与公开分发签名仍在后续路线图中。",
      "dl.cmdTitle": "终端一键克隆并打包本机测试版",
      "dl.copyBtn": "复制命令",
      "dl.copied": "已复制",
      "footer.tag": "· 原生 macOS 剪贴板管理工具",
      "footer.readme": "使用说明",
      "footer.tasks": "开发进度",
      "footer.icloud": "iCloud 配置",
      "footer.perf": "性能报告",
      "toast.savedFav": "已保存到收藏，不会随时间自动清理。",
      "toast.removedFav": "已移出收藏。",
      "toast.copied": "已复制原文到剪贴板。",
      "toast.clearedSearch": "已取消搜索并清空搜索内容。",
      "demo.empty": "没有找到匹配的演示卡片",
      "demo.reset": "重置筛选"
    },
    en: {
      "nav.features": "Features",
      "nav.shortcuts": "Shortcuts",
      "nav.privacy": "Privacy & Sync",
      "nav.download": "Build Locally",
      "nav.github": "GitHub",
      "hero.eyebrow": "Native macOS 14+ · Swift / SwiftUI / AppKit · Zero Dependencies",
      "hero.title1": "Everything you copy,",
      "hero.title2": "back in a heartbeat.",
      "hero.sub": "A local-first native macOS clipboard manager featuring a Liquid Glass bottom/top panel, a built-in syntax-highlighted Commands tab, local content recognition, and customizable keyboard shortcuts.",
      "hero.ctaPrimary": "Get for macOS",
      "hero.ctaSecondary": "View on GitHub",
      "hero.meta1": "macOS 14+ (Native Liquid Glass on macOS 26)",
      "hero.meta2": "Universal Apple Silicon & Intel",
      "hero.meta3": "5 Languages including Arabic RTL",
      "demo.menuFile": "Edit",
      "demo.menuView": "View",
      "demo.tryIt": "Try it live:",
      "demo.hintSearch": "Search / Clear",
      "demo.hintMove": "Select",
      "demo.hintSave": "Favorite",
      "demo.hintCopy": "Copy",
      "demo.searchPlaceholder": "Search text, commands, links, or filenames…",
      "features.kicker": "Native Craft · Built for Speed",
      "features.title": "Designed for daily workflows & developers",
      "features.sub": "From translucent native materials and horizontal cards to shell syntax highlighting and dynamic smart pinboards, every interaction is tuned to keep you in flow.",
      "f.cmdTitle": "Built-in Commands Tab & Independent Retention",
      "f.cmdDesc": "Automatically detects Git, Go, Rust, Docker, Kubernetes, Nginx, and shell commands locally—including multi-line scripts, pipes, env vars, and wrappers—with monospaced syntax highlighting. Commands are retained independently for 365 days by default while keeping original text untouched on copy.",
      "f.cmdTabLabel": "Commands",
      "f.cmdBadge": "365-day independent retention · Exact copy",
      "f.glassTitle": "Native Liquid Glass Full-Width Panel",
      "f.glassDesc": "Uses AppKit NSGlassEffectView directly on macOS 26 with graceful NSVisualEffectView fallback on macOS 14/15. Supports bottom or top placement, smooth edge slide animations, Reduce Motion, and mouse-wheel horizontal card scrolling.",
      "f.pillWheel": "Wheel Horizontal Scroll",
      "f.pillPlacement": "Bottom / Top Placement",
      "f.pillMotion": "Respects Reduce Motion",
      "f.recTitle": "Local Content Recognition",
      "f.recDesc": "Zero cloud analysis or AI required. Detects colors (HEX / RGB / HSL conversions), code languages, lossless JSON pretty-print/minify, and link domains in the background index while default copy stays verbatim.",
      "f.boardTitle": "Favorites, Pinboards & Smart Rules",
      "f.boardDesc": "Press ⌘S to permanently favorite any item, create custom pinboards inline with drag-and-drop ordering, or set up dynamic smart pinboards by type, color, code, JSON, or domain.",
      "f.bFav": "Favorites Never Expire",
      "f.bSmart": "Dynamic Smart Rules",
      "f.bInline": "Inline Naming & Drag",
      "f.searchTitle": "All 4 Content Kinds & Millisecond Search",
      "f.searchDesc": "Captures text (preserving RTF with one-key plain-text mode), HTTP/HTTPS links, images (background thumbnails + checkerboard previews), and file references without duplicating original files. Combine multi-token search with type, app source, date, and favorites.",
      "f.kText": "Text & RTF",
      "f.kLink": "Links & Domains",
      "f.kImg": "Image Thumbnails",
      "f.kFile": "File References",
      "f.kFilter": "App / Date / Type Filters",
      "keys.kicker": "Keyboard-First · Fully Customizable",
      "keys.title": "Paste at the speed of thought",
      "keys.sub": "Every global trigger, pinboard switcher, and panel command shortcut can be recorded, disabled, or reset to defaults in Settings → Keyboard Shortcuts.",
      "k.openName": "Toggle Panel",
      "k.openDesc": "Summon Paste from any app with conflict checks",
      "k.saveName": "Save to Favorites",
      "k.saveDesc": "Protect selected item from automatic expiration",
      "k.findName": "Toggle & Clear Search",
      "k.findDesc": "Press once to search, press again to cancel & clear",
      "k.copyName": "Copy & Dismiss",
      "k.copyDesc": "Write to clipboard and immediately hide the panel",
      "k.quickName": "Quick Copy 1–9",
      "k.quickDesc": "Hold modifier for badges; add Shift for plain text",
      "k.boardName": "Switch Tabs & Boards",
      "k.boardDesc": "Cycle across History, Commands, Favorites & Pinboards",
      "k.delName": "Delete Selected",
      "k.delDesc": "Selects adjacent card; never deletes original files",
      "k.newName": "New Text / New Board",
      "k.newDesc": "Create reusable snippets or inline-named boards",
      "k.previewName": "Preview & Direct Paste",
      "k.previewDesc": "Space opens full preview; Return pastes back to source app",
      "priv.kicker": "Clear Privacy Boundaries · Measured Speed",
      "priv.title": "Your data stays yours, effortlessly fast",
      "priv.sub": "Local-first atomic storage, built-in password manager exclusions, and optional private CloudKit sync you control.",
      "p.localTitle": "Local-First & Private",
      "p.localDesc": "Stored in your local Application Support folder. Automatically skips Passwords, Keychain Access, and confidential/transient clipboard types, with custom app exclusions and timed pause.",
      "p.syncTitle": "Optional Private iCloud Sync",
      "p.syncDesc": "Powered by Apple CloudKit private database with a durable local outbox—zero third-party servers. Runs completely offline when disabled or unconfigured; file paths never upload.",
      "p.i18nTitle": "5 Native Languages & Arabic RTL",
      "p.i18nDesc": "Follows macOS language preferences across Simplified Chinese, English, Japanese, Korean, and Arabic with full RTL mirroring, physical arrow navigation, and localized numerals.",
      "stat.s1": "1,000-item search P95",
      "stat.s2": "10,000-item search P95",
      "stat.s3": "Third-party dependencies",
      "stat.s4": "System-following languages",
      "dl.badge": "Open Source · Build Locally",
      "dl.title": "Run Paste on your Mac today",
      "dl.desc": "Includes full macOS source code and a reproducible universal Apple Silicon / Intel packaging script. Clone and build Paste.app locally—no subscriptions or accounts required.",
      "dl.githubBtn": "Open GitHub Repo",
      "dl.docsBtn": "Read Documentation",
      "dl.note": "Requires macOS 14+ & Xcode 26+. iPhone / iPad clients and notarized public distribution are on the roadmap.",
      "dl.cmdTitle": "Clone and build a local Paste.app in Terminal",
      "dl.copyBtn": "Copy",
      "dl.copied": "Copied",
      "footer.tag": "· Native macOS Clipboard Manager",
      "footer.readme": "README",
      "footer.tasks": "Roadmap",
      "footer.icloud": "iCloud Setup",
      "footer.perf": "Performance",
      "toast.savedFav": "Saved to Favorites; won't auto-expire.",
      "toast.removedFav": "Removed from Favorites.",
      "toast.copied": "Copied original content to clipboard.",
      "toast.clearedSearch": "Search cancelled and cleared.",
      "demo.empty": "No matching demo cards",
      "demo.reset": "Reset Filter"
    }
  };

  let lang = "zh-Hans";
  let theme = window.matchMedia("(prefers-color-scheme: dark)").matches ? "dark" : "light";

  const cards = [
    {
      id: "cmd-go",
      scope: ["history", "commands"],
      kind: "command",
      headerColor: "#2563eb",
      titleZh: "命令 · go",
      titleEn: "Commands · go",
      timeZh: "刚刚",
      timeEn: "Just now",
      app: ">_",
      favorite: true,
      plain: "GOOS=linux GOARCH=amd64 go build -o ./bin/server ./cmd/server",
      html: `<span class="sh-verb">GOOS=</span><span class="sh-str">linux</span> <span class="sh-verb">GOARCH=</span><span class="sh-str">amd64</span>\n<span class="sh-tool">go</span> <span class="sh-verb">build</span> <span class="sh-flag">-o</span> <span class="sh-path">./bin/server</span>\n  <span class="sh-path">./cmd/server</span>`,
      metaZh: "Terminal · 保留 365 天",
      metaEn: "Terminal · 365d retention"
    },
    {
      id: "cmd-docker",
      scope: ["history", "commands", "work"],
      kind: "command",
      headerColor: "#0284c7",
      titleZh: "命令 · docker",
      titleEn: "Commands · docker",
      timeZh: "3 分钟前",
      timeEn: "3m ago",
      app: "🐳",
      favorite: false,
      plain: "sudo -u root systemctl restart nginx && docker compose up -d",
      html: `<span class="sh-muted"># 重启网关并拉起容器</span>\n<span class="sh-tool">sudo</span> <span class="sh-flag">-u</span> root <span class="sh-tool">systemctl</span> <span class="sh-verb">restart</span> nginx\n<span class="sh-op">&amp;&amp;</span> <span class="sh-tool">docker</span> <span class="sh-verb">compose</span> up <span class="sh-flag">-d</span>`,
      metaZh: "Warp · 61 字符",
      metaEn: "Warp · 61 chars"
    },
    {
      id: "color-brand",
      scope: ["history", "colors"],
      kind: "color",
      headerColor: "#5c3bc9",
      titleZh: "色值",
      titleEn: "Color",
      timeZh: "8 分钟前",
      timeEn: "8m ago",
      app: "◆",
      favorite: true,
      color: "#5C3BC9",
      plain: "#5C3BC9",
      metaZh: "Figma · RGB(92, 59, 201)",
      metaEn: "Figma · RGB(92, 59, 201)"
    },
    {
      id: "json-config",
      scope: ["history", "work"],
      kind: "json",
      headerColor: "#7c3aed",
      titleZh: "JSON",
      titleEn: "JSON",
      timeZh: "14 分钟前",
      timeEn: "14m ago",
      app: "{ }",
      favorite: false,
      plain: '{"retentionDays":30,"commandRetentionDays":365,"sync":"iCloud"}',
      html: `{\n  <span class="sh-str">"retentionDays"</span>: <span class="sh-flag">30</span>,\n  <span class="sh-str">"commandRetentionDays"</span>: <span class="sh-flag">365</span>,\n  <span class="sh-str">"sync"</span>: <span class="sh-str">"iCloud"</span>\n}`,
      metaZh: "Xcode · 无损格式化",
      metaEn: "Xcode · Lossless format"
    },
    {
      id: "link-repo",
      scope: ["history", "work"],
      kind: "link",
      headerColor: "#059669",
      titleZh: "github.com",
      titleEn: "github.com",
      timeZh: "26 分钟前",
      timeEn: "26m ago",
      app: "↗",
      favorite: false,
      plain: "https://github.com/ChainWizard/Paste",
      metaZh: "Safari · 链接",
      metaEn: "Safari · Link"
    },
    {
      id: "img-shot",
      scope: ["history", "colors"],
      kind: "image",
      headerColor: "#e11d48",
      titleZh: "复制的图片",
      titleEn: "Copied Image",
      timeZh: "41 分钟前",
      timeEn: "41m ago",
      app: "▣",
      favorite: false,
      plain: "[Image 2560 × 1600 PNG]",
      metaZh: "2560 × 1600 · PNG",
      metaEn: "2560 × 1600 · PNG"
    }
  ];

  const tabs = [
    { id: "history", zh: "剪贴板", en: "Clipboard", icon: "◷" },
    { id: "commands", zh: "命令", en: "Commands", icon: ">_" },
    { id: "favorites", zh: "收藏", en: "Favorites", icon: "★" },
    { id: "colors", zh: "设计色板", en: "Colors", dot: "#8b5cf6", smart: true },
    { id: "work", zh: "工作常用", en: "Work", dot: "#3399fa" }
  ];

  let activeTab = "history";
  let searchOpen = false;
  let query = "";
  let selectedId = cards[0].id;
  let toastTimer = null;

  const t = (key) => (i18n[lang] && i18n[lang][key]) || i18n["zh-Hans"][key] || key;

  function applyTheme() {
    document.documentElement.setAttribute("data-theme", theme);
    const btn = document.getElementById("themeToggle");
    if (btn) btn.textContent = theme === "dark" ? "☀︎" : "☾";
  }

  function applyI18n() {
    document.documentElement.lang = lang;
    document.title = lang === "en"
      ? "Paste — Native macOS Clipboard Manager"
      : "Paste — 原生 macOS 剪贴板管理工具";
    document.querySelectorAll("[data-i18n]").forEach((el) => {
      el.textContent = t(el.getAttribute("data-i18n"));
    });
    document.querySelectorAll("[data-i18n-placeholder]").forEach((el) => {
      el.setAttribute("placeholder", t(el.getAttribute("data-i18n-placeholder")));
    });
    const langBtn = document.getElementById("langToggle");
    if (langBtn) langBtn.textContent = lang === "en" ? "中文" : "EN";
    renderTabs();
    renderCards();
  }

  function showToast(msg) {
    const el = document.getElementById("demoToast");
    if (!el) return;
    el.textContent = msg;
    el.classList.add("visible");
    clearTimeout(toastTimer);
    toastTimer = setTimeout(() => el.classList.remove("visible"), 2200);
  }

  function filteredCards() {
    const q = query.trim().toLowerCase();
    return cards.filter((c) => {
      if (activeTab === "favorites" && !c.favorite) return false;
      if (activeTab !== "favorites" && activeTab !== "history" && !c.scope.includes(activeTab)) return false;
      if (!q) return true;
      const hay = `${c.plain} ${c.titleZh} ${c.titleEn} ${c.metaZh} ${c.metaEn}`.toLowerCase();
      return q.split(/\s+/).every((tok) => hay.includes(tok));
    });
  }

  function renderTabs() {
    const wrap = document.getElementById("demoTabs");
    if (!wrap) return;
    wrap.innerHTML = "";
    tabs.forEach((tab) => {
      const btn = document.createElement("button");
      btn.type = "button";
      btn.className = `scope-tab${activeTab === tab.id ? " active" : ""}`;
      btn.setAttribute("role", "tab");
      btn.setAttribute("aria-selected", String(activeTab === tab.id));
      const label = lang === "en" ? tab.en : tab.zh;
      if (tab.dot) {
        btn.innerHTML = `<span class="board-dot" style="background:${tab.dot}"></span><span>${label}</span>`;
      } else {
        btn.innerHTML = `<span style="opacity:.85;font-family:var(--font-mono);font-size:11px">${tab.icon}</span><span>${label}</span>`;
      }
      btn.addEventListener("click", () => {
        activeTab = tab.id;
        const list = filteredCards();
        selectedId = list[0]?.id || null;
        renderTabs();
        renderCards();
      });
      wrap.appendChild(btn);
    });
  }

  function renderCards() {
    const strip = document.getElementById("demoCards");
    const countEl = document.getElementById("demoStatusCount");
    if (!strip) return;
    const list = filteredCards();
    if (countEl) {
      countEl.textContent = lang === "en" ? `${list.length} items` : `${list.length} 项记录`;
    }
    if (!list.some((c) => c.id === selectedId)) {
      selectedId = list[0]?.id || null;
    }
    strip.innerHTML = "";
    if (list.length === 0) {
      const empty = document.createElement("div");
      empty.className = "panel-empty";
      empty.innerHTML = `<div>${t("demo.empty")}</div>`;
      const reset = document.createElement("button");
      reset.type = "button";
      reset.className = "icon-pill";
      reset.textContent = t("demo.reset");
      reset.addEventListener("click", () => {
        query = "";
        activeTab = "history";
        setSearchOpen(false);
        renderTabs();
        renderCards();
      });
      empty.appendChild(reset);
      strip.appendChild(empty);
      return;
    }

    list.forEach((card, idx) => {
      const el = document.createElement("article");
      el.className = `clip-card${card.id === selectedId ? " selected" : ""}`;
      el.dataset.id = card.id;

      let bodyHTML = "";
      if (card.kind === "color") {
        bodyHTML = `<div class="clip-card-body swatch-body">
          <div class="swatch-fill" style="background:${card.color}"></div>
          <div class="swatch-label">${card.color}</div>
        </div>`;
      } else if (card.kind === "image") {
        bodyHTML = `<div class="clip-card-body image-body">
          <svg width="110" height="84" viewBox="0 0 110 84" fill="none">
            <rect width="110" height="84" rx="12" fill="url(#demoGrad)"/>
            <rect x="16" y="16" width="44" height="52" rx="8" fill="rgba(255,255,255,0.34)"/>
            <rect x="44" y="10" width="48" height="56" rx="8" fill="#ffffff"/>
            <rect x="54" y="24" width="28" height="5" rx="2.5" fill="#4f61cc" fill-opacity="0.85"/>
            <rect x="54" y="35" width="24" height="5" rx="2.5" fill="#4f61cc" fill-opacity="0.36"/>
            <rect x="54" y="46" width="16" height="5" rx="2.5" fill="#4f61cc" fill-opacity="0.36"/>
            <defs><linearGradient id="demoGrad" x1="0" y1="0" x2="110" y2="84" gradientUnits="userSpaceOnUse"><stop stop-color="#3399FA"/><stop offset="1" stop-color="#5C3BC9"/></linearGradient></defs>
          </svg>
        </div>`;
      } else if (card.kind === "link") {
        bodyHTML = `<div class="clip-card-body" style="display:flex;flex-direction:column;justify-content:center;gap:8px">
          <div style="font-weight:700;font-size:13.5px;color:var(--accent)">ChainWizard / Paste</div>
          <div style="font-family:var(--font-mono);font-size:11px;color:var(--text-secondary);word-break:break-all">${card.plain}</div>
        </div>`;
      } else {
        bodyHTML = `<div class="clip-card-body code-body">${card.html}</div>`;
      }

      const title = lang === "en" ? card.titleEn : card.titleZh;
      const time = lang === "en" ? card.timeEn : card.timeZh;
      const meta = lang === "en" ? card.metaEn : card.metaZh;

      el.innerHTML = `
        <div class="clip-card-head" style="background:${card.headerColor}">
          <div style="min-width:0">
            <div class="clip-card-title">${title}</div>
            <div class="clip-card-time">${time}</div>
          </div>
          <div class="clip-card-app">${card.app}</div>
        </div>
        ${bodyHTML}
        <div class="clip-card-foot">
          <button class="fav-btn${card.favorite ? " is-fav" : ""}" type="button" title="⌘S">
            <span>${card.favorite ? "★" : "☆"}</span>
          </button>
          <span style="overflow:hidden;text-overflow:ellipsis;white-space:nowrap">${meta}</span>
          <span class="quick-num">${idx + 1}</span>
        </div>
      `;

      el.addEventListener("click", () => {
        selectedId = card.id;
        renderCards();
      });

      el.addEventListener("dblclick", () => {
        copyCard(card);
      });

      el.querySelector(".fav-btn").addEventListener("click", (e) => {
        e.stopPropagation();
        toggleFav(card.id);
      });

      strip.appendChild(el);
    });
  }

  function setSearchOpen(open, clear = false) {
    searchOpen = open;
    const box = document.getElementById("demoSearchBox");
    const input = document.getElementById("demoSearchInput");
    if (clear) {
      query = "";
      if (input) input.value = "";
    }
    if (box) box.classList.toggle("open", open || query.length > 0);
    if (open && input) {
      input.focus();
    } else if (input) {
      input.blur();
    }
  }

  function toggleFav(id) {
    const card = cards.find((c) => c.id === id);
    if (!card) return;
    card.favorite = !card.favorite;
    renderCards();
    showToast(card.favorite ? t("toast.savedFav") : t("toast.removedFav"));
  }

  function copyCard(card) {
    if (!card) return;
    if (navigator.clipboard && navigator.clipboard.writeText) {
      navigator.clipboard.writeText(card.plain).catch(() => {});
    }
    showToast(t("toast.copied"));
  }

  // Horizontal wheel scrolling on the demo card strip (mirrors real macOS app!)
  const cardStrip = document.getElementById("demoCards");
  if (cardStrip) {
    cardStrip.addEventListener("wheel", (e) => {
      if (Math.abs(e.deltaY) > Math.abs(e.deltaX) && cardStrip.scrollWidth > cardStrip.clientWidth) {
        e.preventDefault();
        cardStrip.scrollLeft += e.deltaY;
      }
    }, { passive: false });
  }

  // Search button & input
  const searchBtn = document.getElementById("demoSearchBtn");
  const searchInput = document.getElementById("demoSearchInput");
  if (searchBtn) {
    searchBtn.addEventListener("click", () => {
      if (searchOpen || query.length > 0) {
        setSearchOpen(false, true);
        renderCards();
        showToast(t("toast.clearedSearch"));
      } else {
        setSearchOpen(true);
      }
    });
  }
  if (searchInput) {
    searchInput.addEventListener("input", () => {
      query = searchInput.value;
      renderCards();
    });
  }

  // Interactive keyboard shortcuts inside demo stage
  const stage = document.getElementById("demoStage");
  if (stage) {
    stage.addEventListener("keydown", (e) => {
      const cmd = e.metaKey || e.ctrlKey;
      const key = e.key.toLowerCase();
      if (cmd && key === "f") {
        e.preventDefault();
        if (searchOpen || query.length > 0) {
          setSearchOpen(false, true);
          renderCards();
          showToast(t("toast.clearedSearch"));
        } else {
          setSearchOpen(true);
        }
        return;
      }
      const list = filteredCards();
      const idx = list.findIndex((c) => c.id === selectedId);
      if (cmd && key === "s" && list[idx]) {
        e.preventDefault();
        toggleFav(list[idx].id);
        return;
      }
      if (cmd && key === "c" && list[idx]) {
        e.preventDefault();
        copyCard(list[idx]);
        return;
      }
      if (e.key === "ArrowRight" && list.length > 0) {
        e.preventDefault();
        if (document.activeElement === searchInput) searchInput.blur();
        selectedId = list[Math.min(list.length - 1, Math.max(0, idx) + 1)].id;
        renderCards();
      } else if (e.key === "ArrowLeft" && list.length > 0) {
        e.preventDefault();
        if (document.activeElement === searchInput) searchInput.blur();
        selectedId = list[Math.max(0, idx - 1)].id;
        renderCards();
      } else if (e.key === "Escape" && (searchOpen || query.length > 0)) {
        e.preventDefault();
        setSearchOpen(false, true);
        renderCards();
      }
    });
  }

  // Copy local build commands
  const copyBuildBtn = document.getElementById("copyBuildCmd");
  if (copyBuildBtn) {
    copyBuildBtn.addEventListener("click", () => {
      const code = document.getElementById("buildCmdCode")?.innerText || "";
      if (navigator.clipboard && navigator.clipboard.writeText) {
        navigator.clipboard.writeText(code).catch(() => {});
      }
      copyBuildBtn.textContent = t("dl.copied");
      setTimeout(() => { copyBuildBtn.textContent = t("dl.copyBtn"); }, 1800);
    });
  }

  // Theme & Language toggles
  document.getElementById("themeToggle")?.addEventListener("click", () => {
    theme = theme === "dark" ? "light" : "dark";
    applyTheme();
  });

  document.getElementById("langToggle")?.addEventListener("click", () => {
    lang = lang === "en" ? "zh-Hans" : "en";
    applyI18n();
  });

  applyTheme();
  applyI18n();
})();
