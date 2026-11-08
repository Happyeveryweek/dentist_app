'use strict';

// 独立的示例数据，仅用于预览交互，不读取患者数据或连接应用服务。
const TODAY = '2026-11-06';
const EARLIEST = '2019-10-24';
const ROOT_ICONS = '../../../android_app/assets/icons/';
const PALETTE = ['#3d9e8c', '#89b7a6', '#94a6bf', '#c6ab82', '#bda5b8', '#b5c5c0'];
const GENDER_COLORS = ['#7398b8', '#be8ba0', '#c4cfc8'];
const MONTHS = [];
for (let year = 2019, month = 10; year < 2026 || (year === 2026 && month <= 11);) {
  MONTHS.push(`${year}-${String(month).padStart(2, '0')}`);
  if (++month === 13) { month = 1; year++; }
}
const weights = MONTHS.map((_, i) => Math.max(2, Math.round(24 + Math.sin(i * .69) * 14 + Math.cos(i * .33) * 7 + i * .07)));
let counts = weights.map(w => Math.floor(w / weights.reduce((a, b) => a + b, 0) * 2165));
for (let i = counts.reduce((a, b) => a + b, 0); i < 2165; i++) counts[(i * 13) % counts.length]++;
const ADDRESS_GROUPS = [
  ['其他', 656, '其他地址'], ['大楼庄', 198, '大楼庄'], ['全庄', 106, '全庄'],
  ['袁庄', 85, '袁庄'], ['裴李岗', 83, '裴李岗'], ['张庄', 82, '张庄'],
  ['马庄', 82, '马庄'], ['李庄', 82, '李庄'], ['东街', 82, '城区东街'],
  ['西街', 82, '城区西街'], ['北街', 82, '城区北街'], ['南街', 82, '城区南街'],
  ['杨庄', 82, '杨庄'], ['新村', 82, '新村'], ['赵庄', 82, '赵庄'],
  ['刘庄', 82, '刘庄'], ['河东', 82, '河东'], ['未填写', 53, '未填写'],
];
const addressValues = ADDRESS_GROUPS.flatMap(([label, count, full]) => Array.from({length: count}, (_, i) => ({label, full: full === '其他地址' ? `其他地址 · 示例村 ${i % 8 + 1}` : full === '未填写' ? full : `${full} · 示例街 ${i % 3 + 1}`})));
const AGES = [...Array.from({length: 2008}, (_, i) => i % 3 + (i < 400 ? 1 : 0)), ...Array(29).fill(25), ...Array(34).fill(38), ...Array(36).fill(53), ...Array(58).fill(70)];
const NAMES = ['陈晨', '林沐', '周予安', '徐若宁', '顾星然', '许明', '宋晓', '程一然'];
const PATIENTS = [];
for (let m = 0, id = 0; m < MONTHS.length; m++) {
  for (let n = 0; n < counts[m]; n++, id++) {
    const sequence = (id * 313) % 2165;
    const age = AGES[sequence];
    const gender = sequence < 1062 ? '男' : sequence < 2144 ? '女' : '未填写';
    const address = addressValues[(id * 307) % 2165];
    const day = m === 0 ? 24 + n % 8 : m === MONTHS.length - 1 ? 1 + n % 6 : 1 + n % 28;
    const first = `${MONTHS[m]}-${String(day).padStart(2, '0')}`;
    const visits = [first];
    if (id % 3 !== 0) {
      const later = m + 1 + id % 10;
      if (later < MONTHS.length) {
        visits.push(`${MONTHS[later]}-03`);
        if (id % 2 === 0) visits.push(`${MONTHS[later]}-04`);
      }
    }
    PATIENTS.push({id: id + 1, name: NAMES[id % NAMES.length], age, gender, address, first, visits});
  }
}
const states = new Map();
const chartColors = {first: '#299b87', visits: '#87a8b1'};

