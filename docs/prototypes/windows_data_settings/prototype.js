'use strict';

// Design-only sample data. No network requests, disk writes, or credential storage.
const DEMO = Object.freeze({
  connection: { source: 'mysql', host: '192.168.31.89', port: '3306', database: 'dental_clinic', 'db-user': 'root', 'app-user': 'admin' },
  replicaPath: 'data/mysql_cache/[当前主库标识]/cache_v1.sqlite',
  directories: { 1: 'D:\\诊所备份', 2: 'E:\\诊所备份' },
  targets: {
    primary: { name: 'MySQL 主库', file: 'dental_clinic', format: 'JSON 归档 + manifest', location: '192.168.31.89:3306/dental_clinic', content: '业务数据、主库协议表与图片', restoreTitle: '恢复 MySQL 主库归档', limit: '仅恢复到明确的空隔离库', rules: '先校验归档与 manifest，再确认空隔离库的连接与权限。此入口不覆盖当前正式主库。', description: '选择主库归档，先检查目标与恢复条件。' },
    replica: { name: 'MySQL 专属副本', file: 'cache_v1.sqlite', format: 'SQLite + manifest', location: 'data/mysql_cache/[当前主库标识]/cache_v1.sqlite', content: '完整副本、未回传任务、图片与恢复草稿', restoreTitle: '恢复本机专属副本', limit: '仅限同一数据库、同一设备', rules: '先校验同库、同设备身份及待回传任务、恢复批次状态；满足条件后保护当前副本，确认替换范围，恢复后完整重启应用。', description: '选取备份后，先检查来源与恢复条件。' },
    standalone: { name: '独立 SQLite', file: '尚未选择文件', format: '独立库备份', location: '尚未配置独立 SQLite 文件', content: '所选独立库的全部表，不参与 MySQL 回传', restoreTitle: '恢复独立 SQLite', limit: '先选择目标文件并保护原文件', rules: '先明确将被替换的独立库文件并保护原文件，再校验备份类型和实际影响范围。不能将 MySQL 专属副本作为独立库恢复。', description: '选取独立库备份，再核对将替换的文件。' },
  },
});

const $ = (selector) => document.querySelector(selector);
const $$ = (selector) => [...document.querySelectorAll(selector)];
const form = $('#source-form');
const dialog = $('#detail-dialog');
let toastTimer;
let savedConnection = { ...DEMO.connection };
let selectedTarget = 'replica';
let reconnectSeconds = '30';
let backupBusy = false;
let chosenSqliteFile = null;
let savedSqliteFile = null;
let pendingRestart = false;
let chosenRestoreFile = null;
let dialogAction = null;
const directories = { ...DEMO.directories };

function toast(message) {
  clearTimeout(toastTimer);
  $('#toast').textContent = message;
  $('#toast').hidden = false;
  toastTimer = setTimeout(() => { $('#toast').hidden = true; }, 4500);
}

function openDialog(title, content, actionLabel = '知道了', action = null) {
  $('#dialog-title').textContent = title;
  $('#dialog-content').replaceChildren(content);
  $('#dialog-done').textContent = actionLabel;
  dialogAction = action;
  dialog.showModal();
}

function element(tag, text, className) {
  const node = document.createElement(tag);
  if (text !== undefined) node.textContent = text;
  if (className) node.className = className;
  return node;
}

function selectPage(page, moveFocus = false) {
  const selectedPage = page === 'backup' ? 'backup' : 'source';
  $$('.tab').forEach((tab) => {
    const selected = tab.dataset.page === selectedPage;
    tab.classList.toggle('active', selected);
    tab.setAttribute('aria-selected', String(selected));
    tab.tabIndex = selected ? 0 : -1;
    if (selected && moveFocus) tab.focus();
  });
  $$('.page-panel').forEach((panel) => { panel.hidden = panel.id !== `${selectedPage}-page`; });
  $('#breadcrumb-current').textContent = selectedPage === 'backup' ? '备份与恢复' : '数据源配置';
  history.replaceState(null, '', `#${selectedPage}`);
}

