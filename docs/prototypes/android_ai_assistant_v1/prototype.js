'use strict';

// Offline UI prototype. All records below are fictional. There are no API or database calls.
const $ = selector => document.querySelector(selector);
const esc = value => String(value ?? '').replace(/[&<>"']/g, ch => ({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[ch]));
const icon = (name, extra = '') => `<img class="icon ${extra}" src="assets/${name}.svg" alt="">`;
const button = (action, text, cls = '', attrs = '') => `<button type="button" data-action="${action}" class="${cls}" ${attrs}>${text}</button>`;
const iconButton = (action, name, label) => button(action, icon(name), 'icon-button', `aria-label="${label}" title="${label}"`);
const tag = (text, color = 'blue') => `<span class="tag ${color}">${esc(text)}</span>`;
const money = value => `¥${Number(value).toLocaleString('zh-CN', {maximumFractionDigits:2})}`;
const date = '2026-10-19';
const pages = [
  ['home', '助手入口', '让纸上的记录，接上诊所的工作。', '随手唤起，不挡住工作', '助手位于现有业务页面之上。拖到另一边，找到顺手的位置；点击进入上次对话。', ['拖动小助手，松手后吸附边缘。','首次点击开始新会话，之后回到上次进度。','底部导航继续使用现有五个入口。'], '拖一下右下角机器人，再点击它。'],
  ['history', '历史会话', '同一份纸表，可以接着聊。', '保留上下文，继续核对', '历史记录只保存在这台手机。已完成与待核对会话分开展示状态，打开不会重新提交。', ['按原会话继续上传、纠错或查看回执。','新任务点击新建，不混用上一批草稿。','切换账号或数据库后隔离会话。'], '先打开“就诊表录入”，再从顶栏返回会话列表。'],
  ['setup', '选择录入内容', '先选范围，再让 AI 动手。', '选择这次要做的事', '默认是只读查询。患者、预约、财务可多选；采购是另一类，单独处理。', ['患者相关支持任意非空组合。','未选模块不会被隐式修改。','采购会一起预览所需材料。'], '试试只勾选预约和财务；也可以全部不选，直接进入查询。'],
  ['upload', '上传与说明', '一张或多张，先把范围说清楚。', '纸表和说明一起发送', '整页有表头更容易核对，也支持局部照片。就诊表默认只处理当天，可说明起始患者和日期。', ['支持拍照、选图、调整图片顺序。','先筛日期与起点，再匹配患者库。','缺少识别依据时补问，不猜着录入。'], '点击“使用示例纸表”，输入“从王测试往下录入”，再发送。'],
  ['patient', '患者相关核对', '每一条都看得清，再确认。', '把识别变成可审核的草稿', '归并患者的重复行，但每行的收费、预约仍各自保留。同名候选由用户选择。', ['点“选择对应患者”查看同名者的基本资料。','点“查看明细”看牙位和每条收费。','在聊天里修改，最后确认最新版本。'], '先选择王测试；再试“收费 2 实收改成 500 元”。'],
  ['purchase', '采购与材料核对', '采购和材料，两份清单一起核对。', '新采购，关联正确的材料', '采购记录全部新增。已有材料直接关联，缺少的材料新增前也会展示，分类只取现有选项。', ['采购清单显示数量、单价、小计。','材料清单显示关联已有或新增。','聊天可修改数量、材料名或分类。'], '试试“采购 2 数量改成 3”，看看合计如何变化。'],
  ['query', '只读查询', '直接问，系统只查不改。', '没选录入内容，就是查询', '查询会话不会获得任何写入能力。结果来自受权限约束的查询；金额有歧义时先问清。', ['查询不局限于当天。','最近一日有多笔同额收费时全部列出。','聊天要求改数据，也不会执行。'], '试试“最近一次谁交了 1000 元”，然后输入“把金额改成 2000”。'],
  ['result', '录入结果', '保存之后，再核对一次结果。', '给出可核实的完成回执', '按实际保存结果展示条数、记录和同步状态。离线保存不等于已经回传 MySQL。', ['成功项不因再次确认重复写入。','失败只重试未完成项。','回查失败时保留待核实状态。'], '从患者核对页实际完成一次演示提交，再来查看这页。'],
  ['settings', 'AI 配置示意', '聊天留本地，Key 加密保存。', '只保留第一版需要的配置', '一个视觉模型、一组配置。聊天和图片保存在本机；数据库仅保存加密后的 Key 与模型配置。', ['Key 不出现在聊天或日志中。','密文在 MySQL 与 SQLite 保持对应。','换设备需要重新输入 Key。'], '这是配置示意；测试和保存不会发起请求，也不会持久化 Key。']
];
const scopeNames = {patient:'患者', appointment:'预约', finance:'财务'};
const confirmationPhrases = new Set(['确认录入','确认提交','确认录入系统','确认提交系统','确认提交到系统','确认录入到系统','提交到系统','录入系统','没问题提交到系统']);
const candidates = [
  {id:'0086', name:'王测试', gender:'男', age:38, phone:'13800000001', address:'城东路 18 号', latest:'2026-10-12'},
  {id:'0215', name:'王测试', gender:'男', age:52, phone:'13800000002', address:'幸福社区 6 栋', latest:'2026-09-27'}
];
const appState = {view:'home', mode:'query', scopes:new Set(), photos:[], messages:[], logs:[], candidate:null, pendingCandidate:null, fee2:300, quantity2:2, materialType:'一次性用品', excluded:new Set(), busy:false, submitted:false, submittedMode:null, receipt:null, sessionId:null, lastView:null, queryMessages:[], uploadHint:'', showQueryResult:false};
const sessions = new Map();
let toastTimer;
let lastModalFocus;
let sessionSequence=0;

function renderNavigation() {
  $('#navigation').innerHTML = pages.map(([id,label], i) => button(`nav:${id}`, `<span class="nav-number">${String(i + 1).padStart(2,'0')}</span>${label}`, `nav-item ${appState.view === id ? 'active' : ''}`, appState.view === id ? 'aria-current="page"' : '')).join('');
  const page = pages.find(p => p[0] === appState.view) || pages[0];
  $('#page-title').textContent = page[2];
  $('#note-title').textContent = page[3];
  $('#note-description').textContent = page[4];
  $('#note-steps').innerHTML = page[5].map(step => `<li>${esc(step)}</li>`).join('');
  $('#try-text').textContent = page[6];
}

function header(title, subtitle = '', back = 'home', avatar = false) {
  return `<header class="app-header">${iconButton(`nav:${back}`, 'arrow-left', '返回')}<div class="header-title ${avatar ? 'with-avatar' : ''}">${avatar ? '<img src="assets/assistant.webp" alt="">' : ''}<div><strong>${title}</strong>${subtitle ? `<small>${subtitle}</small>` : ''}</div></div><div class="header-actions">${iconButton('nav:history','history','历史会话')}${iconButton('nav:settings','settings','AI 设置')}</div></header>`;
}
function bubble(text, role = 'assistant') {
  return `<div class="bubble-row ${role === 'user' ? 'user' : ''}">${role === 'assistant' ? '<img class="bubble-avatar" src="assets/assistant.webp" alt="助手">' : ''}<div class="bubble">${text}</div></div>`;
}
function notice(text, color = '', name = 'info') { return `<div class="notice ${color}">${icon(name)}<div>${text}</div></div>`; }
function scopeStrip() {
  if (appState.mode === 'query') return `<div class="mode-strip"><span class="read-only-label">${icon('lock','sm')}只读查询</span><span class="scope-label">没有数据修改权限</span></div>`;
  return `<div class="mode-strip">${appState.mode === 'purchase' ? tag('采购录入') : [...appState.scopes].map(s => tag(scopeNames[s])).join('')}<span class="scope-label">${appState.mode === 'purchase' ? '按单头日期' : `${date} · 就诊日期`}</span></div>`;
}
function composer(type, placeholder, tools = false) {
  return `<div class="composer">${tools ? `<div class="composer-tools">${button('pick:camera',`${icon('camera','sm')}拍照`,'tool-chip')}${button('pick:album',`${icon('image','sm')}选图`,'tool-chip')}${button('demo-photo','使用示例纸表','tool-chip')}</div>` : ''}<div class="composer-input"><textarea id="chat-input" rows="1" aria-label="聊天输入" placeholder="${placeholder}" ${appState.busy ? 'disabled' : ''}></textarea>${button(`send:${type}`,icon('send','white-icon'),'send-button',`aria-label="发送" ${appState.busy ? 'disabled' : ''}`)}</div><p class="prototype-disclaimer">离线原型 · 固定示例交互 · 不会上传或写入真实数据</p></div>`;
}
function chatLog() { return `<div class="message-log">${appState.logs.map(m => bubble(esc(m.text),m.role)).join('')}</div>`; }
function saveSession() {
  if (!appState.sessionId) return;
  sessions.set(appState.sessionId, {
    ...appState, scopes:[...appState.scopes], excluded:[...appState.excluded],
    photos:appState.photos.map(p => ({...p})), logs:appState.logs.map(m => ({...m})), queryMessages:appState.queryMessages.map(m => ({...m}))
  });
}
function ensureSession() { if (!appState.sessionId) appState.sessionId = `session-${Date.now()}-${++sessionSequence}`; }
function move(view, {preset = false} = {}) {
  closeSheet();
  if (['patient','purchase','query','upload'].includes(appState.view)) appState.lastView = appState.view;
  saveSession();
  if (preset && ['patient','upload'].includes(view) && appState.mode !== 'patient') {
    newSession('patient', false); appState.scopes = new Set(['patient','appointment','finance']);
  }
  if (preset && view === 'purchase' && appState.mode !== 'purchase') newSession('purchase',false);
  if (preset && view === 'query' && appState.mode !== 'query') newSession('query',false);
  appState.view = view;
  render();
}
function render() {
  renderNavigation();
  const renders = {home:renderHome, history:renderHistory, setup:renderSetup, upload:renderUpload, patient:renderPatient, purchase:renderPurchase, query:renderQuery, result:renderResult, settings:renderSettings};
  $('#app').innerHTML = renders[appState.view]();
  if (appState.view === 'home') bindDrag();
  if (appState.view === 'upload') bindPhotoInputs();
  if (['query','patient','purchase'].includes(appState.view)) {
    const area = $('.app-content');
    if (appState.logs.length || appState.queryMessages.length) area.scrollTop = area.scrollHeight;
  }
}

function renderHome() {
  return `<div class="home-header"><div class="spaced"><div><h2>诊所工作台</h2><p class="subtext">2026 年 10 月 19 日 · 星期一</p></div><div class="account-avatar">医</div></div></div><div class="app-content"><div class="welcome"><h3>上午好，开始今天的工作</h3><p>把就诊记录整理好，让每次复诊都有据可查。</p></div><div class="stat-grid">${[['users','24','今日就诊'],['calendar','8','待就诊预约'],['wallet','¥6,800','今日实收'],['bag','2','本月采购单']].map(([i,v,l])=>`<div class="stat-card">${icon(i,'blue-icon')}<strong>${v}</strong><span>${l}</span></div>`).join('')}</div><div class="spaced section-title"><span>接下来的预约</span><span class="subtext">今天</span></div><div class="list-card">${[['10:00','陈示例','复查'],['10:30','李示例','补牙'],['11:00','张示例','洁牙']].map(([time,name,item])=>`<div class="appointment-row"><span class="time-mark">${time}</span><div><strong>${name}</strong><small>${item}</small></div>${tag('已预约','gray')}</div>`).join('')}</div></div><div class="fab-hint">点我录入纸表 · 可拖动</div>${button('open-assistant','<img src="assets/assistant.webp" alt="动态机器人">','assistant-fab','id="assistant-fab" aria-label="打开 AI 助手，可拖动" title="点击聊天，拖动调整位置"')}<nav class="bottom-nav" aria-label="应用主导航">${[['dashboard','仪表盘'],['users','患者'],['calendar','预约'],['bag','业务'],['settings','设置']].map(([i,l],n)=>button(n === 4 ? 'nav:settings':'home-tip',`${icon(i,n === 0 ? 'blue-icon':'')}<span>${l}</span>`,n===0?'active':'')).join('')}</nav>`;
}
function renderHistory() {
  const real = [...sessions.entries()].reverse();
  return `${header('历史会话','仅保存在本机')}<div class="app-content"><div class="history-heading"><span class="section-title">最近的对话</span>${button('new-session',`${icon('plus','sm')}新建`,'text-button title-row')}</div><p class="subtext" style="margin-bottom:16px">每份单据保留一段对话，随时回来继续。</p>${real.map(([id,s])=>historyCard(id,s.mode==='purchase'?'采购单录入':s.mode==='query'?'收费记录查询':'就诊表录入',s.submitted?'已录入':s.view==='upload'?'待上传':'进行中',s.mode==='purchase'?'bag':s.mode==='query'?'search':'users',s.mode==='query'?'只读查询':s.mode==='purchase'?'采购与材料核对':[...s.scopes].map(s=>scopeNames[s]).join(' / '))).join('')}${historyCard('demo-patient','就诊表录入','待核对','users','患者 / 预约 / 财务 · 10 月 19 日')}${historyCard('demo-purchase','采购单录入','待核对','bag','采购 / 材料 · 示例采购单')}${historyCard('demo-query','最近的收费查询','只读','search','查看交了 1000 元的患者')}${notice('关闭对话会保留草稿。打开历史不会重复录入。')}</div>`;
}
function historyCard(id,title,status,i,desc) {return button(`resume:${id}`,`<div class="history-icon">${icon(i,'blue-icon')}</div><div><strong>${title}</strong><p>${desc}</p><div style="margin-top:7px">${tag(status,status==='已录入'?'green':status==='只读'?'gray':'blue')}</div></div>${icon('arrow-right','sm')}`,'history-card');}
function renderSetup() {
  const p = appState.mode==='patient', purchase = appState.mode==='purchase';
  return `${header('新建对话','选择本次录入内容','history')}<div class="app-content"><div class="intro"><h2>这次，想让助手<br>帮你整理什么？</h2><p>选择要录入的内容，也可以直接开始查询。</p></div>${button('mode:patient',`<span class="mode-icon">${icon('users','blue-icon')}</span><span><strong>患者相关</strong><small>就诊登记表中的患者、预约与收费</small></span><span class="choice-dot"></span>`,`mode-card ${p?'selected':''}`)}${p?`<div class="scope-panel"><div class="scope-buttons">${Object.entries(scopeNames).map(([s,n])=>button(`scope:${s}`,n,`scope-chip ${appState.scopes.has(s)?'selected':''}`,`aria-pressed="${appState.scopes.has(s)}"`)).join('')}</div><p>可以多选。只识别并录入勾选的内容。</p></div>`:''}${button('mode:purchase',`<span class="mode-icon">${icon('bag','blue-icon')}</span><span><strong>采购信息</strong><small>识别采购单，关联或新增材料</small></span><span class="choice-dot"></span>`,`mode-card ${purchase?'selected':''}`)}<div class="query-mode-hint">${icon('lock','sm')}<strong> 不选择录入内容，就是只读查询。</strong><br>例如：最近一次谁交了 1000 元？<br>查询模式不能新增、更新或删除数据。</div></div><div class="bottom-action">${button('start',appState.mode==='query'?'开始只读查询':`下一步，上传${purchase?'采购单':'就诊表'}`,'primary-button full')}<p class="subtext">${appState.mode==='query'?'当前：只读查询':purchase?'当前：采购信息':'当前：'+[...appState.scopes].map(s=>scopeNames[s]).join('、')}</p></div>`;
}
function photoCards() {
  return appState.photos.map((p,i)=>`<div class="photo-thumb">${button(`photo:${i}`,`<img src="${esc(p.url)}" alt="第 ${i+1} 张纸表预览">`,'',`aria-label="查看第 ${i+1} 张图片"`)}${button(`remove-photo:${i}`,icon('close'),'remove-photo',`aria-label="移除第 ${i+1} 张图片"`)}<small>图片 ${i+1}${p.demo?' · 示例':''}</small>${i>0?button(`reorder:${i}`,'移到前一张','photo-sort'):''}</div>`).join('');
}
function renderUpload() {
  const purchase = appState.mode==='purchase';
  return `${header('AI 录入助手',purchase?'采购单 · 核对后才录入':'就诊表 · 核对后才录入','history',true)}${scopeStrip()}<div class="app-content chat-content"><div class="day-label">本次对话 · 示例日期 ${date}</div>${bubble(purchase?'把采购单拍给我。<br>我会按单头的日期和供应商整理采购，另列出需要关联或新增的材料。':'把纸质就诊表拍给我。<br>默认只处理 <strong>2026 年 10 月 19 日</strong>的就诊记录。可以说“从王测试往下录入”，或指定其他日期。')}<div class="upload-zone">${icon('upload','blue-icon')}<h3>拍一张，或选择多张纸表</h3><p>推荐带表头的完整页 · 支持局部清晰照片</p><div class="upload-buttons">${button('pick:camera',`${icon('camera','sm')}拍照`,'secondary-button title-row')}${button('pick:album',`${icon('image','sm')}选择图片`,'primary-button title-row')}
</div>${button('demo-photo','使用示例纸表体验','text-button')}</div>${appState.photos.length?`<div class="section-title">待发送图片 · ${appState.photos.length} 张</div><div class="photo-grid">${photoCards()}</div>`:''}<div class="range-box"><div class="spaced"><span>${purchase?'采购日期':'处理范围'}</span><strong>${purchase?'从单头识别':'今天 · 2026-10-19'}</strong></div><p>${purchase?'日期、供应商不在照片里？可以补一张单头，或在聊天中说明。':'“从王测试往下”仍只处理当天；如需其他日期，请同时说明。'}</p></div>${appState.uploadHint?notice(esc(appState.uploadHint)):''}<p class="upload-privacy">正式功能会将照片发送给所配置的 AI 服务识别。此原型仅在本机预览图片，不上传照片；识别结果始终使用虚构示例。</p></div>${composer('upload','可补充：从王测试往下，只录入今天的……',false)}<input id="photo-input" type="file" accept="image/*" multiple hidden><input id="camera-input" type="file" accept="image/*" capture="environment" hidden>`;
}

function scopeHas(key) {return appState.scopes.has(key);}
function patientCount() { return 2 - Number(appState.excluded.has('1')) - Number(appState.excluded.has('2')); }
function patientSummary(index) {
  const lines=[];
  if(scopeHas('patient')) lines.push(`<div class="info-line"><span class="info-label">患者</span><span>${index===1?'追加同日 3 个牙位':'新增基本信息与 1 个牙位'}</span></div>`);
  if(scopeHas('appointment')) lines.push(`<div class="info-line"><span class="info-label">预约</span><span>${index===1?'3 条':'1 条'} · 10-26 / 09:00 · 可修改</span></div>`);
  if(scopeHas('finance')) lines.push(`<div class="info-line"><span class="info-label">收费</span><span>${index===1?'3 条':'1 条'} · 实收 ${money(index===1?1200+appState.fee2:500)}</span></div>`);
  return lines.join('');
}
function renderPatient() {
  if(appState.mode!=='patient') return `${header('患者相关核对')}<div class="app-content">${notice('请先选择患者相关录入内容。')}${button('new-session','选择录入内容','primary-button full')}</div>`;
  if(appState.busy) return loading('正在保存并回查','演示现有保存入口与同步回执；不会操作真实系统。');
  return `${header('AI 录入助手','就诊表 · 草稿核对','history',true)}${scopeStrip()}<div class="app-content chat-content"><div class="day-label">图片 1 · 第 5～8 行 · 虚构示例</div>${bubble(`整理好了，符合范围的记录归为 <strong>2 位患者</strong>。<br>王测试连续 3 行的牙位已归到同日，${scopeHas('finance')?'3 条收费仍分别保留。':'各行信息保留来源。'}<p class="bubble-hint">发现 2 位同名王测试，请选择对应患者。</p>`)}<div class="draft-head spaced"><div><h3>患者相关清单</h3><p>草稿 v${1+appState.logs.filter(m=>m.role==='user').length} · 提交前可继续修改</p></div>${tag('待确认','amber')}</div>${!appState.excluded.has('1')?`<article class="draft-card"><div class="draft-card-top"><div class="spaced"><span class="record-number">患者 1</span>${tag(appState.candidate ? appState.candidate==='new' ? '新增患者' : scopeHas('patient') ? '更新患者' : '已关联' : '待选择', appState.candidate==='new' ? 'green' : appState.candidate ? 'blue' : 'amber')}</div><div class="person-title"><strong>王测试</strong><span class="subtext">男 · 38 岁</span></div><p class="record-source">图片 1 · 第 5、6、7 行 · ${date}</p>${appState.candidate?`<button type="button" data-action="candidates" class="match-notice full" style="background:var(--blue-light);color:var(--blue-text);text-align:left" aria-label="重新选择患者">${appState.candidate==='new'?'已选择作为新患者录入':`已选病历号 ${esc(appState.candidate)} · ${esc(candidates.find(c=>c.id===appState.candidate)?.phone)}`} · 重新选择</button>`:button('candidates',`2 位同名患者，请选择${icon('arrow-right','sm')}`,'candidate-button')}</div><div class="record-summary"><div class="info-line"><span class="info-label">电话</span><span>13800000001</span></div>${appState.candidate==='0215'?'<div class="match-notice">所选患者电话、地址、年龄与纸面不同；查看明细中的原值与新值，确认是否选对。</div>':''}${patientSummary(1)}</div><div class="draft-card-footer"><span class="muted">续行已归并，历史记录保留</span>${button('details:1','查看明细')}</div></article>`:''}${!appState.excluded.has('2')?`<article class="draft-card"><div class="draft-card-top"><div class="spaced"><span class="record-number">患者 2</span>${tag(scopeHas('patient')?'新增患者':'待关联',scopeHas('patient')?'green':'amber')}</div><div class="person-title"><strong>李示例</strong><span class="subtext">女 · 29 岁</span></div><p class="record-source">图片 1 · 第 8 行 · ${date}</p></div><div class="record-summary"><div class="info-line"><span class="info-label">电话</span><span>13900000003</span></div>${patientSummary(2)}${!scopeHas('patient')?'<div class="match-notice">未找到此患者；本次未选择患者录入，不能自动新建。请跳过，或新建包含患者录入的会话。</div>':''}</div><div class="draft-card-footer"><span class="muted">${scopeHas('patient')?'未找到同名患者，拟新增':'未关联患者，不可提交'}</span>${button('details:2','查看明细')}</div></article>`:''}<div class="draft-confirm"><p class="subtext">${appState.submitted?'当前批次已录入，继续查看回执。':canSubmitPatient()?`已核对 ${patientCount()} 位患者 · 本次将按所选模块录入。`:'尚有待选择／关联项，处理完成后才能整批录入。'}</p>${button(appState.submitted?'nav:result':'submit',appState.submitted?'查看录入结果':'确认录入当前清单','primary-button full',!canSubmitPatient()&&!appState.submitted?'disabled':'')}</div><div class="quick-replies" style="margin:13px 0">${scopeHas('finance')?button('quick:收费 2 实收改成 500 元','修改第 2 笔收费'):''}${button('quick:患者 2 不录入','跳过患者 2')}${button('source:visit','查看原始纸表')}</div>${chatLog()}</div>${composer('draft','例如：收费 2 实收改成 500 元')}`;
}
function canSubmitPatient() {
  return patientCount()>0 && (appState.excluded.has('1') || !!appState.candidate) && (appState.excluded.has('2') || scopeHas('patient'));
}
function renderPurchase() {
  if(appState.busy) return loading('正在新增材料与采购单','先保存新材料，再关联采购明细，最后回查结果。');
  const total=40+appState.quantity2*12;
  return `${header('AI 录入助手','采购单 · 草稿核对','history',true)}${scopeStrip()}<div class="app-content chat-content"><div class="day-label">采购单 · 虚构示例</div>${bubble('采购单已整理好，下面两份清单请一起核对。<br>“利多卡因”关联已有材料，“医用棉球”需要新增。')}<div class="range-box"><div class="spaced"><strong>采购日期 · ${date}</strong>${tag('新增采购','green')}</div><p>供应商：示例口腔器材商行</p></div><div class="draft-head"><h3>一、将录入的采购明细</h3><p>纸面单价优先 · 每一项都是新增</p></div><article class="draft-card"><div class="table-wrap"><table class="mini-table"><thead><tr><th>编号 / 材料</th><th>数量 × 单价</th><th>小计</th></tr></thead><tbody><tr><td>采购 1<br>利多卡因 2%<br><small>关联材料 1</small></td><td>5 支 × ¥8</td><td>¥40</td></tr><tr><td>采购 2<br>医用棉球<br><small>关联材料 2</small></td><td>${appState.quantity2} 包 × ¥12</td><td>${money(appState.quantity2*12)}</td></tr></tbody></table></div><div class="total-row"><span>共 2 项 · 1 张新采购单</span><strong>${money(total)}</strong></div></article><div class="draft-head"><h3>二、材料关联与新增</h3><p>已有材料不改名称、分类、参考价</p></div><article class="draft-card"><div class="draft-card-top"><div class="spaced"><span class="record-number">材料 1</span>${tag('关联已有','blue')}</div><div class="material-line"><div><strong>盐酸利多卡因注射液 2%</strong><p>局部麻醉药 · 支 · 编码 M0018<br>纸上写法：利多卡因 2%</p></div></div><p class="subtext">按名称、规格和单位关联，不新增材料。</p></div></article><article class="draft-card"><div class="draft-card-top"><div class="spaced"><span class="record-number">材料 2</span>${tag('新增材料','green')}</div><div class="material-line"><div><strong>医用棉球</strong><p>${esc(appState.materialType)} · 包 · 参考价 ¥12</p></div></div><p class="subtext">未找到对应材料，拟新增并用于采购 2。</p></div></article><div class="draft-confirm"><p class="subtext">新增 1 张采购单、2 条明细、1 条材料。库存沿用现有规则，不额外自动入库。</p>${button(appState.submitted?'nav:result':'submit',appState.submitted?'查看录入结果':'确认录入采购与材料','primary-button full')}</div><div class="quick-replies" style="margin:13px 0">${button('quick:采购 2 数量改成 3','修改采购 2 数量')}${button('quick:材料 2 分类改成牙科耗材','修改材料分类')}${button('source:purchase','查看原始纸表')}</div>${chatLog()}</div>${composer('draft','例如：采购 2 数量改成 3')}`;
}

function renderQuery() {
  return `${header('AI 查询助手','这个对话只查不改','history',true)}${scopeStrip()}<div class="app-content chat-content">${appState.queryMessages.length?'':`<div class="query-welcome"><img src="assets/assistant.webp" alt="动态 AI 助手"><h2>想查什么，直接问我</h2><p>患者、预约、收费和采购记录，<br>用平常说话的方式查询。</p></div>${[['最近一次谁交了 1000 元','最近一次谁交了 1000 元？'],['今天有哪些预约','今天有哪些预约？'],['这个月采购了什么','这个月采购了什么？']].map(([q,l])=>button(`query:${q}`,`${icon('search','sm')}<span>${l}</span>${icon('arrow-right','sm')}`,'query-suggestion')).join('')}${notice('查询结果遵守当前账号权限。本模式不会新增、更新或删除任何信息。','','lock')}`}${appState.queryMessages.map(m=>bubble(m.html || esc(m.text),m.role)).join('')}</div>${composer('query','问一问患者、预约、收费或采购……')}`;
}
function renderResult() {
  const receipt=appState.receipt;
  const purchase=receipt?.mode==='purchase';
  const n=receipt?.count ?? 2;
  const paid=receipt?.paid ?? 2000;
  const rows=receipt?.rows ?? [
    ['患者资料','1 位更新、1 位新增 · 同日牙位已保留'],
    ['预约记录','按纸面来源分别新增 4 条预约'],
    ['收费明细',`新增 4 条 · 实收合计 ${money(paid)}`]
  ];
  return `${header('录入结果',receipt?'当前会话回执':'回执页面示意','history')}<div class="app-content"><div class="success-hero"><div class="success-icon">${icon('check')}</div><h2>${receipt?'本次录入已完成':'录入完成效果示意'}</h2><p>已重新读取保存结果，关键字段核对一致。<br><span class="muted">此处为模拟结果，没有操作真实数据。</span></p></div><div class="result-stats">${purchase?`<div><strong>1</strong><span>采购单</span></div><div><strong>2</strong><span>采购明细</span></div><div><strong>1</strong><span>新增材料</span></div>`:`<div><strong>${n}</strong><span>关联患者</span></div><div><strong>${receipt?.appointmentCount ?? 4}</strong><span>新增预约</span></div><div><strong>${receipt?.financeCount ?? 4}</strong><span>收费明细</span></div>`}</div><div class="section-title">逐项核对结果</div><div class="receipt-list">${rows.map(([title,desc])=>`<div class="receipt-row">${icon('check','blue-icon')}<div><strong>${title}</strong><p>${desc}</p></div>${tag('已回查','green')}</div>`).join('')}</div>${notice('演示状态：已保存并同步。实际使用会区分“已同步”和“本地已保存、待回传”。','green','shield')}<p class="subtext" style="margin:12px 0 20px">同一批次再次确认，不会重复录入。实际记录号和同步状态以保存回执为准。</p>${button('back-draft','返回本次对话','secondary-button full')}${button('new-session','新建对话','primary-button full','style="margin-top:10px"')}</div>`;
}
function renderSettings() {
  return `${header('AI 配置','示意页面 · 不保存真实配置','history')}<div class="app-content"><div class="intro"><h2>连接你的 AI 服务</h2><p>配置一个支持多图识别的视觉模型。</p></div><div class="form-card"><label class="form-field"><span>服务地址</span><input id="provider-url" type="url" placeholder="填写服务商官方 API 地址"><small>正式接入前按服务商官方文档核对。</small></label><label class="form-field"><span>模型标识</span><input id="provider-model" placeholder="填写支持图像识别的模型标识"></label><label class="form-field"><span>API Key</span><input id="provider-key" type="password" placeholder="此原型请勿填写真实 Key" autocomplete="off"><small>正式功能加密后存库，解密密钥留在手机安全存储。</small></label></div><div class="form-card"><div class="section-title">保存位置</div><div class="setting-row"><span>会话和照片</span><span class="muted">仅当前手机</span></div><div class="setting-row"><span>API Key 密文</span><span class="muted">MySQL / SQLite</span></div><div class="setting-row"><span>解密密钥</span><span class="muted">本机安全存储</span></div></div>${notice('换手机后需要重新输入 Key。仅还原数据库不能恢复本机解密密钥。','amber','lock')}${button('test-config','测试连接（演示）','secondary-button full')}${button('save-config','保存配置（演示）','primary-button full','style="margin-top:10px"')}</div>`;
}

function newSession(mode='query', navigate=true) {
  saveSession();
  Object.assign(appState, {mode, scopes:new Set(mode==='patient'?['patient']:[]), photos:[], logs:[], queryMessages:[], candidate:null, pendingCandidate:null, fee2:300, quantity2:2, materialType:'一次性用品', excluded:new Set(), busy:false, submitted:false, receipt:null, sessionId:null, lastView:null, uploadHint:''});
  if(navigate) move('setup');
}
function showSheet(title,body,foot='') {
  lastModalFocus=document.activeElement;
  $('#overlay').innerHTML=`<section class="sheet" role="dialog" aria-modal="true" aria-label="${esc(title)}"><div class="sheet-head"><h3>${title}</h3>${iconButton('close-sheet','close','关闭')}</div><div class="sheet-body">${body}</div>${foot?`<div class="sheet-foot">${foot}</div>`:''}</section>`;
  $('#overlay').hidden=false;
  $('#overlay').querySelector('button, input')?.focus();
}
function closeSheet() {
  if(!$('#overlay')) return;
  $('#overlay').hidden=true;
  $('#overlay').innerHTML='';
  if(lastModalFocus?.isConnected) lastModalFocus.focus();
}
function showCandidates() {
  appState.pendingCandidate=appState.candidate;
  renderCandidates();
}
function renderCandidates() {
  showSheet('选择对应的王测试',`<p class="subtext">查到 2 位同名患者，请按电话、地址等信息判断。选择后，本次归并的 3 行会关联同一个人。</p>${candidates.map(c=>button(`candidate:${c.id}`,`<div class="spaced"><h4>${c.name} <span class="subtext">${c.gender} · ${c.age} 岁</span></h4><span class="candidate-selected-indicator">${appState.pendingCandidate===c.id?icon('check','white-icon'):''}</span></div><dl class="key-value"><dt>病历号</dt><dd>${c.id}</dd><dt>电话</dt><dd>${c.phone}</dd><dt>地址</dt><dd>${c.address}</dd><dt>最近就诊</dt><dd>${c.latest}</dd></dl>`,`candidate-card ${appState.pendingCandidate===c.id?'selected':''}`,`aria-pressed="${appState.pendingCandidate===c.id}"`)).join('')}${scopeHas('patient')?button('candidate-new','都不是，作为新患者录入','text-button full'):''}`,button('confirm-candidate','使用选中的患者','primary-button full',appState.pendingCandidate?'':'disabled'));
}
function showDetails(index) {
  const wang=index==='1';
  const fees=wang?[['收费 1','根管治疗',1200,1000],['收费 2','补牙',300,appState.fee2],['收费 3','复查',200,200]]:[['收费 4','补牙',500,500]];
  showSheet(`患者 ${index} · ${wang?'王测试':'李示例'}`,`<div class="detail-block"><h4>基本信息与来源</h4><dl class="key-value"><dt>就诊日期</dt><dd>${date}</dd><dt>电话</dt><dd>${wang?'13800000001':'13900000003'}</dd><dt>地址</dt><dd>${wang?'城东路 18 号':'新区示例路 8 号'}</dd><dt>来源</dt><dd>图片 1 · 第 ${wang?'5～7':'8'} 行</dd></dl><p class="detail-subline">${wang&&appState.candidate!=='new'?'已有字段保留，纸表空白不清空历史资料。':'新增患者；医生沿用当前账号规则。'}</p>${wang&&appState.candidate==='0215'&&scopeHas('patient')?'<div class="match-notice">拟更新差异：年龄 52 → 38；电话 13800000002 → 13800000001；地址 幸福社区 6 栋 → 城东路 18 号。请确认患者是否选对。</div>':''}</div>${scopeHas('patient')?`<div class="detail-block"><h4>同日牙位 · ${wang?'3':'1'} 个十字</h4><div class="tooth-list">${(wang?['右上 6','左下 6','右下 7']:['左上 6']).map((s,i)=>`<div class="tooth-item"><strong>牙位 ${i+1}</strong>${s}<br><span class="muted">示例象限描述</span></div>`).join('')}</div><p class="detail-subline">正式页面按现有十字图显示，四个象限分别保存；既有牙位不覆盖。</p></div>`:''}${scopeHas('finance')?`<div class="detail-block"><h4>逐行收费明细</h4><table class="mini-table"><thead><tr><th>编号 / 项目</th><th>应收</th><th>实收</th></tr></thead><tbody>${fees.map(([id,n,a,b])=>`<tr><td>${id}<br>${n}</td><td>${money(a)}</td><td>${money(b)}</td></tr>`).join('')}</tbody></table><p class="detail-subline">收费日期复用就诊日期 ${date}。支付方式未选择，加工费沿用页面初始值 0。</p></div>`:''}${scopeHas('appointment')?`<div class="detail-block"><h4>逐行预约</h4>${(wang?['根管复诊','补牙复查','牙周复查']:['补牙复查']).map((n,i)=>`<div class="result-table-row"><div class="spaced"><span>预约 ${wang?i+1:4} · ${n}</span>${tag('新增','green')}</div><p>2026-10-26 · 09:00（页面默认时间）</p></div>`).join('')}</div>`:''}${notice('原始纸表为空白模板，当前内容为虚构演示，非图片实际识别结果。')}`,button('close-sheet','返回核对','secondary-button full'));
}
function toast(message) {
  $('#toast').textContent=message; $('#toast').hidden=false;
  clearTimeout(toastTimer); toastTimer=setTimeout(()=>$('#toast').hidden=true,3600);
}
function loading(title,desc) {return `${header('AI 录入助手','演示处理中','history',true)}<div class="app-content loading-content"><div><img src="assets/assistant.webp" alt="助手处理中"><h3>${title}</h3><p>${desc}</p></div></div>`;}
function bindPhotoInputs() {
  for(const id of ['photo-input','camera-input']) $('#'+id).addEventListener('change',event=>{
    for(const file of event.target.files || []) if(file.type.startsWith('image/')) appState.photos.push({name:file.name,url:URL.createObjectURL(file),demo:false});
    render();
    toast('图片仅在本机预览。发送后仍使用虚构示例，不做真实识别。');
  });
}
function addLog(text,role='assistant') {appState.logs.push({text,role});}
function submitDraft() {
  if(appState.busy) return;
  if(appState.submitted) {move('result');return;}
  if(appState.mode==='query') {toast('只读会话不能录入数据。');return;}
  if(appState.mode==='patient' && !canSubmitPatient()) {addLog('还有待选择或关联的患者，请先处理；未确认的条目不会提交。');render();return;}
  if(appState.mode==='patient' && appState.scopes.size===0) {toast('未选择录入模块，不能提交。');return;}
  appState.busy=true;render();
  const mode=appState.mode;
  setTimeout(()=>{
    const wang=!appState.excluded.has('1'), li=!appState.excluded.has('2');
    const count=Number(wang)+Number(li), detailCount=(wang?3:0)+(li?1:0);
    const paid=(wang?1200+appState.fee2:0)+(li?500:0);
    const rows=[];
    if(mode==='purchase') rows.push(['采购单',`1 张采购单、2 条明细 · 合计 ${money(40+appState.quantity2*12)}`],['材料','1 条关联已有、1 条新增 · 采购材料 ID 已核对']);
    else {
      if(scopeHas('patient')) rows.push(['患者资料',`${count} 位患者 · ${(wang?3:0)+(li?1:0)} 个同日牙位已核对`]);
      if(scopeHas('appointment')) rows.push(['预约记录',`按纸面来源分别新增 ${detailCount} 条预约`]);
      if(scopeHas('finance')) rows.push(['收费明细',`新增 ${detailCount} 条 · 实收合计 ${money(paid)}`]);
    }
    appState.receipt={mode,count,paid,appointmentCount:scopeHas('appointment')?detailCount:0,financeCount:scopeHas('finance')?detailCount:0,rows};
    appState.busy=false;appState.submitted=true;appState.submittedMode=mode;saveSession();move('result');
  },800);
}
function handleDraftText(text) {
  if(appState.submitted) {addLog('本批次已录入，不能改写这份已提交草稿。可以查看回执，或新建录入会话。');return;}
  if(confirmationPhrases.has(text.replace(/[，。！？、\s]/g,''))) {submitDraft();return;}
  if(appState.mode==='purchase') {
    const quantity=text.match(/采购\s*2.*数量.*?(\d+)/);
    const category=text.match(/材料\s*2.*分类.*?(一次性用品|牙科耗材|防护用品|其他)/);
    if(quantity && Number(quantity[1])>0 && Number(quantity[1])<=9999) {appState.quantity2=Number(quantity[1]);addLog(`采购 2 数量已改为 ${appState.quantity2} 包，小计 ${money(appState.quantity2*12)}，合计 ${money(40+appState.quantity2*12)}。上方清单已更新，请重新核对后确认。`);}
    else if(category) {appState.materialType=category[1];addLog(`材料 2 分类已改为“${category[1]}”。采购仍关联该材料，尚未写入系统。`);}
    else addLog('这是固定交互原型。可演示“采购 2 数量改成 3”“材料 2 分类改成牙科耗材”或“确认提交到系统”。真实功能接入后由 AI 理解修改。');
  } else {
    const fee=text.match(/收费\s*2.*实收.*?(\d+(?:\.\d{1,2})?)/);
    if(fee && scopeHas('finance')) {appState.fee2=Number(fee[1]);addLog(`收费 2 的实收已改为 ${money(appState.fee2)}，应收仍为 ¥300。上方清单已更新，当前还没有写入系统。`);}
    else if(/患者\s*2.*(不录入|跳过)/.test(text)) {appState.excluded.add('2');addLog('已跳过患者 2，相关预约和收费也一并移出本次草稿；其他编号保持不变。');}
    else addLog('这是固定交互原型。可演示“收费 2 实收改成 500 元”“患者 2 不录入”或“确认提交到系统”；同名候选请点击列表选择。');
  }
}
function query(text) {
  ensureSession();
  appState.queryMessages.push({role:'user',text});
  if(/改|删|更新|添加|录入|提交/.test(text)) appState.queryMessages.push({role:'assistant',text:'这个会话是只读查询，不能修改数据。需要录入时，请新建会话并选择要录入的内容。'});
  else if(/1000\s*千|一千千/.test(text)) appState.queryMessages.push({role:'assistant',text:'“1000 千块”金额有歧义：你指 1000 元，还是 100 万元？请明确金额后再查询。'});
  else if(/1000|一千/.test(text)) appState.queryMessages.push({role:'assistant',html:`实收 1000 元的最近收费日期是 <strong>${date}</strong>，有 2 条同日记录：<div class="result-table-row"><div class="spaced"><strong>王测试 <span class="subtext">0086</span></strong><span class="amount">¥1,000</span></div><p>根管治疗 · 收费日期 ${date}</p></div><div class="result-table-row"><div class="spaced"><strong>陈示例 <span class="subtext">0132</span></strong><span class="amount">¥1,000</span></div><p>修复治疗 · 收费日期 ${date}</p></div><p class="bubble-hint">同日未记录收费时刻，无法判断两人先后。以上为虚构查询示例。</p>`});
  else if(/预约/.test(text)) appState.queryMessages.push({role:'assistant',html:`今天的预约示例：<div class="result-table-row"><strong>10:00 · 陈示例</strong><p>复查 · 已预约</p></div><div class="result-table-row"><strong>10:30 · 李示例</strong><p>补牙 · 已预约</p></div><p class="bubble-hint">原型只展示虚构记录，没有连接真实数据库。</p>`});
  else if(/采购/.test(text)) appState.queryMessages.push({role:'assistant',text:'本月示例采购：10 月 19 日，示例口腔器材商行，2 项材料，合计 64 元。这是虚构的演示查询结果。'});
  else appState.queryMessages.push({role:'assistant',text:'这是离线原型，可以演示“最近一次谁交了 1000 元”“今天有哪些预约”“这个月采购了什么”。实际功能将查询当前账号可访问的真实记录。'});
  render();saveSession();
}
function send(type, supplied) {
  const text=supplied ?? $('#chat-input')?.value.trim() ?? '';
  if(type==='query') {if(text)query(text);return;}
  if(type==='upload') {
    if(!appState.photos.length) {toast('请先选择图片，或使用示例纸表。');return;}
    ensureSession();
    if(text) addLog(text,'user');
    addLog('原型演示：未识别照片内容；以下使用固定虚构数据，展示范围说明、核对和提交交互。');
    if(text && /日期|昨天|前天|全部|从|往下/.test(text)) addLog(`已收到范围说明“${text}”。真实功能会先解析并展示生效范围，再查询数据库；本原型仍显示 2026-10-19 示例。`);
    move(appState.mode==='purchase'?'purchase':'patient');return;
  }
  if(text) {addLog(text,'user');handleDraftText(text);if(!appState.busy)render();saveSession();}
}

document.addEventListener('click', event=>{
  const target=event.target.closest('[data-action]');
  if(!target || target.disabled) return;
  const action=target.dataset.action;
  const split=action.indexOf(':');
  const name=split<0?action:action.slice(0,split), value=split<0?'':action.slice(split+1);
  if(appState.busy && !['close-sheet'].includes(name)) {toast('演示保存中，请稍候。');return;}
  switch(name) {
    case 'nav': if(value==='setup')newSession();else move(value,{preset:true});break;
    case 'new-session':newSession();break;
    case 'open-assistant': if(target.dataset.dragged==='true'){target.dataset.dragged='false';break;}if(appState.sessionId)move(appState.submitted?'result':appState.lastView||'upload');else move('setup');break;
    case 'mode':appState.mode=appState.mode===value?'query':value;appState.scopes=new Set(appState.mode==='patient'?['patient']:[]);render();break;
    case 'scope':appState.scopes.has(value)?appState.scopes.delete(value):appState.scopes.add(value);if(!appState.scopes.size)appState.mode='query';render();break;
    case 'start':ensureSession();move(appState.mode==='query'?'query':'upload');break;
    case 'resume':if(sessions.has(value)){const s=sessions.get(value);Object.assign(appState,{...s,scopes:new Set(s.scopes),excluded:new Set(s.excluded),logs:s.logs.map(m=>({...m})),photos:s.photos.map(p=>({...p})),queryMessages:s.queryMessages.map(m=>({...m}))});move(s.submitted?'result':s.lastView||(['patient','purchase','query','upload'].includes(s.view)?s.view:'upload'));}else{newSession(value==='demo-purchase'?'purchase':value==='demo-query'?'query':'patient',false);if(appState.mode==='patient')appState.scopes=new Set(['patient','appointment','finance']);ensureSession();move(appState.mode==='purchase'?'purchase':appState.mode==='query'?'query':'patient');}break;
    case 'pick':$(value==='camera'?'#camera-input':'#photo-input').click();break;
    case 'demo-photo':appState.photos.push({name:'示例纸表',url:`assets/${appState.mode==='purchase'?'purchase':'visit'}-form.png`,demo:true});render();toast('已添加示例纸表。可重复添加，体验多图顺序。');break;
    case 'remove-photo':{const p=appState.photos.splice(Number(value),1)[0];if(p&&!p.demo)URL.revokeObjectURL(p.url);render();break;}
    case 'reorder':{const i=Number(value);[appState.photos[i-1],appState.photos[i]]=[appState.photos[i],appState.photos[i-1]];render();break;}
    case 'photo':{const p=appState.photos[Number(value)];showSheet('图片预览',`<p class="subtext">${esc(p.name)} · 仅本机预览</p><img class="sheet-image" src="${esc(p.url)}" alt="所选纸表原图">`);break;}
    case 'source':showSheet('原始纸表',`<p class="subtext">主人提供的空白模板。原型中的姓名、牙位和金额均为虚构示例。</p><img class="sheet-image" src="assets/${value==='purchase'?'purchase':'visit'}-form.png" alt="原始空白纸表">`);break;
    case 'send':send(value);break;
    case 'quick':send('draft',value);break;
    case 'query':query(value);break;
    case 'details':showDetails(value);break;
    case 'candidates':showCandidates();break;
    case 'candidate':appState.pendingCandidate=value;renderCandidates();break;
    case 'candidate-new':appState.pendingCandidate='new';showSheet('作为新患者录入',notice('将新增一位王测试，不会修改两位同名患者。正式功能会在完整草稿中展示新增必填字段。','amber'),button('confirm-candidate','确认选择新增患者','primary-button full'));break;
    case 'confirm-candidate':appState.candidate=appState.pendingCandidate;closeSheet();addLog(appState.candidate==='new'?'王测试已改为新增患者，三行牙位、预约和收费会关联这位新患者。请核对后再录入。':`已选择病历号 ${appState.candidate} 的王测试。三行记录关联到同一个人；尚未写入系统。`);render();saveSession();break;
    case 'close-sheet':closeSheet();break;
    case 'submit':ensureSession();submitDraft();break;
    case 'back-draft':if(!appState.receipt){newSession('patient',false);appState.scopes=new Set(['patient','appointment','finance']);move('patient');}else move(appState.receipt.mode==='purchase'?'purchase':'patient');break;
    case 'test-config':toast('演示：这里将检查模型的图片与结构化输出能力。当前未发起网络请求。');break;
    case 'save-config':if($('#provider-key'))$('#provider-key').value='';toast('这是配置示意，未保存地址、模型或 Key。');break;
    case 'home-tip':toast('本原型只演示 AI 助手，业务页面请在现有 App 中使用。');break;
  }
});
document.addEventListener('keydown',event=>{
  if(event.key==='Escape')closeSheet();
  if(event.key==='Tab'&&!$('#overlay').hidden){const focusable=[...$('#overlay').querySelectorAll('button:not(:disabled),a,input,select,textarea')];const first=focusable[0],last=focusable.at(-1);if(event.shiftKey&&document.activeElement===first){last.focus();event.preventDefault();}else if(!event.shiftKey&&document.activeElement===last){first.focus();event.preventDefault();}}
  if(event.key==='Enter'&&!event.shiftKey&&event.target.id==='chat-input'&&!event.isComposing){event.preventDefault();send(appState.view==='query'?'query':appState.view==='upload'?'upload':'draft');}
});
$('#overlay').addEventListener('click',event=>{if(event.target===$('#overlay'))closeSheet();});

let fabPosition=null;
function bindDrag() {
  const fab=$('#assistant-fab'),parent=$('#app');
  if(fabPosition){fab.style.left=fabPosition.x+'px';fab.style.top=Math.max(5,Math.min(fabPosition.y,parent.clientHeight-145))+'px';fab.style.right='auto';fab.style.bottom='auto';}
  let start=null;
  fab.addEventListener('pointerdown',e=>{const r=fab.getBoundingClientRect();start={x:e.clientX,y:e.clientY,originX:fab.offsetLeft,originY:fab.offsetTop,dragged:false,offsetX:e.clientX-r.left,offsetY:e.clientY-r.top};fab.setPointerCapture(e.pointerId);fab.dataset.dragged='false';});
  fab.addEventListener('pointermove',e=>{if(!start)return;if(Math.hypot(e.clientX-start.x,e.clientY-start.y)>7)start.dragged=true;if(!start.dragged)return;const r=parent.getBoundingClientRect();const x=Math.max(7,Math.min(parent.clientWidth-fab.offsetWidth-7,e.clientX-r.left-start.offsetX));const y=Math.max(10,Math.min(parent.clientHeight-fab.offsetHeight-78,e.clientY-r.top-start.offsetY));fab.style.left=x+'px';fab.style.top=y+'px';fab.style.right='auto';fab.style.bottom='auto';});
  const end=()=>{if(!start)return;if(start.dragged){const left=fab.offsetLeft<parent.clientWidth/2?9:parent.clientWidth-fab.offsetWidth-9;fab.style.left=left+'px';fabPosition={x:left,y:fab.offsetTop};fab.dataset.dragged='true';const hint=$('.fab-hint');if(hint)hint.hidden=true;}start=null;};
  fab.addEventListener('pointerup',end);fab.addEventListener('pointercancel',end);
}
window.addEventListener('hashchange',()=>{const target=location.hash.slice(1);if(pages.some(p=>p[0]===target))move(target,{preset:true});});
if(pages.some(p=>p[0]===location.hash.slice(1)))move(location.hash.slice(1),{preset:true});else render();
