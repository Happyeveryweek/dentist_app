(() => {
  'use strict';
  const root = document.documentElement;
  const screen = document.querySelector('#app-screen');
  const overlay = document.querySelector('#overlay');
  const sheet = document.querySelector('#export-sheet');
  const form = document.querySelector('#export-options');
  const openButton = document.querySelector('#open-export');
  const inputs = [...form.querySelectorAll('input')];
  const defaults = { purchaseRecord: false, purchaseSummary: true, purchaseDetails: true };
  const names = { purchaseRecord: '采购记录基本信息', purchaseSummary: '采购汇总统计', purchaseDetails: '采购项目明细' };
  const items = [
    { name: '牙胶尖 25# 02锥度', quantity: 2, unit: '盒' },
    { name: '次氯酸钠溶液', quantity: 1, unit: '桶' },
    { name: '牙胶尖 20# 02锥度', quantity: 5, unit: '盒' }
  ];
  document.querySelector('#sample-items').innerHTML = items.map(item => `<article class="sample-item"><h4>${item.name}</h4><div class="item-values"><div><small>数量</small><strong class="blue">${item.quantity}</strong></div><div><small>单价</small><strong>¥0</strong></div><div><small>单位</small><strong>${item.unit}</strong></div><div><small>总价</small><strong class="green">¥0</strong></div></div></article>`).join('');
  let saved = { ...defaults };
  let toastTimer;
  function update() {
    for (const input of inputs) input.closest('.option-card').classList.toggle('selected', input.checked);
    const count = inputs.filter(input => input.checked).length;
    document.querySelector('#selected-count').textContent = `已选择 ${count} 项内容`;
  }
  function setOptions(options) {
    for (const input of inputs) input.checked = options[input.name];
    update();
  }
  function open() {
    setOptions(saved);
    overlay.hidden = false;
    document.querySelector('.app-bar').inert = true;
    document.querySelector('.app-content').inert = true;
    document.querySelector('#toast').hidden = true;
    document.querySelector('#close-export').focus({ preventScroll: true });
  }
  function close() {
    overlay.hidden = true;
    document.querySelector('.app-bar').inert = false;
    document.querySelector('.app-content').inert = false;
    openButton.focus({ preventScroll: true });
  }
  function toast(message) {
    clearTimeout(toastTimer);
    const element = document.querySelector('#toast');
    element.textContent = message;
    element.hidden = false;
    toastTimer = setTimeout(() => { element.hidden = true; }, 3500);
  }
  form.addEventListener('change', update);
  form.addEventListener('submit', event => event.preventDefault());
  for (const id of ['close-export', 'cancel-export', 'scrim']) document.getElementById(id).addEventListener('click', close);
  openButton.addEventListener('click', open);
  document.querySelector('.back-button').addEventListener('click', () => toast('当前为采购详情的交互示例'));
  document.querySelector('#confirm-export').addEventListener('click', () => {
    const selected = inputs.filter(input => input.checked).map(input => names[input.name]);
    close();
    document.querySelector('#demo-result').hidden = false;
    document.querySelector('#demo-result-text').textContent = selected.length ? `已选择：${selected.join('、')}。` : '本次未选择内容。';
    toast(selected.length ? `导出演示 · 已选择 ${selected.length} 项内容` : '导出演示 · 本次未选择内容');
  });
  document.querySelector('#reset').addEventListener('click', () => {
    saved = { ...defaults };
    document.querySelector('#demo-result').hidden = true;
    open();
  });
  document.querySelectorAll('[data-width]').forEach(button => button.addEventListener('click', () => {
    root.style.setProperty('--phone-width', `${button.dataset.width}px`);
    document.querySelectorAll('[data-width]').forEach(item => item.setAttribute('aria-pressed', String(item === button)));
  }));
  document.querySelector('#large-text').addEventListener('change', event => {
    screen.style.setProperty('--ui-scale', event.target.checked ? '1.5' : '1');
  });
  sheet.addEventListener('keydown', event => {
    if (event.key === 'Escape') { event.preventDefault(); close(); }
    if (event.key !== 'Tab') return;
    const focusable = [...sheet.querySelectorAll('button, input')];
    const first = focusable[0], last = focusable[focusable.length - 1];
    if (event.shiftKey && document.activeElement === first) { event.preventDefault(); last.focus(); }
    else if (!event.shiftKey && document.activeElement === last) { event.preventDefault(); first.focus(); }
  });
  open();
})();
