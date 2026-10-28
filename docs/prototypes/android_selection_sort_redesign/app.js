'use strict';
const icon = name => `<span class="mi" aria-hidden="true">${name}</span>`;
const escapeHtml = value => String(value).replace(/[&<>"']/g, char => ({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[char]));
const materials = [
 {id:1,name:'印模材',code:'M-0301',type:'耗材',unit:'桶',price:0,stock:8,spec:'藻酸盐 · 500g',supplier:'华康口腔'},
 {id:2,name:'磨头',code:'M-0302',type:'器械',unit:'个',price:12,stock:36,spec:'金刚砂 · 细粒',supplier:'华康口腔'},
 {id:3,name:'模型教具',code:'M-0303',type:'其他',unit:'个',price:68,stock:3,spec:'标准牙列模型',supplier:'齿科器材'},
 {id:4,name:'牙椅套',code:'M-0304',type:'耗材',unit:'套',price:6,stock:120,spec:'一次性 · 独立包装',supplier:'洁安医疗'},
 {id:5,name:'一次性口镜',code:'M-0305',type:'器械',unit:'个',price:1.5,stock:260,spec:'平面镜 · 无菌包装',supplier:'洁安医疗'},
 {id:6,name:'复合树脂',code:'M-0306',type:'耗材',unit:'支',price:96,stock:15,spec:'A2 色 · 4g',supplier:'华康口腔'},
 {id:7,name:'消毒棉球',code:'M-0307',type:'耗材',unit:'包',price:9.8,stock:48,spec:'小号 · 50g',supplier:'洁安医疗'},
 {id:8,name:'粘接剂',code:'M-0308',type:'耗材',unit:'瓶',price:128,stock:7,spec:'通用型 · 5ml',supplier:'华康口腔'}
];
const configs = {
 patient:{title:'患者管理',caption:'患者列表 · 排序',tone:'青绿色',search:'搜索姓名、手机或病历号',fields:[
  {key:'updated',label:'修改时间',icon:'update',desc:'最近修改的患者排在前面',asc:'较早修改的患者排在前面'},
  {key:'age',label:'年龄',icon:'person_outline',desc:'年龄从大到小',asc:'年龄从小到大'},
  {key:'number',label:'病历号',icon:'badge',desc:'病历号从大到小',asc:'病历号从小到大'}],rows:[
  {name:'林晓',updated:20261026,age:36,number:1844,detail:'女 · 36 岁 · 病历号 1844'},
  {name:'陈小安',updated:20261025,age:28,number:1845,detail:'男 · 28 岁 · 病历号 1845'},
  {name:'周宁',updated:20261020,age:52,number:1838,detail:'男 · 52 岁 · 病历号 1838'}]},
 finance:{title:'财务管理',caption:'财务管理 · 排序',tone:'紫色',search:'搜索患者姓名或拼音',fields:[
  {key:'updated',label:'更新时间',icon:'update',desc:'最近更新的记录排在前面',asc:'较早更新的记录排在前面'},
  {key:'paid',label:'已收金额',icon:'account_balance_wallet',desc:'已收金额从高到低',asc:'已收金额从低到高'},
  {key:'debt',label:'欠费金额',icon:'receipt_long',desc:'欠费金额从高到低',asc:'欠费金额从低到高'}],rows:[
  {name:'林晓',updated:20261026,paid:320,debt:190,detail:'已收 ¥320.00 · 欠费 ¥190.00'},
  {name:'陈小安',updated:20261025,paid:780,debt:0,detail:'已收 ¥780.00 · 欠费 ¥0.00'},
  {name:'周宁',updated:20261020,paid:150,debt:260,detail:'已收 ¥150.00 · 欠费 ¥260.00'}]},
 appointment:{title:'预约管理',caption:'预约管理 · 排序',tone:'蓝色',search:'搜索患者姓名或治疗项目',fields:[
  {key:'date',label:'预约时间',icon:'event',desc:'较晚的预约排在前面',asc:'较早的预约排在前面'},
  {key:'status',label:'状态',icon:'checklist',desc:'按现有状态顺序倒序排列',asc:'按现有状态顺序正序排列'},
  {key:'name',label:'患者姓名',icon:'person_outline',desc:'按姓名倒序排列',asc:'按姓名正序排列'}],rows:[
  {name:'林晓',date:202610261430,status:0,detail:'10 月 26 日 14:30 · 复诊',tag:'已预约'},
  {name:'陈小安',date:202610251000,status:1,detail:'10 月 25 日 10:00 · 补牙',tag:'已完成'},
  {name:'周宁',date:202610241600,status:2,detail:'10 月 24 日 16:00 · 洁牙',tag:'已取消'}]}
};
let states;
let draftMaterial = null;
let committedMaterial = null;
let query = '';
let toastTimer;
const gallery = document.getElementById('gallery');
function phoneHeader(title){return `<div class="appbar"><button class="icon-button quiet back" aria-label="返回">${icon('arrow_back')}</button><h2>${title}</h2><button class="icon-button open-sheet" aria-label="打开选择或排序">${icon(title.includes('采购')?'inventory_2':'sort')}</button></div>`;}
function materialScreen(){return `<section class="screen" data-screen="material"><div class="caption"><strong>采购管理 · 选择材料</strong><small>白色标题区 / 资料分层 / 单选后确认带入</small></div><div class="phone">${phoneHeader('添加采购项目')}<div class="page"><div class="context-card"><h3>${icon('shopping_cart')}挂在当前采购单</h3><p class="section-muted">2026-10-26 · 华康口腔 · 陈医生</p></div><div class="context-card"><h3>${icon('inventory_2')}采购项目信息</h3><label class="form-label">材料名称</label><button class="context-field wide open-sheet"><span class="bound-name">点击从材料库选择</span>${icon('search')}</button><div class="mini-grid"><div><label class="form-label">数量</label><div class="context-field">1</div></div><div><label class="form-label">单价</label><div class="context-field bound-price">¥0.00</div></div></div><label class="form-label">单位</label><div class="context-field bound-unit">未选择</div><p class="section-muted">选择后带入材料名称、默认单价与单位，仍可在采购项目中修改。</p></div></div><div class="bottom-context"><button class="cancel-context">取消</button><button class="primary add-context">添加采购项目</button></div><div class="scrim"></div><div class="sheet material-sheet" role="dialog" aria-labelledby="material-title"><div class="handle"></div><div class="sheet-heading"><div class="heading-icon">${icon('inventory_2')}</div><div class="copy"><h3 id="material-title">选择材料</h3><p>从材料库选择，自动带入采购项目信息</p></div><button class="icon-button close-sheet" aria-label="关闭选择材料">${icon('close')}</button></div><label class="search">${icon('search')}<input id="material-query" aria-label="搜索材料" placeholder="搜索名称、编码或供应商" autocomplete="off"><button id="clear-material-query" aria-label="清空搜索" hidden>${icon('cancel')}</button></label><div class="results-head"><b id="material-count"></b><span>单次选择 1 项</span></div><div id="material-list" class="material-list"></div><div class="selection-footer"><p id="material-summary" class="selection-summary"></p><div class="footer-actions"><button class="cancel-material">取消</button><button id="confirm-material" class="primary" disabled>使用所选材料</button></div></div></div></div></section>`;}
function sortScreen(key,config){return `<section class="screen" data-screen="${key}"><div class="caption"><strong>${config.caption}</strong><small>${config.tone} / 点击即生效 / 再点同一项反向</small></div><div class="phone">${phoneHeader(config.title)}<div class="page"><div class="mock-search">${icon('search')}<span>${config.search}</span></div><div class="context-toolbar"><span class="context-count">共 3 条示例</span><button class="sort-trigger open-sheet">${icon('sort')}<span class="current-sort"></span>${icon('south')}</button></div><div class="rows"></div></div><div class="scrim"></div><div class="sheet sort-sheet" role="dialog" aria-labelledby="${key}-title"><div class="handle"></div><div class="sheet-heading"><div class="heading-icon">${icon('sort')}</div><div class="copy"><h3 id="${key}-title">排序方式</h3><p>点击当前项，可切换升序与降序</p></div><button class="icon-button close-sheet" aria-label="关闭排序">${icon('close')}</button></div><div class="sort-options"></div><div class="sort-note">${icon('touch_app')}选择后立即生效，再次点击当前项切换顺序</div></div></div></section>`;}
function showSheet(screen){screen.querySelector('.sheet').hidden=false;screen.querySelector('.scrim').hidden=false;}
function hideSheet(screen){screen.querySelector('.sheet').hidden=true;screen.querySelector('.scrim').hidden=true;}
function feedback(screen,message){clearTimeout(toastTimer);document.querySelectorAll('.feedback').forEach(node=>node.remove());const node=document.createElement('div');node.className='feedback';node.setAttribute('role','status');node.textContent=message;screen.querySelector('.phone').append(node);toastTimer=setTimeout(()=>node.remove(),2200);}
function drawMaterials(){const q=query.trim().toLowerCase();const filtered=materials.filter(m=>[m.name,m.code,m.supplier].some(v=>v.toLowerCase().includes(q)));document.getElementById('material-count').textContent=q?`找到 ${filtered.length} 项材料`:`材料库 · ${materials.length} 项`;
 document.getElementById('clear-material-query').hidden=!query;
 document.getElementById('material-list').innerHTML=filtered.length?filtered.map(m=>`<button class="material-row ${draftMaterial===m.id?'selected':''}" data-material="${m.id}" aria-pressed="${draftMaterial===m.id}"><span class="material-icon">${icon('inventory_2')}</span><span class="material-info"><span class="material-title"><strong>${escapeHtml(m.name)}</strong><span class="type">${escapeHtml(m.type)}</span></span><small>${escapeHtml(m.code)} · ${escapeHtml(m.spec)}</small><span class="material-bottom"><span class="price">¥${m.price.toFixed(2)} <small>/ ${escapeHtml(m.unit)}</small></span><span class="stock">库存 ${m.stock} ${escapeHtml(m.unit)}</span></span></span><span class="selection-mark">${icon('check')}</span></button>`).join(''):`<div class="empty">${icon('search_off')}没有找到匹配的材料<br><small>试试材料名称、编码或供应商</small><br><button id="clear-empty">清空搜索</button></div>`;
 const selected=materials.find(m=>m.id===draftMaterial);document.getElementById('material-summary').innerHTML=selected?`已选 <b>${escapeHtml(selected.name)}</b> · ${escapeHtml(selected.unit)} · 默认单价 ¥${selected.price.toFixed(2)}`:'选择材料后，可自动带入名称、单价与单位';document.getElementById('confirm-material').disabled=!selected;}
function drawSort(key){const screen=document.querySelector(`[data-screen="${key}"]`);const config=configs[key];const state=states[key];const field=config.fields.find(f=>f.key===state.field);const label=state.asc?'升序':'降序';screen.querySelector('.current-sort').textContent=`${field.label} · ${label}`;screen.querySelector('.sort-trigger>.mi:last-child').textContent=state.asc?'north':'south';
 screen.querySelector('.sort-options').innerHTML=config.fields.map(f=>{const active=state.field===f.key;return `<button class="sort-option ${active?'active':''}" data-field="${f.key}" aria-pressed="${active}"><span class="option-icon">${icon(f.icon)}</span><span class="option-copy"><strong>${f.label}</strong><small>${active?(state.asc?f.asc:f.desc):f.desc}</small></span>${active?`<span class="direction">${icon(state.asc?'north':'south')}${label}</span>`:icon('unfold_more')}</button>`;}).join('');
 const rows=[...config.rows].sort((a,b)=>{const difference=typeof a[state.field]==='string'?a[state.field].localeCompare(b[state.field],'zh-CN'):a[state.field]-b[state.field];return state.asc?difference:-difference;});screen.querySelector('.rows').innerHTML=rows.map(row=>`<div class="mock-row"><span class="avatar">${escapeHtml(row.name.slice(0,1))}</span><span class="mock-copy"><strong>${escapeHtml(row.name)}</strong><small>${escapeHtml(row.detail)}</small></span>${row.tag?`<span class="mock-tag">${escapeHtml(row.tag)}</span>`:icon('chevron_right')}</div>`).join('');}
function reset(){states=Object.fromEntries(Object.keys(configs).map(key=>[key,{field:configs[key].fields[0].key,asc:false}]));draftMaterial=null;committedMaterial=null;query='';gallery.innerHTML=materialScreen()+Object.entries(configs).map(([key,c])=>sortScreen(key,c)).join('');drawMaterials();Object.keys(configs).forEach(drawSort);}
reset();
gallery.addEventListener('input',event=>{if(event.target.id==='material-query'){query=event.target.value;drawMaterials();}});
gallery.addEventListener('click',event=>{const screen=event.target.closest('.screen');if(!screen)return;const key=screen.dataset.screen;const target=event.target.closest('button');if(event.target.classList.contains('scrim')||target?.classList.contains('close-sheet')||target?.classList.contains('back')){hideSheet(screen);return;}if(!target)return;
 if(target.classList.contains('open-sheet')){if(key==='material'){draftMaterial=committedMaterial;drawMaterials();}else drawSort(key);showSheet(screen);return;}
 if(key==='material'){
  if(target.dataset.material){draftMaterial=Number(target.dataset.material);drawMaterials();}
  else if(target.id==='clear-material-query'||target.id==='clear-empty'){query='';document.getElementById('material-query').value='';drawMaterials();}
  else if(target.classList.contains('cancel-material')){draftMaterial=committedMaterial;hideSheet(screen);}
  else if(target.id==='confirm-material'){const m=materials.find(m=>m.id===draftMaterial);if(!m)return;committedMaterial=m.id;screen.querySelector('.bound-name').textContent=m.name;screen.querySelector('.bound-unit').textContent=m.unit;screen.querySelector('.bound-price').textContent=`¥${m.price.toFixed(2)}`;hideSheet(screen);feedback(screen,'材料信息已带入采购项目');}
  else if(target.classList.contains('add-context'))feedback(screen,committedMaterial?'采购项目已加入本次示例':'先选择一项材料');
  else if(target.classList.contains('cancel-context'))feedback(screen,'已取消本次示例操作');
 }else if(target.dataset.field){const state=states[key];state.asc=state.field===target.dataset.field?!state.asc:false;state.field=target.dataset.field;drawSort(key);hideSheet(screen);const f=configs[key].fields.find(f=>f.key===state.field);feedback(screen,`已按${f.label}${state.asc?'升序':'降序'}排列`);}
});
document.querySelectorAll('[data-view]').forEach(button=>button.addEventListener('click',()=>{gallery.dataset.view=button.dataset.view;document.querySelectorAll('[data-view]').forEach(b=>{if(b.tagName==='BUTTON')b.classList.toggle('active',b===button);});}));
document.getElementById('reset').addEventListener('click',reset);
document.addEventListener('keydown',event=>{if(event.key==='Escape'){const screen=document.activeElement.closest('.screen');if(screen)hideSheet(screen);}});
const params=new URLSearchParams(location.search);const requested=params.get('screen');if(['material','patient','finance','appointment'].includes(requested)){gallery.dataset.view=requested;const screen=document.querySelector(`[data-screen="${requested}"]`);if(params.has('capture')){document.body.classList.add('capture');screen.classList.add('captured');}document.querySelectorAll('button[data-view]').forEach(b=>b.classList.toggle('active',b.dataset.view===requested));}