function esc(value) { return String(value).replace(/[&<>"']/g, char => ({'&':'&amp;', '<':'&lt;', '>':'&gt;', '"':'&quot;', "'":'&#39;'}[char])); }
function icon(name, extra = '') { return `<span class="mi ${extra}" style="--icon:url('${MATERIAL_ICON_URLS[name]}')" aria-hidden="true"></span>`; }
function iconButton(name, label, action) { return `<button class="icon-button" aria-label="${label}" title="${label}" data-action="${action}">${icon(name)}</button>`; }
function formatDate(value) { return value.replaceAll('-', '.'); }
function inRange(value, s) { return value >= s.start && value <= s.end; }
function ageKey(age) { return age <= 18 ? '0–18 岁' : age <= 30 ? '19–30 岁' : age <= 45 ? '31–45 岁' : age <= 60 ? '46–60 岁' : '60 岁以上'; }
function snapshot(s) {
  const first = PATIENTS.filter(p => inRange(p.first, s));
  const months = MONTHS.filter(m => m >= s.start.slice(0, 7) && m <= s.end.slice(0, 7));
  const monthlyFirst = months.map(month => first.filter(p => p.first.startsWith(month)).length);
  const monthlyVisits = months.map(month => PATIENTS.filter(p => p.visits.some(date => date.startsWith(month) && inRange(date, s))).length);
  const genders = ['男', '女', '未填写'].map(label => ({label, members: first.filter(p => p.gender === label)}));
  const ages = ['0–18 岁', '19–30 岁', '31–45 岁', '46–60 岁', '60 岁以上'].map(label => ({label, members: first.filter(p => ageKey(p.age) === label)}));
  const addresses = ADDRESS_GROUPS.map(([label]) => ({label, members: first.filter(p => p.address.label === label)})).filter(x => x.members.length).sort((a, b) => b.members.length - a.members.length);
  return {first, months, monthlyFirst, monthlyVisits, genders, ages, addresses, average: first.length ? (first.reduce((sum, p) => sum + p.age, 0) / first.length).toFixed(1) : '—'};
}
function percentage(count, total) { return total ? (count / total * 100).toFixed(1) : '0.0'; }
function kpi(label, value, unit, note, color, name, group) {
  return `<button class="kpi" style="--metric-color:${color}" data-action="kpi" data-group="${group}" aria-label="${label} ${value}${unit}"><span class="kpi-label">${label}${icon(name)}</span><span class="kpi-number">${value}<small>${unit}</small></span><span class="kpi-note">${note}</span></button>`;
}
function chartCard(kind, large = false) {
  const first = kind === 'first';
  return `<section class="card"><div class="card-head"><h3>${first ? '月度初诊患者趋势' : '月度就诊患者趋势（含复诊）'}</h3><span class="card-tag">${first ? '初诊' : '含复诊'}</span></div><p class="card-subtitle">${first ? '首次就诊患者数' : '每位患者每月仅计 1 人'} · 按月统计</p><div class="line-chart ${large ? 'large' : ''}" data-kind="${kind}" data-large="${large}"><div class="y-axis" aria-hidden="true"></div><div class="plot-scroll"><canvas role="img" aria-label="${first ? '初诊患者' : '含复诊就诊患者'}月度折线面积图，点击月份查看患者"></canvas></div></div><div class="chart-foot"><span>${large ? '左右滑动查看月份' : '最近月份概览'}</span><strong>${large ? '点击月份查看患者' : '查看完整趋势 ›'}</strong></div></section>`;
}
function distributionLink(title, detail, name, group) {
  return `<button class="distribution-link" data-action="distribution" data-group="${group}">${icon(name)}<span>${title}</span><small>${detail}</small>${icon('chevron_right', 'arrow')}</button>`;
}
function overview(s, d) {
  const total = d.first.length;
  return `<div class="scope-caption"><span>所选范围内初诊患者</span><button data-action="rules">统计说明 ${icon('info')}</button></div><div class="kpi-grid">${kpi('患者总数', total.toLocaleString('en-US'), '人', '当前可见患者', '#419b89', 'people', 'all')}${kpi('平均年龄', d.average, '岁', '按当前范围计算', '#c49a61', 'cake', 'age')}${kpi('男性患者', d.genders[0].members.length.toLocaleString('en-US'), '人', `占比 ${percentage(d.genders[0].members.length,total)}%`, '#7398b8', 'male', 'male')}${kpi('女性患者', d.genders[1].members.length.toLocaleString('en-US'), '人', `占比 ${percentage(d.genders[1].members.length,total)}%`, '#be8ba0', 'female', 'female')}</div>${chartCard('first')}${chartCard('visits')}<div class="section-label">患者画像<span>点击查看分布</span></div><div class="distribution-links">${distributionLink('地址分布', `${d.addresses.length} 类地址`, 'location_on', 'address')}${distributionLink('年龄分布', '5 个年龄段', 'cake', 'age')}${distributionLink('性别分布', d.genders[2].members.length ? `含未填写 ${d.genders[2].members.length} 人` : '男／女', 'people', 'gender')}</div>`;
}
function donutCard(s, d, group, title, tag) {
  const groups = group === 'address' ? d.addresses : group === 'age' ? d.ages : d.genders;
  const shown = group === 'address' && !s.expandedAddress ? groups.slice(0, 5) : groups;
  const colors = group === 'gender' ? GENDER_COLORS : PALETTE;
  return `<section class="card" data-donut-group="${group}"><div class="card-head"><h3>${title}</h3><span class="card-tag">${tag}</span></div><div class="donut-row"><div class="donut"><canvas role="img" aria-label="${title}环形图，点击扇区查看患者"></canvas><div class="donut-center"><b>${d.first.length.toLocaleString('en-US')}</b><span>患者总数</span></div></div><div class="legend">${shown.map((item, i) => `<button class="legend-row" data-action="group" data-group="${group}" data-index="${i}" ${!item.members.length ? 'disabled' : ''}><span class="legend-dot" style="--slice:${colors[i % colors.length]}"></span><span class="legend-text">${item.label}</span><span class="legend-value">${item.members.length}<small>${percentage(item.members.length,d.first.length)}%</small></span>${icon('chevron_right')}</button>`).join('')}</div></div>${group === 'address' && groups.length > 5 ? `<button class="expand-rows" data-action="expand-address">${s.expandedAddress ? '收起地址' : `查看全部 ${groups.length} 类地址`}${icon('expand_more')}</button>` : ''}${group === 'gender' && d.genders[2].members.length ? '<p class="small-note">未填写性别单独列出，所有占比按患者总数计算。</p>' : ''}</section>`;
}
function distribution(s, d) {
  return `<div class="scope-caption"><span>所选范围内初诊患者分布</span><button data-action="rules">统计说明 ${icon('info')}</button></div>${donutCard(s,d,'address','地址分布','可下钻')}${donutCard(s,d,'age','年龄分布','5 个年龄段')}${donutCard(s,d,'gender','性别分布','点击筛选')}`;
}
function render(s) {
  const frame = document.getElementById(s.id);
  if (s.view === 'list') { renderList(s, frame); return; }
  const d = snapshot(s); s.data = d;
  frame.innerHTML = `<div class="app"><header class="app-header">${iconButton('arrow_back','返回患者管理','back')}<span class="title">患者统计</span>${iconButton('refresh','刷新统计','refresh')}</header><div class="range-controls"><button class="range-button" data-action="date">${icon('calendar_today')}<span class="date-label">${formatDate(s.start)} — ${formatDate(s.end)}</span><span class="range-kind">${s.preset === 'all' ? '全部时间' : s.preset === 'custom' ? '自定义' : '日期范围'}</span>${icon('expand_more')}</button><div class="presets" aria-label="日期快捷筛选">${[['all','全部'],['month','本月'],['lastMonth','上个月'],['thisYear','今年'],['lastYear','上一年'],['30','30天'],['90','90天'],['half','半年'],['year','一年']].map(([key,label]) => `<button class="preset" data-action="preset" data-preset="${key}" aria-pressed="${s.preset === key}">${label}</button>`).join('')}</div></div><nav class="stats-tabs" aria-label="统计内容" role="tablist">${[['overview','概览'],['trends','就诊趋势'],['distribution','人群分布']].map(([key,label]) => `<button role="tab" aria-selected="${s.tab===key}" data-action="tab" data-tab="${key}">${label}</button>`).join('')}</nav><div class="app-scroll" role="tabpanel">${s.tab === 'overview' ? overview(s,d) : s.tab === 'distribution' ? distribution(s,d) : `<div class="scope-caption"><span>初诊与复诊分别查看</span><button data-action="rules">统计说明 ${icon('info')}</button></div>${chartCard('first',true)}${chartCard('visits',true)}<div class="trend-annotation">${icon('info')}<span>同一患者同月多次就诊只计 1 人。就诊趋势包含以前初诊、当前范围内复诊的患者。</span></div>`}</div></div>`;
  const presets = frame.querySelector('.presets');
  const activePreset = presets.querySelector('[aria-pressed=true]');
  if (activePreset) presets.scrollLeft = Math.max(0,activePreset.offsetLeft - presets.offsetLeft - presets.clientWidth + activePreset.offsetWidth + 8);
  requestAnimationFrame(() => drawCharts(s));
}
function renderList(s, frame) {
  frame.innerHTML = `<div class="app"><div class="patient-header"><div class="patient-title-row"><h3>患者管理</h3>${iconButton('bar_chart','查看患者统计','open-stats')}${iconButton('add','新增患者','add')}</div><p class="patient-meta">共 2165 人 · 第 1/37 页</p><label class="searchbox">${icon('search')}<input type="search" placeholder="搜姓名、手机或病历号" aria-label="搜索患者"></label><div class="patient-filters"><button data-action="filter">筛选</button><button data-action="sort">按修改时间 ${icon('tune')}</button></div><p class="patient-scope">共 2165 人 · 第 1/37 页</p></div><div class="patient-list">${rosterRows(PATIENTS.slice(-8).reverse(),true)}</div><button class="floating-add icon-button" data-action="add" title="新增患者" aria-label="新增患者">${icon('add')}</button><nav class="bottom-nav" aria-label="主导航">${[['dashboard','仪表盘'],['patients','患者'],['calendar','预约'],['business','业务'],['settings','设置']].map(([id,label]) => `<button data-action="nav" data-nav="${id}" ${id==='patients'?'aria-current="page"':''}><span class="nav-icon"><img src="${ROOT_ICONS}android_color_${id}.png" alt=""></span><span>${label}</span></button>`).join('')}</nav></div>`;
  frame.querySelector('input').addEventListener('input', event => {
    const value = event.target.value.trim();
    const rows = PATIENTS.slice(-8).reverse().filter(p => p.name.includes(value) || String(p.id).includes(value));
    frame.querySelector('.patient-list').innerHTML = rows.length ? rosterRows(rows,true) : '<p class="empty-list">没有找到对应患者</p>';
  });
}
function rosterRows(members, actions = false) {
  return members.map(p => `<div class="patient-row"><div class="avatar ${p.gender==='女'?'rose':''}">${p.name[0]}</div><div class="patient-identity"><button data-action="patient" data-id="${p.id}"><strong>${p.name}</strong><span>#${p.id}</span></button><p>${p.gender} · ${p.age} 岁 · ${actions ? '138****' + String(p.id).padStart(4,'0') : p.first + ' 初诊'}</p></div>${actions ? `<div class="patient-actions">${iconButton('edit',`编辑${p.name}`,'edit')}${iconButton('delete_outline',`删除${p.name}`,'delete')}</div>` : icon('chevron_right')}</div>`).join('');
}
function drawCharts(s) {
  const frame = document.getElementById(s.id);
  if (frame.closest('[hidden]') || s.view === 'list') return;
  const d = s.data;
  frame.querySelectorAll('.line-chart').forEach(block => {
    const kind = block.dataset.kind;
    const large = block.dataset.large === 'true';
    const values = kind === 'first' ? d.monthlyFirst : d.monthlyVisits;
    const indexes = large ? values.map((_,i)=>i) : values.map((_,i)=>i).slice(-7);
    const selected = indexes.map(i=>values[i]);
    const canvas = block.querySelector('canvas');
    const scroller = block.querySelector('.plot-scroll');
    const visiblePoints = Math.min(7, indexes.length);
    const stride = (scroller.clientWidth - 25) / Math.max(1, visiblePoints - 1);
    const width = large ? Math.max(scroller.clientWidth, (indexes.length - 1) * stride + 25) : scroller.clientWidth;
    const height = block.clientHeight;
    const max = Math.max(1,...selected);
    const step = max <= 5 ? 1 : max <= 20 ? 5 : max <= 50 ? 10 : max <= 100 ? 20 : Math.ceil(max/5/10)*10;
    const upper = Math.ceil(max/step)*step || 1;
    const top = 8, bottom = height-26;
    const ticks = upper / step;
    block.querySelector('.y-axis').innerHTML = Array.from({length:ticks+1},(_,i)=>`<span style="top:${top + (bottom-top)*i/ticks}px">${upper-i*step}</span>`).join('');
    const ctx = setupCanvas(canvas,width,height);
    ctx.strokeStyle = '#ecf1ed'; ctx.lineWidth = 1;
    for(let i=0;i<=ticks;i++){ const y=top+(bottom-top)*i/ticks;ctx.beginPath();ctx.moveTo(0,y);ctx.lineTo(width,y);ctx.stroke(); }
    const points = selected.map((v,i)=>({x:12+(width-25)*(selected.length===1?.5:i/(selected.length-1)),y:bottom-v/upper*(bottom-top)}));
    const path = () => { if(!points.length)return;ctx.moveTo(points[0].x,points[0].y);for(let i=1;i<points.length;i++){const a=points[i-1],b=points[i],mid=(a.x+b.x)/2;ctx.bezierCurveTo(mid,a.y,mid,b.y,b.x,b.y);} };
    if(points.length){
      const gradient=ctx.createLinearGradient(0,top,0,bottom);gradient.addColorStop(0,kind==='first'?'#299b8736':'#87a8b136');gradient.addColorStop(1,kind==='first'?'#299b8704':'#87a8b104');
      ctx.beginPath();path();ctx.lineTo(points.at(-1).x,bottom);ctx.lineTo(points[0].x,bottom);ctx.closePath();ctx.fillStyle=gradient;ctx.fill();
      ctx.beginPath();path();ctx.strokeStyle=chartColors[kind];ctx.lineWidth=2.2;ctx.lineCap='round';ctx.stroke();
      points.forEach(point=>{ctx.beginPath();ctx.arc(point.x,point.y,3,0,Math.PI*2);ctx.fillStyle=chartColors[kind];ctx.fill();ctx.strokeStyle='#fff';ctx.lineWidth=1.3;ctx.stroke();});
    }
    ctx.font='9px Noto, sans-serif';ctx.fillStyle='#687a6f';ctx.textAlign='center';
    indexes.forEach((index,i)=>{const label=d.months[index].slice(2).replace('-','.');ctx.fillText(label,points[i].x,height-7);});
    canvas.onclick = event => {
      if(!indexes.length)return;
      const x=event.offsetX;const point=points.reduce((best,p,i)=>Math.abs(p.x-x)<Math.abs(points[best].x-x)?i:best,0);
      const month=d.months[indexes[point]];
      const members=kind==='first'?d.first.filter(p=>p.first.startsWith(month)):PATIENTS.filter(p=>p.visits.some(v=>v.startsWith(month)&&inRange(v,s)));
      openRoster(s,`${month.replace('-','年')}月 · ${kind==='first'?'初诊患者':'就诊患者'}`,members);
    };
    if (large) scroller.scrollLeft = Math.max(0,width-scroller.clientWidth);
    const foot=block.nextElementSibling;
    if(!large) { foot.style.cursor='pointer';foot.onclick=()=>{s.tab='trends';render(s);}; }
  });
  frame.querySelectorAll('[data-donut-group]').forEach(card => {
    const group=card.dataset.donutGroup;
    const groups=group==='address'?d.addresses:group==='age'?d.ages:d.genders;
    const colors=group==='gender'?GENDER_COLORS:PALETTE;
    const canvas=card.querySelector('canvas');const ctx=setupCanvas(canvas,98,98);
    let angle=-Math.PI/2;const total=d.first.length;
    if(!total){ctx.beginPath();ctx.arc(49,49,40,0,Math.PI*2);ctx.strokeStyle='#edf3ee';ctx.lineWidth=13;ctx.stroke();return;}
    const segments=[];
    groups.forEach((item,i)=>{if(!item.members.length)return;const sweep=item.members.length/total*Math.PI*2;const gap=Math.min(.008,sweep/4);ctx.beginPath();ctx.arc(49,49,40,angle+gap,angle+sweep-gap);ctx.strokeStyle=colors[i%colors.length];ctx.lineWidth=13;ctx.stroke();segments.push({start:angle,end:angle+sweep,index:i});angle+=sweep;});
    canvas.onclick=event=>{const dx=event.offsetX-49,dy=event.offsetY-49,r=Math.hypot(dx,dy);if(r<28||r>48)return;let a=Math.atan2(dy,dx);if(a< -Math.PI/2)a+=Math.PI*2;const hit=segments.find(part=>a>=part.start&&a<part.end);if(hit)openGroup(s,group,hit.index);};
  });
}
function setupCanvas(canvas,width,height){const dpr=window.devicePixelRatio||1;canvas.width=Math.round(width*dpr);canvas.height=Math.round(height*dpr);canvas.style.width=width+'px';canvas.style.height=height+'px';const ctx=canvas.getContext('2d');ctx.scale(dpr,dpr);return ctx;}
function openSheet(s,title,subtitle,body){
  const frame=document.getElementById(s.id);
  if(!frame.querySelector('.overlay'))s.previousFocus=document.activeElement;
  frame.querySelector('.overlay')?.remove();
  const overlay=document.createElement('div');overlay.className='overlay';overlay.innerHTML=`<section class="sheet" role="dialog" aria-modal="true" aria-label="${esc(title)}"><div class="sheet-handle"></div><div class="sheet-header"><div><h4>${esc(title)}</h4><p>${esc(subtitle)}</p></div>${iconButton('close','关闭面板','close-sheet')}</div><div class="sheet-body">${body}</div></section>`;
  overlay.addEventListener('click',event=>{if(event.target===overlay)closeSheet(s);});frame.querySelector('.app').append(overlay);overlay.querySelector('button')?.focus({preventScroll:true});
}
function closeSheet(s){document.getElementById(s.id).querySelector('.overlay')?.remove();if(s.previousFocus?.isConnected)s.previousFocus.focus({preventScroll:true});}
function openRoster(s,title,members){openSheet(s,title,`共 ${members.length} 人 · 仅展示示例患者`,members.length?`<div class="sheet-roster">${rosterRows(members.slice(0,15))}</div>${members.length>15?'<p class="sheet-footer-note">设计稿仅预览前 15 条</p>':''}`:'<p class="empty-list">这个范围内暂无患者</p>');}
function openGroup(s,group,index){
  const groups=group==='address'?s.data.addresses:group==='age'?s.data.ages:s.data.genders;
  const item=groups[index];if(!item?.members.length)return;
  if(group!=='address'){openRoster(s,`${group==='age'?'年龄':'性别'} · ${item.label}`,item.members);return;}
  const details=new Map();item.members.forEach(p=>{if(!details.has(p.address.full))details.set(p.address.full,[]);details.get(p.address.full).push(p);});s.addressDetails=[...details.entries()];
  openSheet(s,`${item.label} · 地址明细`,`${item.members.length} 位患者 · 选择地址查看`,s.addressDetails.map(([label,rows],i)=>`<button class="address-row" data-action="address-detail" data-index="${i}"><span>${esc(label)}</span><span>${rows.length} 人 ›</span></button>`).join(''));
}
function datePreset(s,key){
  const end=new Date(TODAY+'T12:00:00');const dateString=date=>`${date.getFullYear()}-${String(date.getMonth()+1).padStart(2,'0')}-${String(date.getDate()).padStart(2,'0')}`;
  s.end=TODAY;s.preset=key;
  if(key==='all')s.start=EARLIEST;
  else if(key==='month')s.start='2026-11-01';
  else if(key==='lastMonth'){s.start='2026-10-01';s.end='2026-10-31';}
  else if(key==='thisYear')s.start='2026-01-01';
  else if(key==='lastYear'){s.start='2025-01-01';s.end='2025-12-31';}
  else if(key==='half')s.start='2026-06-01';
  else if(key==='year')s.start='2025-12-01';
  else {end.setDate(end.getDate()-Number(key)+1);s.start=dateString(end);}
  render(s);
}
function toast(s,message){const frame=document.getElementById(s.id);frame.querySelector('.toast')?.remove();const item=document.createElement('div');item.className='toast';item.setAttribute('role','status');item.innerHTML=`<p>${esc(message)}</p>`;frame.querySelector('.app').append(item);clearTimeout(s.toastTimer);s.toastTimer=setTimeout(()=>item.remove(),2500);}
function onAction(s,event){
  const button=event.target.closest('[data-action]');if(!button||button.disabled)return;
  const action=button.dataset.action;
  if(action==='tab'){s.tab=button.dataset.tab;render(s);}
  else if(action==='preset')datePreset(s,button.dataset.preset);
  else if(action==='back'){s.view='list';render(s);}
  else if(action==='open-stats'){s.view='stats';s.tab='overview';render(s);}
  else if(action==='close-sheet')closeSheet(s);
  else if(action==='refresh'){render(s);toast(s,'统计已刷新');}
  else if(action==='date')openSheet(s,'选择统计日期','所有图表使用同一个日期范围',`<form data-date-form><div class="date-fields"><label>开始日期<input name="start" type="date" required min="${EARLIEST}" max="${TODAY}" value="${s.start}"></label><label>结束日期<input name="end" type="date" required min="${EARLIEST}" max="${TODAY}" value="${s.end}"></label></div><p class="sheet-error" role="alert"></p><button type="submit" class="primary-button">应用日期</button></form>`);
  else if(action==='rules')openSheet(s,'统计说明','沿用患者管理当前统计口径','<p class="rule">人数、性别、平均年龄、年龄及地址分布，统计所选日期范围内初诊的患者。</p><p class="rule">就诊趋势包含初诊与历史复诊。同一患者在同一个月就诊多次，也只计 1 人。</p><p class="rule">统计当前账号有权查看的全部患者，不受患者列表的搜索与分页影响。</p><p class="rule">此 HTML 仅演示排版与交互，使用独立示例数据，不连接真实数据库。</p>');
  else if(action==='distribution'){s.tab='distribution';render(s);requestAnimationFrame(()=>{const target=document.getElementById(s.id).querySelector(`[data-donut-group="${button.dataset.group}"]`);target?.scrollIntoView({block:'nearest',behavior:'smooth'});});}
  else if(action==='expand-address'){const scroll=document.getElementById(s.id).querySelector('.app-scroll');const top=scroll.scrollTop;s.expandedAddress=!s.expandedAddress;render(s);document.getElementById(s.id).querySelector('.app-scroll').scrollTop=top;}
  else if(action==='group')openGroup(s,button.dataset.group,Number(button.dataset.index));
  else if(action==='address-detail'){const [label,rows]=s.addressDetails[Number(button.dataset.index)];openRoster(s,label,rows);}
  else if(action==='kpi'){const group=button.dataset.group;if(group==='age'){s.tab='distribution';render(s);requestAnimationFrame(()=>document.getElementById(s.id).querySelector('[data-donut-group="age"]')?.scrollIntoView({block:'nearest'}));}else openRoster(s,group==='all'?'初诊患者':group==='male'?'男性患者':'女性患者',group==='all'?s.data.first:s.data.genders[group==='male'?0:1].members);}
  else if(action==='patient'){const patient=PATIENTS.find(p=>p.id===Number(button.dataset.id));if(patient)openSheet(s,patient.name,`示例患者 · 病历号 ${patient.id}`,`<p class="rule">${patient.gender} · ${patient.age} 岁</p><p class="rule">初诊日期：${patient.first}</p><p class="rule">地址：${esc(patient.address.full)}</p><p class="small-note">正式版点击患者进入现有患者详情，查看基本信息、牙位等内容。</p>`);}
  else if(action==='sort'){const list=document.getElementById(s.id).querySelector('.patient-list');list.innerHTML=rosterRows(PATIENTS.slice(-8),true);toast(s,'已切换排序方向');}
  else if(action==='nav')toast(s,button.dataset.nav==='patients'?'当前为患者管理':'保持现有导航功能');
  else if(action==='filter')openSheet(s,'患者筛选','沿用患者管理现有筛选能力','<p class="rule">本次列表设计只去掉底部分页栏，现有日期、排序、搜索与加载方式保持原有规则。</p><button class="primary-button" data-action="close-sheet">知道了</button>');
  else toast(s,'沿用现有患者管理功能，本稿只预览界面');
}
for(const [view,tab] of [['list','overview'],['overview','overview'],['trends','trends'],['distribution','distribution']]){
  const s={id:'phone-'+view,view:view==='list'?'list':'stats',tab,start:EARLIEST,end:TODAY,preset:'all',expandedAddress:false};states.set(s.id,s);
  const frame=document.getElementById(s.id);frame.addEventListener('click',event=>onAction(s,event));
  frame.addEventListener('keydown',event=>{
    if(event.key==='Escape')closeSheet(s);
    const sheet=frame.querySelector('.sheet');
    if(event.key==='Tab'&&sheet){
      const controls=[...sheet.querySelectorAll('button:not(:disabled),input')];
      const first=controls[0],last=controls.at(-1);
      if(event.shiftKey&&document.activeElement===first){event.preventDefault();last?.focus();}
      else if(!event.shiftKey&&document.activeElement===last){event.preventDefault();first?.focus();}
    }
    if(event.target.matches('[role=tab]')&&['ArrowLeft','ArrowRight','Home','End'].includes(event.key)){
      event.preventDefault();const tabs=['overview','trends','distribution'];
      const next=event.key==='Home'?0:event.key==='End'?2:(tabs.indexOf(s.tab)+(event.key==='ArrowRight'?1:2))%3;
      s.tab=tabs[next];render(s);frame.querySelector('[role=tab][aria-selected=true]')?.focus();
    }
  });
  frame.addEventListener('submit',event=>{if(!event.target.matches('[data-date-form]'))return;event.preventDefault();const data=new FormData(event.target);const start=data.get('start'),end=data.get('end');if(!start||!end||start>end){event.target.querySelector('.sheet-error').textContent='开始日期不能晚于结束日期';return;}s.start=start;s.end=end;s.preset='custom';render(s);});
  render(s);
}
document.querySelectorAll('[data-view]').forEach(button=>button.addEventListener('click',()=>{
  const view=button.dataset.view;document.querySelectorAll('[data-screen]').forEach(section=>section.hidden=view!=='all'&&section.dataset.screen!==view);
  document.getElementById('screens').classList.toggle('single',view!=='all');
  if(view!=='all'){
    const s=states.get('phone-'+view);s.view=view==='list'?'list':'stats';s.tab=view==='list'?'overview':view;render(s);
  }
  document.querySelectorAll('[data-view]').forEach(item=>item.setAttribute('aria-pressed',String(item===button)));
  requestAnimationFrame(()=>states.forEach(drawCharts));
}));
let resizeTimer;window.addEventListener('resize',()=>{clearTimeout(resizeTimer);resizeTimer=setTimeout(()=>states.forEach(drawCharts),100);});
document.fonts.ready.then(()=>states.forEach(drawCharts));
