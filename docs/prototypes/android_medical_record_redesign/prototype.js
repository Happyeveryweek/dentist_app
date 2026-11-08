'use strict';

// 独立示例，不调用应用接口，不读取或存储患者数据。
const TODAY = '2026-11-07';
const DATE_LIMITS = ['2000-01-01', '2027-11-07'];
const STEPS = ['基本信息', '既往史', '牙科检查', '诊断治疗', '医嘱与保存'];
const SHORT_STEPS = ['基本', '既往史', '检查', '诊疗', '医嘱'];
const CAPTIONS = [
  '就诊资料紧凑展示，主诉和现病史保留足够的书写空间。',
  '既往史按类收拢；选项及子类型在底部面板中调整，保留其他情况输入。',
  '疾病、检查记录与牙齿状况分区；关联支持多选，不把未选择自动认作无病史。',
  '诊断与方案集中填写；模板先预览、再确认替换，避免误覆盖。',
  '医嘱模板追加到已有文字；保存前可展开核对完整病历摘要。',
];
const DISEASES = {
  systemic: {
    '心脏病': ['冠心病', '心律失常', '其他'],
    '高血压': ['原发性', '继发性'],
    '糖尿病': ['1 型', '2 型', '其他'],
    '传染病': ['肝炎', '其他'],
    '血液病': [], '呼吸系统疾病': [], '消化系统疾病': [],
    '内分泌疾病': [], '肾脏疾病': [], '神经系统疾病': [],
    '精神疾病': [], '骨关节疾病': [],
  },
  dental: {
    '龋齿': ['浅龋', '中龋', '深龋'], '牙缺损': [], '牙结石': [], '牙松动': [],
    '牙缺损修复': ['固定修复', '活动修复'], '牙周病': ['牙龈炎', '牙周炎'],
    '正畸': [], '牙髓病': [], '根尖周病': [], '口腔黏膜病': [],
    '颞下颌关节病': [], '牙外伤': [],
  },
  allergy: {
    '药物过敏': ['青霉素', '头孢类', '局部麻醉药', '其他'],
    '食物过敏': [], '接触性过敏': ['乳胶', '金属', '其他'], '其他过敏': [],
  },
};
const GROUP_TITLES = {systemic: '全身疾病既往史', dental: '口腔疾病选择', allergy: '过敏史'};
const TEETH_RECORDS = [
  {id: '2026-11-01 09:30:00', date: '2026-11-01', description: '牙齿状况记录 · 复诊检查'},
  {id: '2026-10-20 10:00:00', date: '2026-10-20', description: '牙齿状况记录 · 初诊检查'},
  {id: '2026-09-12 14:00:00', date: '2026-09-12', description: '牙齿状况记录 · 既往记录'},
];
const TEMPLATES = {
  treatment: [
    {id: 't1', title: '洁治计划', content: '1. 完善口腔检查与洁治前评估。\n2. 结合检查情况安排洁治。\n3. 记录治疗结果与复查安排。'},
    {id: 't2', title: '龋齿充填', content: '1. 评估患牙及相关检查结果。\n2. 与患者沟通处理方案。\n3. 记录治疗过程及复查安排。'},
    {id: 't3', title: '根管治疗', content: '1. 完善患牙检查与评估。\n2. 根据检查结果制定分步治疗计划。\n3. 记录每次处理及复诊安排。'},
    {id: 't4', title: '牙周治疗', content: '1. 完成牙周状况评估。\n2. 制定治疗与口腔卫生指导计划。\n3. 复查后记录牙周状况变化。'},
    {id: 't5', title: '拔牙术', content: '1. 进行术前检查与风险评估。\n2. 与患者确认诊疗方案。\n3. 记录处置过程和术后注意事项。'},
    {id: 't6', title: '种植治疗评估', content: '1. 记录相关检查与评估结果。\n2. 与患者讨论分阶段诊疗安排。\n3. 确定后续检查及复诊时间。'},
  ],
  notes: [
    {id: 'n1', title: '术后护理', content: '按本次诊疗后的具体交代进行护理。\n如有持续不适，及时联系诊所复查。'},
    {id: 'n2', title: '用药指导', content: '按医生处方和用药交代执行，不自行增减药量。\n如出现疑似不良反应，及时联系医生。'},
    {id: 'n3', title: '口腔卫生', content: '保持日常口腔清洁。\n结合本次口腔状况，按医生指导进行护理。'},
    {id: 'n4', title: '复诊安排', content: '按约定时间复诊，复查治疗及恢复情况。\n如需调整预约，请提前联系诊所。'},
    {id: 'n5', title: '饮食建议', content: '根据本次诊疗情况遵循医生的饮食交代。\n记录进食时的不适，复诊时告知医生。'},
    {id: 'n6', title: '拔牙后注意事项', content: '按术后交代保护创口。\n如有异常出血、肿痛加重等情况，及时联系诊所。'},
  ],
};
const REQUIRED = {
  chief: ['请填写主诉', 0], history: ['请填写现病史', 0],
  diagnosis: ['请填写诊断结论', 3], treatment: ['请填写治疗方案', 3],
};

