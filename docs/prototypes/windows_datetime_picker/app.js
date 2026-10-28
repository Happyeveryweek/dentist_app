const $=id=>document.getElementById(id);
const icon=name=>`<span class="mi">${name}</span>`;
const TODAY='2026-10-27';
let scene='patient',anchor=null,kind='date',visibleMonth=new Date(2026,9,1),monthMode=false;
let dates={patient:TODAY,bottom:TODAY,appointment:'2026-10-28'};
let time='09:00',draftTime=time,range=['2026-10-01',TODAY],draftRange=[...range],rangePhase=0;
let previousFocus=null,toastTimer;
function format(date){return `${date.getFullYear()}-${String(date.getMonth()+1).padStart(2,'0')}-${String(date.getDate()).padStart(2,'0')}`;}
function parseDate(value){const match=/^(\d{4})-(\d{2})-(\d{2})$/.exec(value);if(!match)return null;const date=new Date(Number(match[1]),Number(match[2])-1,Number(match[3]));return format(date)===value?date:null;}
function trigger(id,value,iconName='calendar_today'){return `<button class="date-trigger" id="${id}" aria-haspopup="dialog" aria-expanded="false"><span>${value}</span>${icon(iconName)}</button>`;}
function field(label,value,content=false){return `<div class="field"><label>${label}</label>${content?value:`<div class="static-field">${value}</div>`}</div>`;}
function sceneMarkup(){
 if(scene==='range')return `<div class="list-page"><h2>财务管理</h2><p>查看收费记录与患者欠费。</p><div class="filter-bar"><div class="search-fake">${icon('search')}搜索姓名、病历号或电话</div>${trigger('range-anchor',range.join(' 至 '))}</div><div class="fake-table"><div><span>患者</span><span>应收</span><span>已收</span><span>欠费</span></div>${['林晓','陈嘉禾','周以宁','许明远','苏晚晴'].map(name=>`<div><span>${name}</span><span>¥ 1,200</span><span>¥ 1,000</span><span>¥ 200</span></div>`).join('')}</div></div>`;
 const appointment=scene==='appointment';
 const entry=appointment?`${field('预约日期',trigger('date-anchor',dates.appointment),true)}${field('预约时间',trigger('time-anchor',time,'schedule'),true)}`:`${field('主治医生 <em>*</em>','陈医生')}${field('首诊日期',trigger('date-anchor',dates[scene]),true)}${field('病历号','2195')}`;
 return `<div class="form-dialog ${scene==='bottom'?'bottom-scene':''}"><header class="form-header">${icon(appointment?'event':'person_add')}<div><h2>${appointment?'添加预约':'添加患者'}</h2><p>${appointment?'选择患者、时间与治疗项目':'创建档案并录入首诊牙齿状况'}</p></div><span class="mi close-context">close</span></header><div class="form-body"><div class="identity-strip">${icon(appointment?'event_available':'badge')}<div><b>${appointment?'本次预约':'新患者档案'}</b><p>${appointment?'时间与治疗项目可随时填写':'病历号自动生成 · 首诊信息与牙齿状况可同时录入'}</p></div><span># 2195</span></div><div class="form-section"><h3>${icon('person_outline')}${appointment?'患者信息':'基本档案'}</h3><div class="form-grid">${field('姓名 <em>*</em>',appointment?'林晓':'输入患者姓名')}${field('年龄 <em>*</em>',appointment?'36':'输入年龄')}${field('性别 <em>*</em>',appointment?'女':'男')}${scene==='patient'?entry:''}</div></div>${scene==='bottom'?'<div class="spacer"></div>':''}${scene==='patient'?'':`<div class="form-section"><h3>${icon(appointment?'schedule':'folder_open')}${appointment?'预约安排':'就诊信息'}</h3><div class="form-grid ${appointment?'two':''}">${entry}</div></div>`}${scene==='bottom'?'':`<div class="form-section"><h3>${icon(appointment?'medical_services':'phone')}${appointment?'治疗项目':'联系方式'}</h3><div class="form-grid two">${field(appointment?'治疗项目':'主要电话 <em>*</em>',appointment?'请选择治疗项目':'输入 11 位手机号码')}${field(appointment?'费用预估':'身份证号','选填')}</div></div><div class="dental-placeholder">${icon('medical_services')}牙齿状况与治疗记录</div>`}</div><footer class="form-footer"><span>取消</span><span>保存</span></footer></div>`;
}
function setScene(next){close(false);scene=next;$('page-location').textContent=scene==='range'?'财务管理':scene==='appointment'?'预约管理':'患者管理';$('scene-content').innerHTML=sceneMarkup();document.querySelectorAll('[data-scene]').forEach(b=>b.classList.toggle('active',b.dataset.scene===scene));if(scene==='range')$('range-anchor').onclick=()=>open('range',$('range-anchor'));else{$('date-anchor').onclick=()=>open('date',$('date-anchor'));if(scene==='appointment')$('time-anchor').onclick=()=>open('time',$('time-anchor'));}requestAnimationFrame(()=>open(scene==='range'?'range':scene==='appointment'?'time':'date',$(scene==='range'?'range-anchor':scene==='appointment'?'time-anchor':'date-anchor')));}
function calendar(month,index=0){
 const first=new Date(month.getFullYear(),month.getMonth(),1),start=new Date(first);start.setDate(1-(first.getDay()+6)%7);
 const selected=kind==='range'?draftRange:[dates[scene]];
 const title=`${month.getFullYear()} 年 ${month.getMonth()+1} 月`;
 return `<section class="calendar"><div class="calendar-header"><button class="month-title" data-month-mode="${index}">${title}${icon('expand_more')}</button><div class="month-nav"><button data-prev="${index}" aria-label="上个月">${icon('chevron_left')}</button><button data-next="${index}" aria-label="下个月">${icon('chevron_right')}</button></div></div>${monthMode?`<label>年份 <input class="year-input" id="year-input" type="number" min="1900" max="2100" value="${month.getFullYear()}"></label><div class="months">${Array.from({length:12},(_,i)=>`<button data-month="${i}">${i+1} 月</button>`).join('')}</div>`:`<div class="weekdays">${['一','二','三','四','五','六','日'].map(v=>`<span>${v}</span>`).join('')}</div><div class="days" role="grid" aria-label="${title}">${Array.from({length:42},(_,i)=>{const date=new Date(start);date.setDate(start.getDate()+i);const value=format(date);return `<button class="day ${date.getMonth()!==month.getMonth()?'other':''} ${selected.includes(value)?'selected':''} ${value===TODAY?'today':''} ${kind==='range'&&value>draftRange[0]&&value<draftRange[1]?'in-range':''}" data-date="${value}" aria-label="${value}" aria-selected="${selected.includes(value)}">${date.getDate()}</button>`;}).join('')}</div>`}</section>`;
}
function draw(){
 const title=kind==='date'?(scene==='appointment'?'选择预约日期':'选择首诊日期'):kind==='range'?'选择日期范围':'选择预约时间';
 $('popover').className=`popover ${kind}-popover`;
 const header=`<header class="picker-title"><strong>${title}</strong><button data-close aria-label="关闭选择器">${icon('close')}</button></header>`;
 if(kind==='date')$('popover').innerHTML=header+calendar(visibleMonth)+`<div class="manual-date">${icon('edit_calendar')}<input id="date-input" aria-label="输入日期" value="${dates[scene]}" placeholder="YYYY-MM-DD" maxlength="10"></div><p id="error" class="error" hidden></p><footer class="picker-footer"><button data-today>今天</button><small>点击日期直接带入</small><button data-close>取消</button></footer>`;
 if(kind==='range'){$('popover').innerHTML=header+`<div class="range-presets">${['本月','上月','近30天','近6月','今年','去年'].map(v=>`<button data-preset="${v}">${v}</button>`).join('')}</div><div class="range-inputs"><label>开始日期<input id="start-input" aria-label="开始日期" value="${draftRange[0]}"></label><span>至</span><label>结束日期<input id="end-input" aria-label="结束日期" value="${draftRange[1]}"></label></div><div class="calendars">${calendar(visibleMonth)}${calendar(new Date(visibleMonth.getFullYear(),visibleMonth.getMonth()+1,1),1)}</div><p id="error" class="error" hidden></p><footer class="picker-footer"><small>${rangePhase?'请选择结束日期':'点击开始日期，再选择结束日期'}</small><span><button data-close>取消</button><button class="primary" data-apply-range>应用</button></span></footer>`;}
 if(kind==='time'){const [h,m]=draftTime.split(':');$('popover').innerHTML=header+`<div class="time-input">${icon('schedule')}<input id="time-input" aria-label="输入时间" value="${draftTime}" placeholder="HH:mm" maxlength="5"></div><div class="time-columns"><label>小时<div class="hour-list">${Array.from({length:24},(_,i)=>String(i).padStart(2,'0')).map(v=>`<button data-hour="${v}" class="${h===v?'active':''}">${v} 时</button>`).join('')}</div></label><label>分钟<div class="minute-list">${['00','15','30','45'].map(v=>`<button data-minute="${v}" class="${m===v?'active':''}">${v} 分</button>`).join('')}</div></label></div><p id="error" class="error" hidden></p><footer class="picker-footer"><button data-close>取消</button><button class="primary" data-apply-time>确定时间</button></footer>`;$('popover').querySelector('.hour-list .active')?.scrollIntoView({block:'center'});}
 requestAnimationFrame(position);
}
function position(){if(!anchor||$('popover').hidden)return;const r=anchor.getBoundingClientRect(),bounds=$('stage').getBoundingClientRect();const margin=16,gap=8,spaceWidth=bounds.width-2*margin;
 $('popover').style.width=`${Math.min(kind==='range'?646:kind==='time'?290:320,spaceWidth)}px`;
 $('popover').style.maxHeight=`${Math.max(160,innerHeight-bounds.top-2*margin)}px`;
 const p=$('popover').getBoundingClientRect();let left=kind==='range'?r.right-p.width:r.left;left=Math.max(bounds.left+margin,Math.min(left,bounds.right-margin-p.width));
 const below=innerHeight-margin-r.bottom-gap,above=r.top-bounds.top-margin-gap;const up=below<p.height&&above>below;
 let top=up?r.top-gap-p.height:r.bottom+gap;top=Math.max(bounds.top+margin,Math.min(top,innerHeight-margin-p.height));
 $('popover').style.left=`${left}px`;$('popover').style.top=`${top}px`;
 $('popover').dataset.direction=up?'above':'below';
 $('anchor-mark').hidden=!$('annotations').checked;$('placement-line').hidden=!$('annotations').checked;
 Object.assign($('anchor-mark').style,{left:`${r.left-3}px`,top:`${r.top-3}px`,width:`${r.width+6}px`,height:`${r.height+6}px`});
 Object.assign($('placement-line').style,{left:`${Math.max(left+16,Math.min(r.left+16,left+p.width-16))}px`,top:`${up?top+p.height:r.bottom}px`,height:`${Math.max(0,up?r.top-(top+p.height):top-r.bottom)}px`});
 $('position-state').textContent=`当前：${up?'入口上方':'入口下方'} · ${kind==='range'?'右对齐':'左对齐'}\n间隔 ${gap}px，边缘留白 ≥ ${margin}px`;
}
function open(type,element){if(anchor)anchor.classList.remove('active');anchor=element;kind=type;previousFocus=document.activeElement;anchor.classList.add('active');anchor.setAttribute('aria-expanded','true');monthMode=false;if(kind==='range'){draftRange=[...range];rangePhase=0;visibleMonth=parseDate(range[0]);}else if(kind==='time')draftTime=time;else visibleMonth=parseDate(dates[scene]);visibleMonth=new Date(visibleMonth.getFullYear(),visibleMonth.getMonth(),1);$('popover').hidden=false;draw();}
function close(restore=true){$('popover').hidden=true;$('anchor-mark').hidden=true;$('placement-line').hidden=true;if(anchor){anchor.classList.remove('active');anchor.setAttribute('aria-expanded','false');}if(restore)anchor?.focus();}
function notify(message){$('toast').textContent=message;$('toast').hidden=false;clearTimeout(toastTimer);toastTimer=setTimeout(()=>$('toast').hidden=true,1800);}
function chooseDate(value){if(kind==='range'){if(!rangePhase){draftRange=[value,value];rangePhase=1;}else{draftRange=[draftRange[0],value].sort();rangePhase=0;}draw();return;}dates[scene]=value;anchor.querySelector('span').textContent=value;close();notify('日期已带入');}
function error(message){$('error').textContent=message;$('error').hidden=false;position();}
function applyManualDate(){const value=$('date-input').value.trim();if(!parseDate(value)){error('请输入有效日期，例如 2026-10-27');return;}chooseDate(value);}
function applyTime(){const value=$('time-input').value.trim();if(!/^([01]\d|2[0-3]):(00|15|30|45)$/.test(value)){error('请输入有效时间，分钟可选 00、15、30、45');return;}time=value;anchor.querySelector('span').textContent=time;close();notify('预约时间已带入');}
$('popover').addEventListener('click',event=>{const b=event.target.closest('button');if(!b)return;
 if(b.hasAttribute('data-close')){close();return;}
 if(b.dataset.date){chooseDate(b.dataset.date);return;}
 if(b.hasAttribute('data-today')){chooseDate(TODAY);return;}
 if(b.hasAttribute('data-prev')||b.hasAttribute('data-next')){visibleMonth=new Date(visibleMonth.getFullYear(),visibleMonth.getMonth()+(b.hasAttribute('data-next')?1:-1),1);monthMode=false;draw();return;}
 if(b.hasAttribute('data-month-mode')){if(kind==='range')return;monthMode=!monthMode;draw();return;}
 if(b.dataset.month!==undefined){const year=Number($('year-input').value);if(!Number.isInteger(year)||year<1900||year>2100)return;visibleMonth=new Date(year,Number(b.dataset.month),1);monthMode=false;draw();return;}
 if(b.dataset.hour||b.dataset.minute){let [h,m]=draftTime.split(':');if(b.dataset.hour)h=b.dataset.hour;else m=b.dataset.minute;draftTime=`${h}:${m}`;draw();return;}
 if(b.hasAttribute('data-apply-time')){applyTime();return;}
 if(b.hasAttribute('data-apply-range')){const start=$('start-input').value.trim(),end=$('end-input').value.trim();if(!parseDate(start)||!parseDate(end)||start>end){error('请输入有效的起止日期，开始日期不能晚于结束日期');return;}range=[start,end];anchor.querySelector('span').textContent=range.join(' 至 ');close();notify('日期筛选已应用');return;}
 if(b.dataset.preset){const today=parseDate(TODAY);let start=new Date(2026,9,1),end=today;switch(b.dataset.preset){case'上月':start=new Date(2026,8,1);end=new Date(2026,9,0);break;case'近30天':start=new Date(today);start.setDate(start.getDate()-29);break;case'近6月':start=new Date(2026,4,1);break;case'今年':start=new Date(2026,0,1);break;case'去年':start=new Date(2025,0,1);end=new Date(2025,11,31);break;}draftRange=[format(start),format(end)];rangePhase=0;visibleMonth=new Date(start.getFullYear(),start.getMonth(),1);draw();}
});
document.addEventListener('pointerdown',event=>{if(!$('popover').hidden&&!$('popover').contains(event.target)&&!anchor?.contains(event.target)&&!event.target.closest('.preview-bar,.notes'))close();});
document.addEventListener('keydown',event=>{if($('popover').hidden)return;if(event.key==='Escape'){event.preventDefault();close();}else if(event.key==='Enter'&&event.target.id==='date-input'){event.preventDefault();applyManualDate();}else if(event.key==='Enter'&&event.target.id==='time-input'){event.preventDefault();applyTime();}});
$('annotations').onchange=position;$('reopen').onclick=()=>open(scene==='range'?'range':scene==='appointment'?'time':'date',$(scene==='range'?'range-anchor':scene==='appointment'?'time-anchor':'date-anchor'));
document.querySelectorAll('[data-scene]').forEach(b=>b.onclick=()=>setScene(b.dataset.scene));
window.addEventListener('resize',position);document.addEventListener('scroll',()=>{if(!anchor||$('popover').hidden)return;position();},true);
const requested=new URLSearchParams(location.search).get('scene');setScene(['patient','bottom','appointment','range'].includes(requested)?requested:'patient');

document.fonts.ready.then(position);