function updateChoices(name) {
  $$(`input[name="${name}"]`).forEach((radio) => radio.closest('.choice')?.classList.toggle('selected', radio.checked));
}

function updateMode() {
  const mysql = $('input[name="source"]:checked').value === 'mysql';
  $('#mysql-fields').hidden = !mysql;
  $('#sqlite-fields').hidden = mysql;
  $('#reconnect-card').hidden = !mysql;
  $('#replica-card').hidden = !mysql;
  $$('#mysql-fields input').forEach((input) => { input.disabled = !mysql; });
  updateChoices('source');
}

function fillForm() {
  Object.entries(savedConnection).forEach(([key, value]) => {
    if (key === 'source') $(`input[name="source"][value="${value}"]`).checked = true;
    else $(`#${key}`).value = value;
  });
  $('#db-password').value = '';
  $('#db-password').type = 'password';
  $('#toggle-password').setAttribute('aria-label', '显示密码');
  $('#toggle-password').setAttribute('aria-pressed', 'false');
  chosenSqliteFile = savedSqliteFile;
  $('#sqlite-path').value = savedSqliteFile || '';
  updateMode();
  markClean();
}

function markClean() {
  $('#edit-badge').textContent = pendingRestart ? '待重启生效' : '已保存';
  $('#edit-badge').className = pendingRestart ? 'badge warning' : 'badge neutral';
}

function markDirty() {
  $('#edit-badge').textContent = '有未保存修改';
  $('#edit-badge').className = 'badge warning';
  $('#connection-feedback').textContent = '输入尚未保存，当前连接保持不变';
}

function renderTarget() {
  const target = DEMO.targets[selectedTarget];
  updateChoices('target');
  $('#target-file').textContent = target.file;
  $('#backup-summary').textContent = `当前对象：${target.name}`;
  $('#target-format').textContent = target.format;
  $('#restore-title').textContent = target.restoreTitle;
  $('#restore-description').textContent = target.description;
  $('#restore-limit').lastChild.textContent = target.limit;
  $('#restore-rule-text').textContent = target.rules;
  $('#restore-rules').open = false;
  $('#backup-feedback').hidden = true;
}