function createDraft(empty = false) {
  return {
    date: TODAY, number: 'MR20261107095814', doctor: '周医生',
    chief: empty ? '' : '右下后牙咀嚼时酸痛 3 天。',
    history: empty ? '' : '患者自述进食时右下后牙酸痛，无明显自发痛。本次就诊进一步检查。',
    systemic: empty ? [] : ['高血压 - 原发性'],
    dental: empty ? [] : ['龋齿 - 中龋'], allergy: [],
    otherSystemic: '', otherDental: '', otherAllergy: '',
    exam: empty ? '' : '记录口腔检查及患牙情况，结合相关检查进一步评估。',
    dates: empty ? [] : [TEETH_RECORDS[0].id],
    diagnosis: empty ? '' : '右下后牙不适，结合检查结果进一步明确。',
    treatment: empty ? '' : '1. 完善口腔检查。\n2. 结合检查结果制定治疗计划。\n3. 安排后续复查。',
    notes: empty ? '' : '保持口腔清洁，按约定时间复诊。',
  };
}

function validateDraft(value) {
  return Object.fromEntries(Object.entries(REQUIRED)
    .filter(([key]) => !value[key].trim()).map(([key, [message]]) => [key, message]));
}

function applyTemplate(value, kind, content) {
  if (kind === 'treatment') return {...value, treatment: content};
  if (kind !== 'notes') throw new Error('未知模板类型');
  const previous = value.notes.trim();
  return {...value, notes: previous ? `${previous}\n\n${content}` : content};
}

function toggleDisease(selection, parent, child = null) {
  const full = child ? `${parent} - ${child}` : parent;
  if (!child) {
    return selection.some(item => item === parent || item.startsWith(`${parent} - `))
      ? selection.filter(item => item !== parent && !item.startsWith(`${parent} - `))
      : [...selection, parent];
  }
  return selection.includes(full)
    ? selection.filter(item => item !== full)
    : [...selection.filter(item => item !== parent), full];
}

function calendarDays(month) {
  const [year, numericMonth] = month.split('-').map(Number);
  const offset = new Date(Date.UTC(year, numericMonth - 1, 1)).getUTCDay();
  const length = new Date(Date.UTC(year, numericMonth, 0)).getUTCDate();
  return [...Array(offset).fill(null), ...Array.from({length}, (_, i) =>
    `${month}-${String(i + 1).padStart(2, '0')}`)];
}

function shiftMonth(month, amount) {
  const [year, numericMonth] = month.split('-').map(Number);
  return new Date(Date.UTC(year, numericMonth - 1 + amount, 1)).toISOString().slice(0, 7);
}

