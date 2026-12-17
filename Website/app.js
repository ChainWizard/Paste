const $ = selector => document.querySelector(selector);
let release = window.pasteRelease;
let english = false;
let tab = 'all';
let selected;
const t = (zh, en) => english ? en : zh;
const icon = name => `<svg aria-hidden="true"><use href="#${name}"/></svg>`;

// All demo data is static. Only an explicit copy action writes to the clipboard.
const examples = [
  { kind:'note', title:['文本','Text'], color:'#f19625', mark:'✎', age:1, star:true,
    value:['周五设计评审\n\n· 首页视觉方案\n· 深色模式适配\n· 新版本发布计划','Friday design review\n\n· Homepage visuals\n· Dark mode\n· Release plans'] },
  { kind:'photo', title:['图片','Image'], color:'#418bed', mark:'☀', age:3, value:['山间日落','Mountain sunset'] },
  { kind:'cmd', title:['命令','Command'], color:'#303748', mark:'>_', age:5, star:true,
    value:'git add .\ngit commit -m "UI"\ngit push origin main' },
  { kind:'link', title:['链接','Link'], color:'#197ecb', mark:'➤', age:8, value:'https://developer.apple.com/' },
  { kind:'color', title:['色值','Color'], color:'#8b6ae4', mark:'◉', age:12, star:true, value:'#6658EA' },
  { kind:'cmd', title:['命令','Command'], color:'#303748', mark:'>_', age:16, value:'go build -o app ./cmd/server' },
  { kind:'cmd', title:['命令','Command'], color:'#303748', mark:'>_', age:22, value:'cargo build --release' },
  { kind:'cmd', title:['命令','Command'], color:'#303748', mark:'>_', age:25, value:'docker compose up -d' }
];
const value = item => Array.isArray(item.value) ? t(...item.value) : item.value;
function content(item) {
  switch (item.kind) {
    case 'photo': return `<img src="assets/lake.svg" alt="${value(item)}">`;
    case 'link': return `<span class="logo">${icon('apple')}</span><strong>Apple Developer</strong><small>developer.apple.com</small>`;
    case 'cmd': return item.value.replace(/^(\w+) (\w+)/gm,'<b>$1</b> <i>$2</i>').replace(/(-+[a-z]+)/g,'<u>$1</u>');
    default: return value(item);
  }
}
function renderCards() {
  const cards = $('.cards');
  const query = $('#query').value.trim().toLowerCase();
  cards.replaceChildren();
  document.querySelectorAll('[data-tab]').forEach(button => {
    button.setAttribute('aria-pressed', button.dataset.tab === tab);
  });
  for (const item of examples) {
    if (tab === 'cmd' && item.kind !== 'cmd' || tab === 'fav' && !item.star) continue;
    if (![...item.title, value(item)].join(' ').toLowerCase().includes(query)) continue;
    const card = document.createElement('button');
    card.className = 'card ' + item.kind;
    card.style.setProperty('--color', item.color);
    card.innerHTML = `<span class="cap"><span>${t(...item.title)}<small>${item.age}${t(' 分钟前',' min ago')}</small></span>
      <span aria-hidden="true" class="badge ${item.kind === 'cmd' ? 'shell' : ''}">${item.mark}</span></span>
      <span class="content">${content(item)}</span>`;
    card.onclick = () => {
      selected = item;
      $('dialog h3').textContent = t(...item.title);
      $('.detail').innerHTML = item.kind === 'photo' ? content(item) : value(item);
      $('#copyButton').hidden = item.kind === 'photo';
      $('#copyButton span').textContent = t('复制示例','Copy sample');
      $('dialog').showModal();
    };
    cards.append(card);
  }
  if (!cards.childElementCount) {
    const empty = document.createElement('p');
    empty.className = 'empty';
    empty.textContent = t('没有匹配的示例，试试 git', 'No samples found. Try git.');
    cards.append(empty);
  }
  cards.scrollLeft = 0;
}

document.querySelectorAll('[data-en]').forEach(el => el.dataset.zh = el.textContent);
function render() {
  document.documentElement.lang = t('zh-Hans','en');
  document.title = t('Paste — Mac 剪贴板管理工具','Paste — Clipboard manager for Mac');
  document.querySelectorAll('[data-en]').forEach(el => el.textContent = t(el.dataset.zh, el.dataset.en));
  $('#lang').textContent = t('EN','中文');
  $('#lang').ariaLabel = t('Switch to English','切换到中文');
  $('#theme').ariaLabel = t('切换外观','Toggle theme');
  $('#query').placeholder = t('搜索示例','Search samples');
  $('#query').ariaLabel = $('#query').placeholder;
  $('#searchButton').ariaLabel = $('#query').placeholder;
  $('dialog form button').ariaLabel = t('关闭','Close');
  renderVersion();
  renderCards();
}
$('#lang').onclick = () => { english = !english; render(); };
function setTheme(dark) {
  document.body.classList.toggle('dark', dark);
  $('#theme').innerHTML = icon(dark ? 'sun' : 'moon');
}
$('#theme').onclick = () => setTheme(!document.body.classList.contains('dark'));
$('#tabs').onclick = event => {
  const button = event.target.closest('[data-tab]');
  if (!button) return;
  tab = button.dataset.tab;
  $('#query').value = '';
  renderCards();
};
$('#searchButton').onclick = () => {
  const input = $('#query');
  input.hidden = !input.hidden;
  input.value = '';
  if (!input.hidden) input.focus();
  renderCards();
};
$('#query').oninput = renderCards;
$('#query').onkeydown = event => {
  if (event.key === 'Escape') $('#searchButton').click();
};
$('#copyButton').onclick = async () => {
  try {
    await navigator.clipboard.writeText(value(selected));
    $('#copyButton span').textContent = t('已复制','Copied');
  } catch {
    $('#copyButton span').textContent = t('请选择上方内容手动复制','Select the text above to copy');
  }
};
setTheme(false);
render();

// The download is a plain link, independent of the public metadata API.
function renderVersion() {
  const platform = 'macOS 14.0+  ·  Apple Silicon & Intel';
  for (const el of document.querySelectorAll('.meta')) {
    el.textContent = release
      ? `v${release.version}  ·  ${platform}  ·  ${(release.bytes / 1e6).toFixed(1)} MB`
      : `${t('最新正式版', 'Latest release')}  ·  ${platform}`;
  }
  $('#checksum').hidden = !release?.sha256;
  if (release?.sha256) $('#checksum code').textContent = release.sha256;
}

async function loadRelease() {
  const response = await fetch('https://api.github.com/repos/patrickstar-developer/Paste/releases/latest');
  if (!response.ok) return;
  const latest = await response.json();
  const asset = latest.assets.find(item => item.name === 'Paste-macOS.zip');
  if (!asset) return;
  release = {
    version: latest.tag_name.replace(/^v/, ''), bytes: asset.size,
    sha256: asset.digest?.match(/^sha256:([a-f0-9]{64})$/i)?.[1]
  };
  renderVersion();
}
if (!release) loadRelease().catch(() => { /* Keep the static download links. */ });
