const patients = [
  {id:1,name:'林晓',pinyin:'lin xiao',initials:'lx',record:1844,gender:'女',age:36,phone:'13800000001',visit:'2026-10-26'},
  {id:2,name:'陈嘉禾',pinyin:'chen jia he',initials:'cjh',record:1422,gender:'男',age:42,phone:'13900000002',visit:'2026-10-26'},
  {id:3,name:'周以宁',pinyin:'zhou yi ning',initials:'zyn',record:588,gender:'女',age:28,phone:'13700000003',visit:'2026-10-25'},
  {id:4,name:'许明远',pinyin:'xu ming yuan',initials:'xmy',record:2194,gender:'男',age:51,phone:'13600000004',visit:'2026-10-24'},
  {id:5,name:'苏晚晴',pinyin:'su wan qing',initials:'swq',record:810,gender:'女',age:33,phone:'13500000005',visit:'2026-10-24'},
  {id:6,name:'陆景行',pinyin:'lu jing xing',initials:'ljx',record:1652,gender:'男',age:46,phone:'13800000006',visit:'2026-10-23'},
  {id:7,name:'叶知秋',pinyin:'ye zhi qiu',initials:'yzq',record:2045,gender:'女',age:24,phone:'13900000007',visit:'2026-10-22'},
  {id:8,name:'顾言',pinyin:'gu yan',initials:'gy',record:1173,gender:'男',age:39,phone:'13700000008',visit:'2026-10-21'},
  {id:9,name:'沈清和',pinyin:'shen qing he',initials:'sqh',record:1856,gender:'女',age:31,phone:'13600000009',visit:'2026-10-20'},
  {id:10,name:'程亦舟',pinyin:'cheng yi zhou',initials:'cyz',record:932,gender:'男',age:62,phone:'13500000010',visit:'2026-10-19'},
  {id:11,name:'温书宁（温女士）',pinyin:'wen shu ning',initials:'wsn',record:1776,gender:'女',age:47,phone:'13800000011',visit:'2026-10-18'},
  {id:12,name:'梁知远',pinyin:'liang zhi yuan',initials:'lzy',record:670,gender:'男',age:55,phone:'13900000012',visit:'2026-10-17'},
  {id:13,name:'唐安然',pinyin:'tang an ran',initials:'tar',record:2088,gender:'女',age:19,phone:'13700000013',visit:'2026-10-16'},
  {id:14,name:'宋思齐',pinyin:'song si qi',initials:'ssq',record:1660,gender:'男',age:37,phone:'13600000014',visit:'2026-10-15'},
  {id:15,name:'江予初',pinyin:'jiang yu chu',initials:'jyc',record:1201,gender:'女',age:26,phone:'13500000015',visit:'2026-10-14'},
  {id:16,name:'林晓',pinyin:'lin xiao',initials:'lx',record:2136,gender:'男',age:58,phone:'13800000016',visit:'2026-10-12'},
];
const $ = id => document.getElementById(id);
const icon = name => `<span class="mi">${name}</span>`;
const escapeHtml = value => String(value).replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
let mode='appointment';
let selected={appointment:null,finance:null};
let filtered=patients;
let cursor=-1;
let previousFocus=null;
let toastTimer;
function draw(){
  const query=$('query').value.trim().toLowerCase();
  const compact=query.replace(/\s/g,'');
  filtered=patients.filter(p=>[p.name,p.pinyin,p.initials,String(p.record),p.phone].some(text=>text.toLowerCase().includes(query)) || p.pinyin.replace(/\s/g,'').includes(compact));
  cursor=-1;
  $('result-count').textContent=filtered.length;
  $('search-label').textContent=query?'搜索结果':'';
  $('clear').hidden=!$('query').value;
  $('patient-list').scrollTop=0;
  $('patient-list').removeAttribute('aria-activedescendant');
  $('patient-list').innerHTML=filtered.length ? filtered.map(p=>`<div class="patient-row" role="option" id="patient-${p.id}" data-id="${p.id}" aria-selected="${selected[mode]===p.id}" tabindex="-1"><div class="patient-cell"><span class="avatar ${p.gender==='女'?'female':''}">${escapeHtml(p.name[0])}</span><div><div class="patient-name">${escapeHtml(p.name)}</div><div class="patient-sub">${p.gender} · ${p.age} 岁</div></div></div><span class="record">${p.record}</span><span class="phone-column phone">${p.phone}</span><span class="visit">${p.visit}</span><span class="mi row-arrow">${selected[mode]===p.id?'check_circle':'arrow_forward'}</span></div>`).join('') : `<div class="empty">${icon('person_search')}<strong>未找到匹配的患者</strong><p>试试姓名、拼音、病历号或电话</p><button id="empty-clear">清空搜索</button></div>`;
}
function close(){
  $('overlay').hidden=true;
  previousFocus?.focus();
}
function open(){
  previousFocus=document.activeElement;
  $('overlay').hidden=false;
  $('query').value='';
  draw();
  $('query').focus();
}
function choose(id){
  const patient=patients.find(p=>p.id===id);
  if(!patient)return;
  selected[mode]=id;
  $('bound-patient').textContent=`${patient.name}　·　病历号 ${patient.record}`;
  $('open-picker').classList.add('bound');
  close();
  $('toast').textContent=`已选择 ${patient.name}，已带入${mode==='appointment'?'预约':'财务记录'}`;
  $('toast').hidden=false;
  clearTimeout(toastTimer);toastTimer=setTimeout(()=>$('toast').hidden=true,2500);
}
function setMode(next){
  mode=next;
  document.querySelectorAll('[data-mode]').forEach(button=>button.classList.toggle('active',button.dataset.mode===mode));
  const appointment=mode==='appointment';
  $('appointment-nav').classList.toggle('active',appointment);
  $('finance-nav').classList.toggle('active',!appointment);
  $('breadcrumb').textContent=appointment?'预约管理':'财务管理';
  $('page-title').textContent=appointment?'添加预约':'添加财务记录';
  $('page-note').textContent=appointment?'为患者安排下一次就诊。':'选择患者并填写本次收费信息。';
  $('picker-subtitle').textContent=appointment?'为本次预约选择患者':'为本次财务记录选择患者';
  $('context-title').textContent=appointment?'预约信息':'收费信息';
  $('context-icon').textContent=appointment?'schedule':'receipt_long';
  $('field-one-label').textContent=appointment?'预约日期':'收费日期';
  $('field-two-label').textContent=appointment?'预约时间':'已收金额';
  $('field-three-label').textContent=appointment?'治疗项目':'收费项目';
  $('field-one-value').innerHTML=`2026-10-28${icon('calendar_today')}`;
  $('field-two-value').innerHTML=appointment?`09:00${icon('schedule')}`:'¥ 0.00';
  $('field-three-value').innerHTML=`请选择${appointment?'治疗':'收费'}项目${icon('expand_more')}`;
  const patient=patients.find(p=>p.id===selected[mode]);
  $('bound-patient').textContent=patient?`${patient.name}　·　病历号 ${patient.record}`:'点击选择患者';
  $('open-picker').classList.toggle('bound',!!patient);
  $('toast').hidden=true;
  open();
}
function move(direction){
  if(!filtered.length)return;
  cursor=cursor<0?(direction>0?0:filtered.length-1):(cursor+direction+filtered.length)%filtered.length;
  document.querySelectorAll('.patient-row').forEach(row=>row.classList.remove('focused'));
  const row=$(`patient-${filtered[cursor].id}`);
  row.classList.add('focused');
  row.scrollIntoView({block:'nearest'});
  $('patient-list').setAttribute('aria-activedescendant',row.id);
}
$('query').addEventListener('input',draw);
$('patient-list').addEventListener('click',event=>{const row=event.target.closest('[data-id]');if(row)choose(Number(row.dataset.id));if(event.target.id==='empty-clear'){ $('query').value='';draw();$('query').focus(); }});
$('clear').onclick=()=>{$('query').value='';draw();$('query').focus();};
$('close').onclick=close;$('cancel').onclick=close;$('open-picker').onclick=open;
$('overlay').onclick=event=>{if(event.target===$('overlay'))close();};
document.querySelectorAll('[data-mode]').forEach(button=>button.onclick=()=>setMode(button.dataset.mode));
$('reset').onclick=()=>{selected={appointment:null,finance:null};setMode(mode);};
document.addEventListener('keydown',event=>{
  if($('overlay').hidden)return;
  if(event.key==='Escape'){event.preventDefault();close();}
  else if(event.key==='ArrowDown'||event.key==='ArrowUp'){event.preventDefault();move(event.key==='ArrowDown'?1:-1);}
  else if(event.key==='Enter'&&cursor>=0&&(document.activeElement===$('query')||document.activeElement===$('patient-list'))){event.preventDefault();choose(filtered[cursor].id);}
  else if(event.key==='/'&&document.activeElement.tagName!=='INPUT'){event.preventDefault();$('query').focus();}
  else if(event.key==='Tab'){
    const controls=[...document.querySelectorAll('.picker button,.picker input,.picker [tabindex="0"]')].filter(node=>node.getClientRects().length);
    const first=controls[0],last=controls.at(-1);
    if(event.shiftKey&&document.activeElement===first){event.preventDefault();last.focus();}
    else if(!event.shiftKey&&document.activeElement===last){event.preventDefault();first.focus();}
  }
});
setMode(new URLSearchParams(location.search).get('mode')==='finance'?'finance':'appointment');