function escapeHTML(value) {
  return String(value).replace(/[&<>"']/g, char =>
    ({'&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;'}[char]));
}

function runPrototype() {
  let draft = createDraft();
  let view = 'all';
  let sheet = null;
  let errors = {};
  let dirty = false;
  let lastSaved = null;
  const toastTimers = new Map();
  const screens = document.getElementById('screens');
  const extraIcons = {
    check: '../android_ai_assistant_v1/assets/check.svg',
    lock: '../android_ai_assistant_v1/assets/lock.svg',
  };
  const e = escapeHTML;
  function icon(name) {
    const url = extraIcons[name] || MATERIAL_ICON_URLS[name];
    if (!url) throw new Error(`缺少图标资源：${name}`);
    return `<span class="icon" style="--icon:url('${url}')" aria-hidden="true"></span>`;
  }
  function field(key, label, placeholder, page, rows = 3, hint = '') {
    return `<label class="input-field${errors[key] ? ' has-error' : ''}" data-field-wrap="${key}">
      <span class="field-label">${e(label)}${REQUIRED[key] ? '<span class="required">*</span>' : ''}</span>
      <textarea id="field-${page}-${key}" data-field="${key}" rows="${rows}" placeholder="${e(placeholder)}"
        aria-invalid="${Boolean(errors[key])}"${errors[key] ? ` aria-describedby="error-${page}-${key}"` : ''}>${e(draft[key])}</textarea>
      ${hint ? `<span class="field-hint">${e(hint)}</span>` : ''}
      ${errors[key] ? `<span class="error-text" id="error-${page}-${key}">${e(errors[key])}</span>` : ''}
    </label>`;
  }
  function selectedTags(group) {
    return draft[group].length ? draft[group].map(value => `<span class="tag">${e(value)}
      <button type="button" data-remove-group="${group}" data-value="${e(value)}" aria-label="移除${e(value)}">${icon('close')}</button></span>`).join('')
      : '<span class="empty-selection">尚未选择</span>';
  }
  function historyCard(group, title, custom, placeholder) {
    return `<section class="field-card"><div class="card-heading"><h5>${e(title)}</h5>
      <button type="button" class="section-action" data-open="${group}">${icon('add')}选择${draft[group].length ? ` · ${draft[group].length}` : ''}</button></div>
      <div class="selection-summary">${selectedTags(group)}</div>
      <label><span class="field-label">其他情况<span class="muted">（选填）</span></span>
        <input class="custom-input" data-field="${custom}" value="${e(draft[custom])}" placeholder="${e(placeholder)}" aria-label="${e(title)}其他情况"></label></section>`;
  }
  function heading(title, note) {
    return `<div class="page-heading"><h4>${title}</h4><p>${note}</p></div>`;
  }
  function summaryGrid() {
    const facts = [
      ['病历编号', draft.number], ['病历日期', draft.date], ['接诊医生', draft.doctor],
      ['主诉', draft.chief], ['现病史', draft.history], ['全身既往史', [...draft.systemic, draft.otherSystemic].filter(Boolean).join('；')],
      ['口腔疾病', [...draft.dental, draft.otherDental].filter(Boolean).join('；')],
      ['过敏史', [...draft.allergy, draft.otherAllergy].filter(Boolean).join('；')],
      ['口腔检查', draft.exam], ['关联记录', draft.dates.map(id => id.slice(0, 10)).join('、') || '未关联'],
      ['诊断', draft.diagnosis], ['治疗方案', draft.treatment], ['医嘱', draft.notes],
    ];
    return `<dl class="summary-grid">${facts.map(([key, value]) => `<dt>${key}</dt><dd>${e(value || '未填写')}</dd>`).join('')}</dl>`;
  }
  function body(page) {
    if (page === 0) return `${heading('基本信息', '先确认就诊信息，再记录本次主诉与发病经过。')}
      <section class="field-card"><div class="metadata">
        <button type="button" data-open="date" aria-label="选择病历日期"><span class="meta-label">病历日期</span><span class="meta-value">${draft.date}${icon('calendar_today')}</span></button>
        <div><span class="meta-label">接诊医生</span><span class="meta-value">${e(draft.doctor)}</span></div>
      </div><div class="record-line"><div class="record-top"><span class="meta-label">病历编号</span><span class="auto-label">${icon('lock')}自动生成</span></div>
        <div class="record-number">${draft.number}</div></div></section>
      <section class="field-card">${field('chief', '主诉', '患者主要不适及持续时间', page, 3)}
        ${field('history', '现病史', '本次发病经过、症状变化及已做处理', page, 4)}</section>
      <div class="text-note">${icon('info')}<span>标有 * 的项目为必填，其他信息可按实际情况补充。</span></div>`;
    if (page === 1) return `${heading('既往史与过敏史', '按类别选择已有资料，其他情况可直接补充。')}
      ${historyCard('systemic', '全身疾病既往史', 'otherSystemic', '补充其他全身疾病情况')}
      ${historyCard('dental', '口腔疾病既往史', 'otherDental', '补充其他口腔疾病情况')}
      ${historyCard('allergy', '过敏史', 'otherAllergy', '补充过敏物及相关反应')}
      <div class="text-note">${icon('info')}<span>未选择仅表示尚未填写，请按患者实际情况记录。</span></div>`;
    if (page === 2) return `${heading('牙科检查', '记录检查发现，可关联已有牙齿状况记录。')}
      <section class="field-card"><div class="card-heading"><h5>牙科疾病</h5><button type="button" class="section-action" data-open="dental">${icon('add')}选择疾病</button></div>
        <div class="selection-summary">${selectedTags('dental')}</div>
        <input class="custom-input" data-field="otherDental" value="${e(draft.otherDental)}" placeholder="其他牙科疾病情况" aria-label="其他牙科疾病情况"></section>
      <section class="field-card">${field('exam', '口腔检查记录', '记录口腔检查发现及患牙情况', page, 4)}</section>
      <section class="field-card"><div class="card-heading"><h5>关联牙齿状况</h5><button type="button" class="section-action" data-open="teeth">调整关联${icon('chevron_right')}</button></div>
        ${draft.dates.length ? draft.dates.map(id => { const record = TEETH_RECORDS.find(row => row.id === id); return `<button type="button" class="link-card" data-open="teeth"><span class="link-date">${record.date.slice(5, 7)}月<strong>${record.date.slice(8)}</strong></span><span class="link-copy"><strong>${record.date}</strong><p>${e(record.description)}</p></span>${icon('check')}</button>`; }).join('') : '<div class="empty-selection">本次暂不关联牙齿状况</div>'}
        <div class="small-caption">支持选择多条记录，也可不关联。</div></section>`;
    if (page === 3) return `${heading('诊断与治疗', '依据检查结果填写诊断，再整理治疗计划。')}
      <section class="field-card">${field('diagnosis', '诊断结论', '填写本次诊断结论', page, 3)}</section>
      <section class="field-card">${field('treatment', '治疗方案', '描述治疗计划与后续安排', page, 6)}
        <button type="button" class="template-trigger" data-open="treatment">${icon('add')}选用治疗方案模板</button>
        <span class="field-hint">先预览模板，应用后替换此处的治疗方案。</span></section>`;
    return `${heading('医嘱与保存', '补充本次医嘱，核对后保存病历。')}
      <section class="field-card">${field('notes', '注意事项和医嘱', '护理、用药交代与复诊安排等', page, 6)}
        <button type="button" class="template-trigger" data-open="notes">${icon('add')}添加医嘱模板</button>
        <span class="field-hint">模板追加到已有医嘱后，保留已填写的内容。</span></section>
      <details class="summary-block"><summary>保存前核对${icon('expand_more')}</summary><div data-summary>${summaryGrid()}</div></details>
      <div class="readiness" data-readiness>${readiness()}</div>`;
  }
  function readiness() {
    const missing = Object.keys(validateDraft(draft)).length;
    return missing ? `还有 ${missing} 项必填内容待补充` : '必填内容已完成，可保存本次病历';
  }
  function render() {
    const scrollPositions = new Map([...document.querySelectorAll('.mobile-app')].map(app =>
      [app.dataset.page, app.querySelector('.app-body').scrollTop]));
    screens.classList.toggle('single', view !== 'all');
    screens.innerHTML = STEPS.map((title, page) => `<article class="screen-preview" data-preview="${page}"${view !== 'all' && view !== String(page) ? ' hidden' : ''}>
      <div class="screen-label"><span>0${page + 1}</span><h2>${title}</h2><small>${page === 4 ? '统一保存操作' : '固定底部导航'}</small></div>
      <div class="mobile-app" data-page="${page}">
        <header class="app-header"><div class="app-topbar"><button type="button" class="icon-button" data-open="leave" aria-label="返回患者详情">${icon('arrow_back')}</button><h3>新建病历</h3><span class="step-count">0${page + 1} / 05</span></div>
          <div class="patient-strip"><div class="avatar">陈</div><div class="patient-copy"><strong>陈予安<span>男 · 32 岁</span></strong><p>病历号 1844 · 患者资料</p></div><span class="tag">本次就诊</span></div>
          <nav class="progress-tabs" aria-label="病历步骤">${SHORT_STEPS.map((label, target) => `<button type="button" data-nav="${target}"${target === page ? ' aria-current="step"' : ''}><span class="ordinal">${target + 1}</span>${label}</button>`).join('')}</nav>
        </header><div class="app-body">${body(page)}</div>
        <footer class="app-footer"><button type="button" class="action secondary"${page === 0 ? ' data-open="leave"' : ` data-nav="${page - 1}"`}>${page === 0 ? '取消' : '上一步'}</button>
          <button type="button" class="action primary" data-next="${page}">${page === 4 ? '保存病历' : '下一步'}</button></footer>
      </div><p class="screen-caption">${CAPTIONS[page]}</p></article>`).join('');
    document.querySelectorAll('[data-view]').forEach(button => button.setAttribute('aria-pressed', String(button.dataset.view === view)));
    document.querySelectorAll('.mobile-app').forEach(app => { app.querySelector('.app-body').scrollTop = scrollPositions.get(app.dataset.page) || 0; });
  }
  function changeView(target) {
    closeSheet();
    view = target;
    render();
  }
  function notify(page, message) {
    const app = document.querySelector(`.mobile-app[data-page="${page}"]`);
    if (!app) return;
    app.querySelector('.toast')?.remove();
    clearTimeout(toastTimers.get(page));
    const element = document.createElement('div');
    element.className = 'toast'; element.setAttribute('role', 'status'); element.textContent = message;
    app.append(element);
    toastTimers.set(page, setTimeout(() => element.remove(), 2600));
  }
  function closeSheet() {
    if (!sheet) return;
    const app = document.querySelector(`.mobile-app[data-page="${sheet.page}"]`);
    app?.querySelector('.sheet-layer')?.remove();
    app?.querySelectorAll('.app-header, .app-body, .app-footer').forEach(element => { element.inert = false; });
    if (app) app.querySelector('.app-body').style.overflow = '';
    if (sheet.returnFocus?.isConnected) sheet.returnFocus.focus({preventScroll: true});
    sheet = null;
  }
  function openSheet(kind, page) {
    closeSheet();
    sheet = {kind, page, query: '', selected: null, expanded: new Set(), returnFocus: document.activeElement,
      working: DISEASES[kind] ? [...draft[kind]] : kind === 'teeth' ? [...draft.dates] : [],
      date: draft.date, month: draft.date.slice(0, 7)};
    renderSheet();
  }
  function sheetInfo() {
    if (sheet.kind === 'treatment' || sheet.kind === 'notes') {
      const treatment = sheet.kind === 'treatment';
      return [sheet.selected ? sheet.selected.title : treatment ? '治疗方案模板' : '医嘱模板',
        sheet.selected ? '模板预览' : '搜索模板，预览全文后再应用'];
    }
    if (DISEASES[sheet.kind]) return [GROUP_TITLES[sheet.kind], '可多选，展开类别选择详细类型'];
    if (sheet.kind === 'teeth') return ['关联牙齿状况', '可关联多条记录，取消不会改变原选择'];
    if (sheet.kind === 'date') return ['病历日期', sheet.date];
    if (sheet.kind === 'leave') return ['离开本次录入？', dirty ? '本次修改尚未保存' : '本次新病历尚未保存'];
    if (sheet.kind === 'save') return ['确认保存病历', '核对本次就诊与病历内容'];
    return ['病历保存完成', '本页仅演示保存反馈'];
  }
  function renderSheet() {
    const app = document.querySelector(`.mobile-app[data-page="${sheet.page}"]`);
    app.querySelector('.sheet-layer')?.remove();
    const [title, subtitle] = sheetInfo();
    const template = ['treatment', 'notes'].includes(sheet.kind);
    const searchable = (template && !sheet.selected) || Boolean(DISEASES[sheet.kind]);
    const compact = ['date', 'save', 'leave', 'success'].includes(sheet.kind);
    app.insertAdjacentHTML('beforeend', `<div class="sheet-layer" data-dismiss-layer>
      <section class="sheet${compact ? ' compact' : ''}" role="dialog" aria-modal="true" aria-labelledby="sheet-title-${sheet.page}" tabindex="-1">
        <div class="sheet-grip"></div><header class="sheet-header">
          ${template && sheet.selected ? `<button type="button" class="icon-button back-to-list" data-template-back aria-label="返回模板列表">${icon('arrow_back')}</button>` : ''}
          <div><h4 id="sheet-title-${sheet.page}">${e(title)}</h4><p>${e(subtitle)}</p></div>
          <button type="button" class="icon-button" data-dismiss aria-label="关闭选择面板">${icon('close')}</button></header>
        ${searchable ? `<label class="sheet-search">${icon('search')}<input data-sheet-search value="${e(sheet.query)}" placeholder="${template ? '搜索模板名称或内容' : '搜索类别或详细类型'}" aria-label="搜索${e(title)}"></label>` : ''}
        <div class="sheet-content${compact ? ' short-content' : ''}" data-sheet-content>${sheetContent()}</div>
        <footer class="sheet-footer">${sheetFooter()}</footer>
      </section></div>`);
    app.querySelectorAll('.app-header, .app-body, .app-footer').forEach(element => { element.inert = true; });
    app.querySelector('.app-body').style.overflow = 'hidden';
    app.querySelector('.sheet-header .icon-button')?.focus({preventScroll: true});
  }
  function sheetContent() {
    if (['treatment', 'notes'].includes(sheet.kind)) {
      if (sheet.selected) return `<div class="preview-heading">${sheet.kind === 'treatment' ? '应用后将替换现有治疗方案' : '追加至现有医嘱，保留原文'}</div><p class="template-full">${e(sheet.selected.content)}</p>`;
      const rows = TEMPLATES[sheet.kind].filter(row => `${row.title}\n${row.content}`.toLowerCase().includes(sheet.query.toLowerCase()));
      return rows.length ? `<div class="template-list">${rows.map(row => `<button type="button" class="template-item" data-preview-template="${row.id}"><div><strong>${e(row.title)}</strong><p>${e(row.content)}</p></div>${icon('chevron_right')}</button>`).join('')}</div><p class="sheet-footnote">${rows.length} 个示例模板 · 点开查看全文</p>` : '<div class="no-result">没有找到匹配模板<br>试试其他关键词</div>';
    }
    if (DISEASES[sheet.kind]) return diseaseList();
    if (sheet.kind === 'teeth') return `<label class="selection-row"><input type="checkbox" data-no-link${sheet.working.length ? '' : ' checked'}><span class="selection-text">本次暂不关联</span></label>
      ${TEETH_RECORDS.map(row => `<label class="selection-row"><input type="checkbox" data-teeth-record="${row.id}"${sheet.working.includes(row.id) ? ' checked' : ''}><span class="selection-text">${row.date}<span class="selection-subtitle">${e(row.description)}</span></span></label>`).join('')}`;
    if (sheet.kind === 'date') return `<div class="calendar-toolbar"><button type="button" class="icon-button month-back" data-month="-1" aria-label="上个月"${sheet.month <= DATE_LIMITS[0].slice(0, 7) ? ' disabled' : ''}>${icon('chevron_right')}</button><strong>${sheet.month.replace('-', ' 年 ')} 月</strong><button type="button" class="icon-button" data-month="1" aria-label="下个月"${sheet.month >= DATE_LIMITS[1].slice(0, 7) ? ' disabled' : ''}>${icon('chevron_right')}</button></div>
      <div class="calendar-grid">${['日', '一', '二', '三', '四', '五', '六'].map(label => `<span class="weekday">${label}</span>`).join('')}
      ${calendarDays(sheet.month).map(date => date ? `<button type="button" class="day" data-pick-date="${date}" data-today="${date === TODAY}" aria-label="${date}" aria-pressed="${date === sheet.date}"${date < DATE_LIMITS[0] || date > DATE_LIMITS[1] ? ' disabled' : ''}>${Number(date.slice(8))}</button>` : '<span aria-hidden="true"></span>').join('')}</div>`;
    if (sheet.kind === 'leave') return '<p class="confirm-copy">已填写的主诉、诊疗方案和选择项都尚未保存。您可以继续编辑，或放弃本次填写。</p>';
    if (sheet.kind === 'save') return `<div class="save-facts"><dl class="summary-grid"><dt>患者</dt><dd>陈予安 · 病历号 1844</dd><dt>病历日期</dt><dd>${draft.date}</dd><dt>接诊医生</dt><dd>${draft.doctor}</dd></dl></div><details class="summary-block"><summary>查看完整病历摘要${icon('expand_more')}</summary>${summaryGrid()}</details><p class="sheet-footnote">HTML 示例只演示此流程，不连接或保存真实病历。</p>`;
    return `<div class="save-success">${icon('check')}<h5>已完成保存演示</h5><p>${lastSaved ? lastSaved.number : draft.number}<br>未写入真实病历数据</p></div>`;
  }
  function diseaseList() {
    const matches = Object.entries(DISEASES[sheet.kind]).filter(([parent, children]) =>
      `${parent} ${children.join(' ')}`.toLowerCase().includes(sheet.query.toLowerCase()));
    if (!matches.length) return '<div class="no-result">没有找到匹配选项<br>可返回表单补充其他情况</div>';
    return `<button type="button" class="selection-reset" data-clear-selection>清空本次选择</button>${matches.map(([parent, children], index) => {
      const selected = sheet.working.some(value => value === parent || value.startsWith(`${parent} - `));
      const expanded = sheet.expanded.has(parent) || Boolean(sheet.query);
      return `<div class="selection-row"><input id="choice-${sheet.page}-${index}" type="checkbox" data-disease-parent="${parent}"${selected ? ' checked' : ''}><label class="selection-text" for="choice-${sheet.page}-${index}">${parent}</label>${children.length ? `<button type="button" class="expand-toggle" data-expand="${parent}" aria-label="${expanded ? '收起' : '展开'}${parent}子类型" aria-expanded="${expanded}">${icon('expand_more')}</button>` : ''}</div>
        ${children.length && expanded ? `<div class="subtypes">${children.map(child => `<label class="selection-row"><input type="checkbox" data-disease-parent="${parent}" data-disease-child="${child}"${sheet.working.includes(`${parent} - ${child}`) ? ' checked' : ''}><span>${child}</span></label>`).join('')}</div>` : ''}`;
    }).join('')}`;
  }
  function sheetFooter() {
    if (['treatment', 'notes'].includes(sheet.kind)) return `<button type="button" class="action secondary" data-dismiss>取消</button><button type="button" class="action primary" data-apply-template${sheet.selected ? '' : ' disabled'}>${sheet.selected ? sheet.kind === 'treatment' ? '应用此模板' : '追加至医嘱' : '先选择模板'}</button>`;
    if (DISEASES[sheet.kind] || sheet.kind === 'teeth') return `<button type="button" class="action secondary" data-dismiss>取消</button><button type="button" class="action primary" data-apply-selection>确认选择<span data-selection-count>（${sheet.working.length}）</span></button>`;
    if (sheet.kind === 'date') return '<button type="button" class="action secondary" data-dismiss>取消</button><button type="button" class="action primary" data-apply-date>确认日期</button>';
    if (sheet.kind === 'leave') return '<button type="button" class="action secondary" data-discard>放弃填写</button><button type="button" class="action primary" data-dismiss>继续编辑</button>';
    if (sheet.kind === 'save') return '<button type="button" class="action secondary" data-dismiss>返回修改</button><button type="button" class="action primary" data-finish-save>确认保存</button>';
    return '<button type="button" class="action primary" data-dismiss>完成</button>';
  }
  function updateSheetList() {
    const content = document.querySelector('[data-sheet-content]');
    const position = content.scrollTop;
    content.innerHTML = sheetContent();
    content.scrollTop = position;
    const count = document.querySelector('[data-selection-count]');
    if (count) count.textContent = `（${sheet.working.length}）`;
  }
  function next(page) {
    const allErrors = validateDraft(draft);
    const relevant = page === 4 ? allErrors : Object.fromEntries(Object.entries(allErrors).filter(([key]) => REQUIRED[key][1] === page));
    if (Object.keys(relevant).length) {
      errors = relevant;
      const key = Object.keys(relevant)[0];
      view = String(REQUIRED[key][1]); render();
      notify(view, relevant[key]);
      document.querySelector(`#field-${view}-${key}`)?.focus();
      return;
    }
    errors = {};
    if (page < 4) changeView(String(page + 1));
    else openSheet('save', '4');
  }

  document.addEventListener('input', event => {
    const target = event.target;
    if (target.matches('[data-sheet-search]') && sheet) {
      sheet.query = target.value; updateSheetList(); return;
    }
    if (!target.matches('[data-field]')) return;
    draft[target.dataset.field] = target.value;
    dirty = true;
    delete errors[target.dataset.field];
    target.closest('[data-field-wrap]')?.classList.remove('has-error');
    target.setAttribute('aria-invalid', 'false');
    target.closest('[data-field-wrap]')?.querySelector('.error-text')?.remove();
    document.querySelectorAll('[data-readiness]').forEach(element => { element.textContent = readiness(); });
    document.querySelectorAll('[data-summary]').forEach(element => { element.innerHTML = summaryGrid(); });
  });

  document.addEventListener('change', event => {
    if (!sheet) return;
    const target = event.target;
    if (target.matches('[data-disease-parent]')) {
      sheet.working = toggleDisease(sheet.working, target.dataset.diseaseParent, target.dataset.diseaseChild || null);
      updateSheetList();
    } else if (target.matches('[data-teeth-record]')) {
      sheet.working = target.checked ? [...sheet.working, target.dataset.teethRecord] : sheet.working.filter(id => id !== target.dataset.teethRecord);
      updateSheetList();
    } else if (target.matches('[data-no-link]')) {
      sheet.working = []; updateSheetList();
    }
  });

  document.addEventListener('click', event => {
    const target = event.target;
    const button = target.closest('button');
    if (target.matches('[data-dismiss-layer]')) { closeSheet(); return; }
    if (!button || button.disabled) return;
    const data = button.dataset;
    if ('view' in data) { changeView(data.view); return; }
    if ('demo' in data) {
      closeSheet(); draft = createDraft(data.demo === 'empty'); dirty = false; errors = {}; lastSaved = null; render(); return;
    }
    if ('previewSheet' in data) {
      const kind = data.previewSheet;
      const page = ({treatment: '3', notes: '4', systemic: '1', allergy: '1', teeth: '2', date: '0'})[kind];
      changeView(page); openSheet(kind, page); return;
    }
    const page = button.closest('.mobile-app')?.dataset.page;
    if ('nav' in data) { changeView(data.nav); return; }
    if ('next' in data) { next(Number(data.next)); return; }
    if ('open' in data) { openSheet(data.open, page); return; }
    if ('removeGroup' in data) {
      draft[data.removeGroup] = draft[data.removeGroup].filter(value => value !== data.value);
      dirty = true; render(); return;
    }
    if (!sheet) return;
    if ('dismiss' in data) { closeSheet(); return; }
    if ('previewTemplate' in data) {
      sheet.selected = TEMPLATES[sheet.kind].find(row => row.id === data.previewTemplate);
      renderSheet(); return;
    }
    if ('templateBack' in data) { sheet.selected = null; renderSheet(); return; }
    if ('applyTemplate' in data && sheet.selected) {
      const message = sheet.kind === 'treatment' ? '已替换治疗方案' : '已追加医嘱模板';
      draft = applyTemplate(draft, sheet.kind, sheet.selected.content);
      delete errors[sheet.kind === 'treatment' ? 'treatment' : 'notes'];
      dirty = true; closeSheet(); render(); notify(page, message); return;
    }
    if ('expand' in data) {
      sheet.expanded.has(data.expand) ? sheet.expanded.delete(data.expand) : sheet.expanded.add(data.expand);
      updateSheetList(); return;
    }
    if ('clearSelection' in data) { sheet.working = []; updateSheetList(); return; }
    if ('applySelection' in data) {
      const group = sheet.kind === 'teeth' ? 'dates' : sheet.kind;
      draft[group] = [...sheet.working]; dirty = true; closeSheet(); render(); notify(page, '已更新本次选择'); return;
    }
    if ('month' in data) { sheet.month = shiftMonth(sheet.month, Number(data.month)); renderSheet(); return; }
    if ('pickDate' in data) { sheet.date = data.pickDate; renderSheet(); return; }
    if ('applyDate' in data) { draft.date = sheet.date; dirty = true; closeSheet(); render(); return; }
    if ('discard' in data) { closeSheet(); draft = createDraft(true); dirty = false; errors = {}; view = '0'; render(); notify('0', '已清空本次示例填写'); return; }
    if ('finishSave' in data) { lastSaved = JSON.parse(JSON.stringify(draft)); dirty = false; sheet.kind = 'success'; renderSheet(); }
  });

  document.addEventListener('keydown', event => {
    if (!sheet) return;
    if (event.key === 'Escape') { event.preventDefault(); closeSheet(); return; }
    if (event.key !== 'Tab') return;
    const dialog = document.querySelector('.sheet[role="dialog"]');
    const focusable = [...dialog.querySelectorAll('button:not(:disabled), input:not(:disabled), textarea, summary')].filter(element => element.offsetParent !== null);
    if (!focusable.length) { event.preventDefault(); dialog.focus(); return; }
    const first = focusable[0], last = focusable[focusable.length - 1];
    if (!dialog.contains(document.activeElement) || (!event.shiftKey && document.activeElement === last)) {
      event.preventDefault(); first.focus();
    } else if (event.shiftKey && document.activeElement === first) {
      event.preventDefault(); last.focus();
    }
  });

  const parameters = new URLSearchParams(window.location.search);
  const initialView = parameters.get('view');
  if (initialView === 'all' || /^[0-4]$/.test(initialView || '')) view = initialView;
  render();
  const initialSheet = parameters.get('sheet');
  if (['treatment', 'notes', 'systemic', 'dental', 'allergy', 'teeth', 'date'].includes(initialSheet)) {
    const page = ({treatment: '3', notes: '4', systemic: '1', dental: '2', allergy: '1', teeth: '2', date: '0'})[initialSheet];
    changeView(page); openSheet(initialSheet, page);
  }
}

if (typeof document !== 'undefined') runPrototype();
if (typeof module !== 'undefined' && module.exports) {
  module.exports = {TODAY, STEPS, DISEASES, TEETH_RECORDS, TEMPLATES,
    createDraft, validateDraft, applyTemplate, toggleDisease, calendarDays, shiftMonth, escapeHTML};
}
