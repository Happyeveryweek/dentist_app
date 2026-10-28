(() => {
  'use strict';
  const $ = (selector) => document.querySelector(selector);
  const esc = (value) => String(value).replace(/[&<>"']/g, (char) => ({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[char]));
  const icon = (name) => `<span class="mi" aria-hidden="true">${name}</span>`;
  const money = (value) => Number(value).toLocaleString('zh-CN', {minimumFractionDigits:2, maximumFractionDigits:2});
  const initial = {id:1844, name:'林晓', gender:'女', age:36, doctor:'陈医生', phone:'138 0000 0000', address:'示例路 18 号', firstVisit:'2025-11-06', total:0};
  let patient = {...initial};
  let receipt = null;
  let method = '现金';
  const initialAttachments = [{name:'初诊口内照片', date:'2025-11-06', source:null}, {name:'治疗后复查照片', date:'2025-11-06', source:null}];
  let attachments = structuredClone(initialAttachments);
  let sheetTrigger = null;
  let toastTimer;
  const gallery = $('#gallery');
  const sheet = $('#patient-sheet');

  function setView(view) {
    if (!['all','detail','charge'].includes(view)) view = 'all';
    gallery.dataset.view = view;
    document.querySelectorAll('nav [data-view]').forEach((button) => {
      button.classList.toggle('active', button.dataset.view === view);
      button.setAttribute('aria-pressed', String(button.dataset.view === view));
    });
    document.querySelectorAll('.screen').forEach((screen) => screen.classList.toggle('captured', screen.dataset.scene === view));
  }

  function toast(text, scene = 'detail') {
    clearTimeout(toastTimer);
    document.querySelectorAll('.toast').forEach((element) => element.hidden = true);
    const element = $(`[data-scene="${scene}"] .toast`);
    element.textContent = text;
    element.hidden = false;
    toastTimer = setTimeout(() => element.hidden = true, 2800);
  }

  function cross(topLeft, topRight, treatment) {
    return `<div class="dental-cross" role="img" aria-label="从医生视角：上方左格 ${esc(topLeft || '空')}，上方右格 ${esc(topRight || '空')}；${esc(treatment)}"><div class="quadrant">${esc(topLeft)}</div><div class="quadrant">${esc(topRight)}</div><div class="quadrant"></div><div class="quadrant"></div><div class="treatment">${esc(treatment)}</div></div>`;
  }

  function visit(topLeft, topRight, treatment) {
    return `<article class="visit"><header class="visit-head"><span class="visit-date">${icon('event')}2025-11-06</span><span class="tag blue">${icon('person_outline')}创建医生：陈医生</span></header>${cross(topLeft, topRight, treatment)}</article>`;
  }

  function render() {
    $('#patient-content').innerHTML = `
      <section class="card" id="basic-info">
        <div class="identity"><div class="avatar">${esc(patient.name.slice(0,1))}</div><div class="identity-copy"><h4>${esc(patient.name)}<span class="tag rose">${esc(patient.gender)} · ${patient.age} 岁</span></h4><p>病历号 ${patient.id}</p></div></div>
        <div class="two-up sub-info"><div><span class="meta-label">${icon('medical_services')}主治医生</span><div class="meta-value">${esc(patient.doctor)}</div></div><div><span class="meta-label">${icon('event')}初诊日期</span><div class="meta-value">${patient.firstVisit}</div></div></div>
        <div class="info-row">${icon('call')}<span class="info-label">联系电话</span><div class="info-value"><button data-action="call">${esc(patient.phone)}${icon('call')}</button></div></div>
        <div class="info-row">${icon('location_on')}<span class="info-label">联系地址</span><span class="info-value">${esc(patient.address)}</span></div>
        <div class="info-row">${icon('badge')}<span class="info-label">身份证号</span><span class="info-value">未填写</span></div>
        <button class="charge-entry" id="charge-entry" data-action="open-charge" aria-label="已收费 ${money(patient.total)} 元，${patient.total === 0 ? '添加收费' : '查看收费'}"><span><small>已收费</small><strong>¥${money(patient.total)}</strong></span><span class="entry-action">${patient.total === 0 ? '添加收费' : '查看收费'}${icon('chevron_right')}</span></button>
      </section>
      <section class="card" id="dental-section"><div class="card-title">${icon('medical_services')}<h4>牙齿状况</h4><span class="tag">2 条记录</span></div><p class="direction-hint">${icon('info_outline')}从医生视角记录患者实际牙位</p>${visit('5','6','补牙')}${visit('12','','根管治疗')}</section>
      <section class="card" id="image-section"><div class="card-title">${icon('photo_library')}<h4>患者图片</h4><span class="tag">${attachments.length} 张</span><button class="text-button" data-action="import-image">${icon('add_photo_alternate')}导入</button></div>${attachments.map((file,index) => `<button class="attachment" data-attachment="${index}"><span class="file-icon">${icon('image')}</span><span class="attachment-copy"><strong>${esc(file.name)}</strong><small>${file.date}</small></span>${icon('chevron_right')}</button>`).join('')}<input type="file" id="image-upload" accept="image/png,image/jpeg,image/webp,image/gif" hidden></section>
      <section class="card"><div class="card-title">${icon('description')}<h4>病历记录</h4><span class="tag">1 份</span><button class="text-button" data-action="medical-record">查看${icon('chevron_right')}</button></div><div class="record-date">${icon('event')}2025-11-06<span>· 陈医生</span></div><div class="record-body"><strong>初诊记录</strong><p>主诉：后牙冷热敏感<br>治疗：龋齿修复评估</p></div></section>`;
    $('#charge-patient').innerHTML = `<div class="avatar">${esc(patient.name.slice(0,1))}</div><div><strong>${esc(patient.name)}</strong><small>${patient.gender} · ${patient.age} 岁 · 病历号 ${patient.id}</small></div><span class="tag accent">${icon('check')}已关联</span>`;
  }

  function openSheet(title, html) {
    sheetTrigger = document.activeElement;
    sheet.innerHTML = `<div class="sheet-handle"></div><header class="sheet-head"><h4>${esc(title)}</h4><button class="icon-button plain" data-action="close-sheet" aria-label="关闭弹层">${icon('close')}</button></header>${html}`;
    if (!sheet.open) sheet.show();
    sheet.querySelector('input,button')?.focus({preventScroll:true});
  }

  function closeSheet() {
    sheet.close();
    if (sheetTrigger instanceof HTMLElement && sheetTrigger.isConnected) sheetTrigger.focus({preventScroll:true});
  }

  document.addEventListener('click', (event) => {
    const view = event.target.closest('nav [data-view]');
    if (view) { setView(view.dataset.view); return; }
    const payment = event.target.closest('[data-method]');
    if (payment) {
      method = payment.dataset.method;
      document.querySelectorAll('[data-method]').forEach((button) => {
        button.classList.toggle('selected', button === payment);
        button.setAttribute('aria-pressed', String(button === payment));
      });
      return;
    }
    const attachment = event.target.closest('[data-attachment]');
    if (attachment) {
      const file = attachments[Number(attachment.dataset.attachment)];
      openSheet('图片资料', `${file.source ? `<img src="${esc(file.source)}" alt="${esc(file.name)}" style="max-width:100%;max-height:380px;border-radius:12px;display:block;margin:auto">` : ''}<div class="info-row"><span class="info-label">资料名称</span><span class="info-value">${esc(file.name)}</span></div><div class="info-row"><span class="info-label">上传日期</span><span class="info-value">${file.date}</span></div>`);
      return;
    }
    const action = event.target.closest('[data-action]')?.dataset.action;
    if (action === 'overview') setView('all');
    if (action === 'back-detail') { $('#charge-error').hidden = true; setView('detail'); }
    if (action === 'close-sheet') closeSheet();
    if (action === 'open-charge') {
      if (patient.total === 0) { setView('charge'); $('#charge-item').focus({preventScroll:true}); }
      else openSheet('收费记录', `<div class="bound-patient"><div class="avatar">${esc(patient.name.slice(0,1))}</div><div><strong>${esc(patient.name)}</strong><small>病历号 ${patient.id}</small></div></div><div class="info-row"><span class="info-label">收费项目</span><span class="info-value">${esc(receipt?.item || '')}</span></div><div class="info-row"><span class="info-label">已收金额</span><strong class="info-value">¥${money(patient.total)}</strong></div><div class="info-row"><span class="info-label">收费日期</span><span class="info-value">${esc(receipt?.date || '')}</span></div><div class="info-row"><span class="info-label">收款方式</span><span class="info-value">${esc(receipt?.method || '')}</span></div>`);
    }
    if (action === 'call') openSheet('联系电话', `<p class="sheet-copy">${esc(patient.name)}<br><strong>${esc(patient.phone)}</strong></p><p class="field-note">示例号码，仅供界面预览。</p><div class="sheet-actions"><button class="button primary" data-action="close-sheet">知道了</button></div>`);
    if (action === 'medical-record') openSheet('初诊记录', `<p class="record-date">2025-11-06 · 陈医生</p><div class="info-row"><span class="info-label">主诉</span><span class="info-value">后牙冷热敏感</span></div><div class="info-row"><span class="info-label">治疗</span><span class="info-value">龋齿修复评估</span></div>`);
    if (action === 'edit-patient') openSheet('编辑基本资料', `<form id="patient-edit-form"><div class="form-group"><label class="field-label" for="patient-name">姓名</label><input id="patient-name" name="name" value="${esc(patient.name)}" maxlength="30" required></div><div class="form-group"><label class="field-label" for="patient-phone">联系电话</label><input id="patient-phone" name="phone" value="${esc(patient.phone)}" maxlength="30"></div><div class="form-group"><label class="field-label" for="patient-address">联系地址</label><input id="patient-address" name="address" value="${esc(patient.address)}" maxlength="100"></div><div class="sheet-actions"><button type="button" class="button secondary" data-action="close-sheet">取消</button><button class="button primary">保存</button></div></form>`);
    if (action === 'import-image') $('#image-upload').click();
  });

  document.addEventListener('submit', (event) => {
    if (event.target.id === 'patient-edit-form') {
      event.preventDefault();
      const form = new FormData(event.target);
      if (!String(form.get('name')).trim()) return;
      patient.name = String(form.get('name')).trim();
      patient.phone = String(form.get('phone')).trim() || '未填写';
      patient.address = String(form.get('address')).trim() || '未填写';
      closeSheet(); render(); toast('基本资料已更新');
    }
    if (event.target.id !== 'charge-form') return;
    event.preventDefault();
    const form = new FormData(event.target);
    const dueText = String(form.get('due')).trim();
    const paidText = String(form.get('paid')).trim();
    const due = Number(dueText), paid = Number(paidText), processing = Number(form.get('processing'));
    let error = '';
    if (!String(form.get('item')).trim()) error = '请填写收费项目';
    else if (!dueText || !paidText || ![due,paid,processing].every((value) => Number.isFinite(value) && value >= 0)) error = '请填写有效的非负金额';
    else if (!form.get('date')) error = '请选择收费日期';
    $('#charge-error').hidden = !error;
    $('#charge-error').textContent = error;
    if (error) { $('#charge-form').scrollTop = 0; return; }
    receipt = {item:String(form.get('item')).trim(), date:String(form.get('date')), method, paid};
    patient.total = Math.round((patient.total + paid) * 100) / 100;
    render(); setView('detail'); toast('收费记录已添加');
  });

  document.addEventListener('change', (event) => {
    if (event.target.id !== 'image-upload') return;
    const file = event.target.files?.[0];
    if (!file || !['image/png','image/jpeg','image/webp','image/gif'].includes(file.type)) return;
    const reader = new FileReader();
    reader.onload = () => { attachments.push({name:file.name,date:'2026-10-26',source:String(reader.result)}); render(); toast('图片已导入'); };
    reader.readAsDataURL(file);
  });
  document.addEventListener('keydown', (event) => { if (event.key === 'Escape' && sheet.open) closeSheet(); });
  $('#offline-toggle').addEventListener('change', (event) => document.querySelectorAll('.offline').forEach((element) => element.hidden = !event.target.checked));
  $('#reset-demo').addEventListener('click', () => { clearTimeout(toastTimer); document.querySelectorAll('.toast').forEach((element) => element.hidden = true); patient = {...initial}; attachments = structuredClone(initialAttachments); receipt = null; method = '现金'; $('#charge-form').reset(); $('#charge-error').hidden = true; document.querySelector('[data-method="现金"]').click(); render(); closeSheet(); setView('all'); });
  render();
  const params = new URLSearchParams(location.search);
  setView(params.get('view') || 'all');
  if (params.has('capture')) document.body.classList.add('capture');
})();