$$('.tab').forEach((tab, index, tabs) => {
  tab.addEventListener('click', () => selectPage(tab.dataset.page));
  tab.addEventListener('keydown', (event) => {
    let next;
    if (event.key === 'ArrowRight') next = (index + 1) % tabs.length;
    if (event.key === 'ArrowLeft') next = (index - 1 + tabs.length) % tabs.length;
    if (event.key === 'Home') next = 0;
    if (event.key === 'End') next = tabs.length - 1;
    if (next !== undefined) { event.preventDefault(); selectPage(tabs[next].dataset.page, true); }
  });
});
$$('[data-go]').forEach((button) => button.addEventListener('click', () => selectPage(button.dataset.go, true)));
form.addEventListener('input', markDirty);
$$('input[name="source"]').forEach((input) => input.addEventListener('change', () => { updateMode(); markDirty(); }));
$('#cancel-edit').addEventListener('click', () => { fillForm(); $('#connection-feedback').textContent = '保存前可先测试连接'; toast('已取消本轮修改'); });
$('#toggle-password').addEventListener('click', () => {
  const show = $('#db-password').type === 'password';
  $('#db-password').type = show ? 'text' : 'password';
  $('#toggle-password').setAttribute('aria-label', show ? '隐藏密码' : '显示密码');
  $('#toggle-password').setAttribute('aria-pressed', String(show));
});
$('#test-connection').addEventListener('click', () => {
  if (!form.reportValidity()) return;
  $('#connection-feedback').textContent = '演示：连接测试通过，配置尚未保存';
  toast('连接测试演示完成，未发起真实数据库连接');
});
$('#save-reconnect').addEventListener('click', () => {
  reconnectSeconds = $('input[name="reconnect"]:checked').value;
  $('#reconnect-current').textContent = `当前 ${reconnectSeconds === '60' ? '1 分钟' : `${reconnectSeconds} 秒`}${reconnectSeconds === '30' ? ' · 默认' : ''}`;
  toast('演示：重连周期已单独保存，连接表单尚未保存');
});
form.addEventListener('submit', (event) => {
  event.preventDefault();
  const source = $('input[name="source"]:checked').value;
  if (source === 'sqlite' && !chosenSqliteFile) { toast('请先选择已有独立 SQLite 文件'); return; }
  const content = document.createElement('div');
  content.append(element('p', '演示：新配置已保存，完整关闭并重新启动应用后生效。当前生效连接保持不变。'), element('p', '此 HTML 设计稿不会连接数据库，也不会写入应用配置或保存密码。', 'dialog-notice'));
  savedConnection = { source };
  ['host', 'port', 'database', 'db-user', 'app-user'].forEach((key) => { savedConnection[key] = $(`#${key}`).value.trim(); });
  savedSqliteFile = chosenSqliteFile;
  pendingRestart = true;
  $('#db-password').value = '';
  $('#edit-badge').textContent = '待重启生效';
  $('#edit-badge').className = 'badge warning';
  openDialog('配置已保存 · 演示', content);
});
$('#select-sqlite').addEventListener('click', () => $('#sqlite-file').click());
$('#sqlite-file').addEventListener('change', (event) => {
  const file = event.target.files[0];
  if (!file) return;
  if (!/\.(db|sqlite|sqlite3)$/i.test(file.name)) { toast('请选择 .db、.sqlite 或 .sqlite3 文件'); return; }
  chosenSqliteFile = file.name;
  $('#sqlite-path').value = file.name;
  markDirty();
  toast('演示：已选择文件；库类型与结构尚未验证');
});
$$('input[name="target"]').forEach((radio) => radio.addEventListener('change', () => {
  selectedTarget = radio.value;
  renderTarget();
  toast(`演示：备份对象改为${DEMO.targets[selectedTarget].name}，业务数据源保持不变`);
}));
$('#target-details').addEventListener('click', () => {
  const target = DEMO.targets[selectedTarget];
  const content = document.createElement('div');
  const list = element('dl', undefined, 'detail-list');
  const state = selectedTarget === 'standalone' ? '尚未配置，执行前需选择独立文件' : '演示对象；实际连接及权限需在执行时验证';
  [['对象', target.name], ['位置', target.location], ['格式', target.format], ['备份内容', target.content], ['状态', state]].forEach(([name, value]) => { list.append(element('dt', name), element('dd', value)); });
  content.append(list);
  openDialog('备份对象详情', content);
});
$$('[data-directory]').forEach((button) => button.addEventListener('click', () => {
  const number = button.dataset.directory;
  const content = document.createElement('div');
  const label = element('label', '目录路径');
  const input = element('input');
  input.value = directories[number];
  input.id = 'directory-input';
  input.autocomplete = 'off';
  label.append(input);
  content.append(label, element('p', '设计稿仅演示路径编辑，不访问磁盘或创建目录。目录 2 可留空。', 'dialog-notice'));
  openDialog(`更改备份目录 ${number}`, content, '保存目录', () => {
    const value = input.value.trim();
    if (number === '1' && !value) { input.setCustomValidity('请填写主要备份目录'); input.reportValidity(); return false; }
    if (value && !/^(?:[a-z]:[\\/]|\\\\[^\\]+\\[^\\]+)/i.test(value)) { input.setCustomValidity('请输入完整 Windows 路径，例如 D:\\诊所备份'); input.reportValidity(); return false; }
    directories[number] = value;
    $(`#directory-${number}`).textContent = value || '未设置';
    toast('演示：目录已更新');
    return true;
  });
  input.addEventListener('input', () => input.setCustomValidity(''));
}));
$('#auto-toggle').addEventListener('click', () => {
  const enabled = $('#auto-toggle').getAttribute('aria-checked') !== 'true';
  $('#auto-toggle').setAttribute('aria-checked', String(enabled));
  $('#backup-frequency').disabled = !enabled;
  $('#auto-status').textContent = enabled ? '已开启' : '已关闭';
  $('#auto-status').className = enabled ? 'badge success' : 'badge neutral';
  toast(`演示：自动备份${enabled ? '已开启' : '已关闭'}，未启动实际任务`);
});
$('#backup-frequency').addEventListener('change', () => toast('演示：自动备份频率已更新'));
$('#backup-now').addEventListener('click', () => {
  if (backupBusy) return;
  if (selectedTarget === 'standalone') { toast('请先配置独立 SQLite 文件，再进行备份'); return; }
  backupBusy = true;
  $('#backup-now').disabled = true;
  $$('.backup-targets input').forEach((input) => { input.disabled = true; });
  $('#backup-now').lastChild.textContent = '演示中…';
  $('.backup-progress').hidden = false;
  $('#backup-feedback').hidden = true;
  setTimeout(() => {
    backupBusy = false;
    $('#backup-now').disabled = false;
    $$('.backup-targets input').forEach((input) => { input.disabled = false; });
    $('#backup-now').lastChild.textContent = '立即备份';
    $('.backup-progress').hidden = true;
    $('#backup-feedback').hidden = false;
    $('#backup-feedback').textContent = `演示完成：一次快照 → ${directories[2] ? '两个目录' : '主要目录'}。未生成真实备份，最近成功时间保持不变。`;
  }, 1100);
});
$('#restore-open').addEventListener('click', () => {
  chosenRestoreFile = null;
  const target = DEMO.targets[selectedTarget];
  const content = document.createElement('div');
  content.append(element('p', target.rules));
  const label = element('label', '备份文件');
  label.style.marginTop = '16px';
  const file = element('input');
  file.type = 'file';
  file.id = 'restore-file';
  file.accept = '.json,.sqlite,.sqlite3,.db,.zip';
  file.style.marginTop = '8px';
  file.addEventListener('change', () => { chosenRestoreFile = file.files[0] || null; });
  label.append(file);
  content.append(label, element('p', '此处仅展示恢复流程，不读取文件内容，不执行预检或恢复。正式页面需同时校验配套 manifest。', 'dialog-notice'));
  openDialog('选择备份 · 恢复预检', content, '预检流程演示', () => {
    if (!chosenRestoreFile) { toast('请先选择一个备份文件'); return false; }
    const result = document.createElement('div');
    result.append(element('p', `已选文件：${chosenRestoreFile.name}`), element('p', `目标：${target.name}`), element('p', target.rules), element('p', '尚未执行真实预检，不能确认此文件可恢复。设计稿在此结束，不开放执行恢复。', 'dialog-notice'));
    dialog.close();
    openDialog('恢复预检 · 流程示意', result);
    return false;
  });
});
$('#show-logs').addEventListener('click', () => {
  const content = element('div', undefined, 'empty-log');
  content.append(element('h3', '暂无备份记录'), element('p', '真实备份完成后，在这里查看对象、时间、目录与结果。'), element('p', '交互稿中的备份演示不计入实际日志。'));
  openDialog('备份日志', content);
});
$('#dialog-close').addEventListener('click', () => dialog.close());
$('#dialog-done').addEventListener('click', () => { if (!dialogAction || dialogAction() !== false) dialog.close(); });
dialog.addEventListener('click', (event) => {
  const rect = dialog.getBoundingClientRect();
  if (event.target === dialog && (event.clientX < rect.left || event.clientX > rect.right || event.clientY < rect.top || event.clientY > rect.bottom)) dialog.close();
});

$('#effective-address').textContent = `${DEMO.connection.host}:${DEMO.connection.port}/${DEMO.connection.database}`;
$('#replica-location').textContent = DEMO.replicaPath;
Object.entries(directories).forEach(([number, value]) => { $(`#directory-${number}`).textContent = value; });
fillForm();
renderTarget();
selectPage(location.hash === '#backup' ? 'backup' : 'source');
