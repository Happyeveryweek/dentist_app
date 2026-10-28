'use strict';

const sample = { name: '牙胶尖 25# 02锥度', code: 'M328', type: '根管治疗器械', quantity: 18, unit: '盒', price: 12.5, supplier: '示例供应商', description: '适用于根管充填，25#，02锥度。' };
const types = ['药品', '局部麻醉药', '消毒用品', '一次性用品', '牙科材料', '牙科器械', '根管治疗器械', '牙科耗材', '正畸材料', '口腔护理用品', '防护用品', '办公用品', '其他'];
const units = ['个', '瓶', '把', '盒', '包', '支', '片', '克', '毫升', '米', '厘米', '箱', '卷', '袋', '套', '件', '条', '块', '粒', '颗', '根', '张', '台', '架', '组', '对', '双', '副', '只', '枚', '筒', '罐', '桶'];
const quickUnits = ['个', '件', '盒', '包', '瓶', '支'];
const scenes = [
  { id: 'add', index: '01', title: '添加材料', note: '分组录入，底部固定主操作' },
  { id: 'edit', index: '02', title: '编辑材料', note: '沿用添加布局，带入原有资料' },
  { id: 'detail', index: '03', title: '材料详情', note: '先看关键数值，再看完整资料' },
];
let current = { ...sample };
const toastTimers = new WeakMap();
const icon = name => `<span class="mi" aria-hidden="true">${name}</span>`;
const escapeText = value => String(value).replace(/[&<>"']/g, ch => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[ch]));
const money = value => new Intl.NumberFormat('zh-CN', { maximumFractionDigits: 2 }).format(value);
const heading = (symbol, title, note = '') => `<div class="section-heading"><span class="section-icon">${icon(symbol)}</span><h4>${title}</h4>${note ? `<small>${note}</small>` : ''}</div>`;
const label = (text, symbol, required = false) => `<span class="field-label">${symbol ? icon(symbol) : ''}${text}${required ? '<span class="required">*</span>' : ''}</span>`;

function field(name, title, symbol, value, placeholder, required = false) {
  return `<label class="field">${label(title, symbol, required)}<input name="${name}" value="${escapeText(value)}" placeholder="${placeholder}" ${required ? 'required' : ''}></label>`;
}

function formMarkup(data, mode) {
  return `<form id="${mode}-form" novalidate>
    <section class="card">${heading('inventory_2', '基本信息', mode === 'add' ? '材料资料' : data.code)}
      <p class="error-message" role="alert" hidden>请输入材料名称</p>
      ${field('name', '材料名称', 'inventory_2', data.name, '请输入材料名称', true)}
      <div class="two-fields">${field('code', '材料编码', 'qr_code', data.code, '例如：M328')}
        <div class="field">${label('材料类型', 'category')}<button class="choice" type="button" data-picker="type"><span data-type-label>${escapeText(data.type)}</span>${icon('expand_more')}</button><input type="hidden" name="type" value="${escapeText(data.type)}"></div>
      </div>
    </section>
    <section class="card">${heading('bar_chart', '数量与价格')}
      <div class="numeric-row"><div class="number-box"><label for="${mode}-quantity">数量</label><div class="number-input"><input id="${mode}-quantity" name="quantity" type="number" min="0" step="1" value="${data.quantity}" inputmode="numeric"></div></div><div class="number-box orange"><label for="${mode}-price">默认价格</label><div class="number-input"><span>¥</span><input id="${mode}-price" name="price" type="number" min="0" step="0.01" value="${data.price}" inputmode="decimal"></div></div></div>
      ${label('单位', 'straighten')}<input type="hidden" name="unit" value="${escapeText(data.unit)}"><div class="unit-row">${unitButtons(data.unit)}</div>
      <div class="value-strip"><span>参考价值 <span class="subtle">（数量 × 默认价格）</span></span><strong data-total>¥${money(data.quantity * data.price)}</strong></div>
    </section>
    <section class="card">${heading('notes', '补充说明', '选填')}
      ${field('supplier', '供应商', 'business', data.supplier, '请输入供应商名称')}
      <label class="field">${label('描述', 'description')}<textarea name="description" rows="2" placeholder="请输入材料描述信息">${escapeText(data.description)}</textarea></label>
    </section>
  </form>`;
}

function unitButtons(selected) {
  const visible = quickUnits.includes(selected) ? quickUnits : [...quickUnits.slice(0, -1), selected];
  return visible.map(unit => `<button type="button" class="unit-chip ${selected === unit ? 'selected' : ''}" aria-pressed="${selected === unit}" data-unit="${escapeText(unit)}">${escapeText(unit)}</button>`).join('') + `<button type="button" class="unit-chip more" data-picker="unit">更多${icon('chevron_right')}</button>`;
}

function infoLine(symbol, title, value) {
  return `<div class="info-line"><span class="info-label">${icon(symbol)}${title}</span><strong>${escapeText(value || '未填写')}</strong></div>`;
}

function detailMarkup(data) {
  return `<section class="card"><div class="identity-row"><span class="material-mark">${icon('inventory_2')}</span><div><h4>${escapeText(data.name)}</h4><p>材料编码 · ${escapeText(data.code || '未填写')}</p></div></div><div class="tags"><span class="tag branded">${icon('category')}${escapeText(data.type)}</span><span class="tag">${icon('straighten')}单位：${escapeText(data.unit || '未设置')}</span></div></section>
    <section class="card">${heading('bar_chart', '材料概览')}<div class="summary-metrics"><div class="metric"><span>参考价值</span><strong>¥${money(data.quantity * data.price)}</strong></div><div class="metric blue"><span>数量</span><strong>${data.quantity}<small>${escapeText(data.unit)}</small></strong></div><div class="metric orange"><span>默认价格</span><strong>¥${money(data.price)}</strong></div></div><p class="metric-note">参考价值按当前数量 × 默认价格计算。</p></section>
    <section class="card">${heading('info', '基本信息')}${infoLine('qr_code', '材料编码', data.code)}${infoLine('category', '材料类型', data.type)}${infoLine('straighten', '单位', data.unit || '未设置')}${infoLine('business', '供应商', data.supplier)}</section>
    <section class="card">${heading('description', '材料描述')}<p class="description">${escapeText(data.description || '暂无描述')}</p></section>
    <section class="card">${heading('schedule', '记录时间')}<div class="time-row"><span>创建时间</span><time datetime="2026-10-13T18:41">2026-10-13 18:41</time></div><div class="time-row"><span>更新时间</span><time data-updated datetime="2026-10-26T15:03">2026-10-26 15:03</time></div></section>`;
}

function showToast(screen, text) {
  const toast = screen.querySelector('.toast');
  clearTimeout(toastTimers.get(screen));
  toast.textContent = text;
  toast.hidden = false;
  toastTimers.set(screen, setTimeout(() => { toast.hidden = true; }, 2600));
}

function openPicker(screen, kind) {
  const dialog = screen.querySelector('.picker');
  const form = screen.querySelector('form');
  const selected = form.elements[kind].value;
  dialog.querySelector('h3').textContent = kind === 'type' ? '选择材料类型' : '选择单位';
  const options = dialog.querySelector('.picker-options');
  options.className = `picker-options ${kind === 'unit' ? 'units' : ''}`;
  options.innerHTML = (kind === 'type' ? types : units).map(value => `<button class="picker-option ${value === selected ? 'selected' : ''}" type="button" data-option="${escapeText(value)}">${escapeText(value)}</button>`).join('');
  options.onclick = event => {
    const button = event.target.closest('[data-option]');
    if (!button) return;
    form.elements[kind].value = button.dataset.option;
    if (kind === 'type') form.querySelector('[data-type-label]').textContent = button.dataset.option;
    else form.querySelector('.unit-row').innerHTML = unitButtons(button.dataset.option);
    dialog.close();
    dialog.hidden = true;
  };
  dialog.hidden = false;
  dialog.show();
}

function setView(view) {
  if (!['all', ...scenes.map(scene => scene.id)].includes(view)) view = 'all';
  document.querySelector('#gallery').dataset.view = view;
  document.querySelectorAll('.screen-column').forEach(column => { column.hidden = view !== 'all' && column.dataset.scene !== view; });
  document.querySelectorAll('[data-view]').forEach(button => { if (button.tagName === 'BUTTON') { button.classList.toggle('active', button.dataset.view === view); button.setAttribute('aria-pressed', String(button.dataset.view === view)); } });
  location.hash = view;
}

function saveForm(screen, mode) {
  const form = screen.querySelector('form');
  const name = form.elements.name.value.trim();
  const nameField = form.elements.name.closest('.field');
  nameField.classList.toggle('invalid', !name);
  form.querySelector('.error-message').hidden = Boolean(name);
  if (!name) { form.elements.name.focus(); return; }
  const quantity = Number(form.elements.quantity.value);
  const price = Number(form.elements.price.value);
  if (!Number.isInteger(quantity) || quantity < 0 || !Number.isFinite(price) || price < 0) { showToast(screen, '请输入有效数量与默认价格'); return; }
  const values = Object.fromEntries(new FormData(form));
  current = { ...values, name, quantity, price };
  const detail = document.querySelector('[data-scene="detail"]');
  detail.querySelector('.app-content').innerHTML = detailMarkup(current);
  detail.querySelectorAll('.right-actions button').forEach(button => { button.disabled = false; });
  fillForm(document.querySelector('[data-scene="edit"]'), current);
  setView('detail');
  showToast(detail, mode === 'add' ? '材料已添加（设计演示）' : '材料已更新（设计演示）');
}

function fillForm(screen, data) {
  screen.querySelector('.app-content').innerHTML = formMarkup(data, screen.closest('[data-scene]').dataset.scene);
}

function confirmDelete(screen) {
  const dialog = screen.querySelector('.picker');
  dialog.querySelector('h3').textContent = '删除材料';
  const content = dialog.querySelector('.picker-options');
  content.className = 'picker-options';
  content.innerHTML = `<p class="confirm-copy">删除“${escapeText(current.name)}”？本设计稿仅演示当前页面的状态变化。</p><div class="confirm-actions"><button class="button" data-confirm="cancel">取消</button><button class="button danger" data-confirm="delete">删除材料</button></div>`;
  content.onclick = event => {
    const action = event.target.closest('[data-confirm]')?.dataset.confirm;
    if (!action) return;
    dialog.close(); dialog.hidden = true;
    if (action === 'delete') {
      screen.querySelector('.app-content').innerHTML = `<div class="empty-detail">${icon('inventory_2')}<h4>材料已删除</h4><p>切换到添加页，可继续体验录入。</p></div>`;
      screen.querySelectorAll('.right-actions button').forEach(button => { button.disabled = true; });
      showToast(screen, '仅删除了本次演示数据');
    }
  };
  dialog.hidden = false; dialog.show();
}

function initialize() {
  for (const scene of scenes) {
    const column = document.querySelector('#screen-template').content.firstElementChild.cloneNode(true);
    column.dataset.scene = scene.id;
    column.querySelector('.screen-index').textContent = scene.index;
    column.querySelector('.screen-caption h2').textContent = scene.title;
    column.querySelector('.screen-caption p').textContent = scene.note;
    const screen = column.querySelector('.app-screen');
    const bar = screen.querySelector('.app-bar');
    const detail = scene.id === 'detail';
    bar.classList.toggle('branded', detail);
    bar.innerHTML = `<button class="icon-button" data-action="back" aria-label="返回">${icon(detail ? 'arrow_back' : 'chevron_left')}</button><h3>${scene.title}</h3>${detail ? `<div class="right-actions"><button class="icon-button" data-action="edit" aria-label="编辑材料">${icon('edit')}</button><button class="icon-button" data-action="delete" aria-label="删除材料">${icon('delete_outline')}</button></div>` : ''}`;
    const data = scene.id === 'add' ? { ...sample, name: '', code: 'M329', type: '其他', quantity: 1, unit: '个', price: 0, supplier: '', description: '' } : { ...sample };
    screen.querySelector('.app-content').innerHTML = detail ? detailMarkup(current) : formMarkup(data, scene.id);
    if (!detail) screen.querySelector('.app-footer').innerHTML = `<button class="button secondary" data-action="cancel">取消</button><button class="button primary" data-action="save">${scene.id === 'edit' ? '保存修改' : '添加材料'}</button>`;
    screen.querySelector('.picker').hidden = true;
    screen.addEventListener('click', event => {
      const picker = event.target.closest('[data-picker]');
      const chip = event.target.closest('[data-unit]');
      const action = event.target.closest('[data-action]')?.dataset.action;
      if (picker) openPicker(screen, picker.dataset.picker);
      if (chip) { screen.querySelector('form').elements.unit.value = chip.dataset.unit; screen.querySelector('.unit-row').innerHTML = unitButtons(chip.dataset.unit); }
      if (event.target.closest('.close-picker')) { screen.querySelector('.picker').close(); screen.querySelector('.picker').hidden = true; }
      if (action === 'save') saveForm(screen, scene.id);
      if (action === 'edit') { fillForm(document.querySelector('[data-scene="edit"]'), current); setView('edit'); }
      if (action === 'delete') confirmDelete(screen);
      if (action === 'back' || action === 'cancel') { setView(scene.id === 'edit' ? 'detail' : 'all'); }
    });
    screen.addEventListener('input', event => {
      const form = screen.querySelector('form');
      if (!form) return;
      if (['quantity', 'price'].includes(event.target.name)) { const total = Number(form.elements.quantity.value) * Number(form.elements.price.value); form.querySelector('[data-total]').textContent = `¥${money(Number.isFinite(total) ? total : 0)}`; }
    });
    screen.addEventListener('submit', event => { event.preventDefault(); saveForm(screen, scene.id); });
    document.querySelector('#gallery').append(column);
  }
  document.querySelectorAll('nav [data-view]').forEach(button => { button.onclick = () => setView(button.dataset.view); });
  document.querySelector('#offline-toggle').onchange = event => { document.querySelectorAll('.offline-banner').forEach(banner => { banner.hidden = !event.target.checked; }); };
  window.addEventListener('hashchange', () => setView(location.hash.slice(1) || 'all'));
  setView(location.hash.slice(1) || 'all');
}
initialize();
