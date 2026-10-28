(() => {
  'use strict';
  const $ = (selector) => document.querySelector(selector);
  const $$ = (selector) => [...document.querySelectorAll(selector)];
  const esc = (value) => String(value).replace(/[&<>"']/g, (char) => ({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[char]));
  const icon = (name) => `<span class="mi" aria-hidden="true">${name}</span>`;
  const roleInfo = {
    admin:{label:'管理员',icon:'admin_panel_settings',copy:'用于标识系统管理员账号。'},
    doctor:{label:'医生',icon:'medical_services',copy:'用于标识诊疗工作中的医生账号。'},
    user:{label:'普通用户',icon:'person_outline',copy:'用于标识普通使用者账号。'},
  };
  const seed = [
    {id:1,username:'admin',email:'admin@example.com',role:'admin',doctor:'陈医生',created:'2025-03-02',avatar:null},
    {id:2,username:'wanglin',email:'wanglin@example.com',role:'doctor',doctor:'王医生',created:'2025-10-22',avatar:null},
    {id:3,username:'linqing',email:'linqing@example.com',role:'user',doctor:'林晴',created:'2026-10-20',avatar:null},
  ];
  let users = structuredClone(seed);
  let selectedId = 2;
  let filter = 'all';
  let query = '';
  let toastTimer;
  const forms = {add:{role:'user',avatar:null},edit:{role:'doctor',avatar:null}};
  const scenes = {
    list:{number:'01',title:'用户列表',note:'精简卡片 · 搜索与角色筛选 · 查看、编辑与删除'},
    detail:{number:'02',title:'查看用户',note:'账号资料、角色和医生信息集中呈现'},
    add:{number:'03',title:'添加用户',note:'完整页面填写 · 不再挤在小弹窗中'},
    edit:{number:'04',title:'编辑用户',note:'沿用相同分组 · 密码留空则保持不变'},
  };
  const gallery = $('#gallery');
  const selected = () => users.find((user) => user.id === selectedId);
  const screen = (name) => $(`[data-scene="${name}"]`);
  const roleTag = (role) => `<span class="tag role-${role}">${icon(roleInfo[role].icon)}${roleInfo[role].label}</span>`;
  const avatar = (user, extra = '') => `<div class="avatar ${extra}">${user.avatar ? `<img src="${esc(user.avatar)}" alt="用户头像">` : esc((user.doctor || user.username).slice(0,1))}</div>`;

  function mount() {
    for (const [name,scene] of Object.entries(scenes)) {
      const fragment = $('#screen-template').content.cloneNode(true);
      const element = fragment.querySelector('.screen');
      element.dataset.scene = name;
      element.querySelector('.caption-index').textContent = scene.number;
      element.querySelector('.caption h2').textContent = scene.title;
      element.querySelector('.caption p').textContent = scene.note;
      element.querySelector('.app-bar').innerHTML = `<button class="icon-button plain" data-action="${name === 'list' ? 'overview' : 'cancel'}" data-scene-action="${name}" aria-label="${name === 'list' ? '返回预览' : '返回用户列表'}">${icon('arrow_back')}</button><h3>${name === 'list' ? '用户管理' : name === 'detail' ? '用户详情' : scene.title}</h3>${name === 'list' ? `<button class="icon-button accent" data-action="refresh" aria-label="刷新用户">${icon('refresh')}</button>` : name === 'detail' ? `<button class="icon-button accent" data-action="edit" aria-label="编辑当前用户">${icon('edit')}</button>` : '<span></span>'}`;
      gallery.append(fragment);
    }
  }

  function setView(view) {
    if (!['all',...Object.keys(scenes)].includes(view)) view = 'all';
    gallery.dataset.view = view;
    $$('nav [data-view]').forEach((button) => {
      button.classList.toggle('active', button.dataset.view === view);
      button.setAttribute('aria-pressed', String(button.dataset.view === view));
    });
    $$('.screen').forEach((element) => element.classList.toggle('captured', element.dataset.scene === view));
  }

  function toast(text, scene = 'list') {
    clearTimeout(toastTimer);
    $$('.toast').forEach((element) => element.hidden = true);
    const element = screen(scene).querySelector('.toast');
    element.textContent = text; element.hidden = false;
    toastTimer = setTimeout(() => element.hidden = true, 2600);
  }

  function renderList() {
    const filtered = users.filter((user) => (filter === 'all' || user.role === filter) && [user.username,user.email,user.doctor].some((text) => text.toLowerCase().includes(query.toLowerCase().trim())));
    const content = screen('list').querySelector('.content');
    const oldScroll = content.scrollTop;
    content.innerHTML = `
      <div class="page-heading"><div><h4>用户账号</h4><p>管理账号资料与用户身份</p></div><button class="icon-button" data-action="add" aria-label="添加用户">${icon('person_add')}</button></div>
      <section class="card stats" aria-label="用户统计"><div class="stat total"><b>${users.length}</b><span>总用户</span></div><div class="stat admin"><b>${users.filter((user)=>user.role === 'admin').length}</b><span>管理员</span></div><div class="stat doctor"><b>${users.filter((user)=>user.role === 'doctor').length}</b><span>医生</span></div><div class="stat user"><b>${users.filter((user)=>user.role === 'user').length}</b><span>普通用户</span></div></section>
      <div class="search-box">${icon('search')}<label class="sr-only" for="user-search">搜索姓名、用户名或邮箱</label><input type="search" id="user-search" placeholder="搜索姓名、用户名或邮箱" value="${esc(query)}"><button data-action="clear-search" aria-label="清空搜索" ${query ? '' : 'hidden'}>${icon('cancel')}</button></div>
      <div class="filter-bar" aria-label="按角色筛选">${['all','admin','doctor','user'].map((role) => `<button class="choice ${filter === role ? 'selected' : ''}" data-filter="${role}" aria-pressed="${filter === role}">${role === 'all' ? '全部' : roleInfo[role].label}</button>`).join('')}</div>
      <div class="list-label"><strong>${query ? '搜索结果' : '账号列表'}</strong><span>${filtered.length} 个账号</span></div>
      <div id="user-list">${filtered.length ? filtered.map((user) => `
        <article class="card user-card" data-user="${user.id}">
          <div class="user-card-top"><button class="user-card-main" data-action="view" data-id="${user.id}" aria-label="查看 ${esc(user.doctor)}">${avatar(user)}<span class="user-card-copy"><strong>${esc(user.doctor || user.username)}</strong><small>@${esc(user.username)}</small><small>${esc(user.email)}</small></span></button><div class="user-card-actions"><button class="icon-button accent" data-action="edit" data-id="${user.id}" aria-label="编辑 ${esc(user.doctor)}">${icon('edit')}</button><button class="icon-button danger" data-action="delete" data-id="${user.id}" aria-label="删除 ${esc(user.doctor)}">${icon('delete_outline')}</button></div></div>
          <div class="user-card-bottom">${roleTag(user.role)}<span class="tag">${icon('medical_services')}${esc(user.doctor)}</span><time datetime="${user.created}">${icon('event')}${user.created}</time></div>
        </article>`).join('') : `<div class="empty">${icon('person_search')}未找到匹配的用户<br><button class="text-button" data-action="reset-filters">清除筛选</button></div>`}</div>`;
    content.scrollTop = oldScroll;
  }

  function renderDetail() {
    const user = selected();
    const content = screen('detail').querySelector('.content');
    const footer = screen('detail').querySelector('.app-footer');
    if (!user) { content.innerHTML = `<div class="empty">${icon('person_off')}用户已移除<br><button class="text-button" data-action="back-list">返回列表</button></div>`; footer.hidden = true; return; }
    content.innerHTML = `<section class="card profile-card">${avatar(user,'large')}<h4>${esc(user.doctor || user.username)}</h4><p>@${esc(user.username)}</p><div class="profile-tags">${roleTag(user.role)}<span class="tag">用户 ID · ${user.id}</span></div></section>
      <section class="card"><div class="card-title">${icon('person_outline')}<h4>账号信息</h4></div><div class="info-row"><span class="info-label">用户名</span><strong class="info-value">${esc(user.username)}</strong></div><div class="info-row"><span class="info-label">邮箱</span><span class="info-value">${esc(user.email)}</span></div><div class="info-row"><span class="info-label">医生姓名</span><span class="info-value">${esc(user.doctor)}</span></div><div class="info-row"><span class="info-label">创建日期</span><span class="info-value">${user.created}</span></div></section>
      <section class="card"><div class="card-title">${icon('badge')}<h4>角色身份</h4></div><div class="role-description"><strong>${icon(roleInfo[user.role].icon)}${roleInfo[user.role].label}</strong><p>${roleInfo[user.role].copy}</p></div></section>`;
    footer.hidden = false; footer.classList.add('single');
    footer.innerHTML = `<button class="button primary" data-action="edit">${icon('edit')}编辑用户</button>`;
  }

  function passwordField(scene, name, label, placeholder, required) {
    return `<div class="form-group"><label class="field-label" for="${scene}-${name}"><span>${label}${required ? '<span class="required">*</span>' : ''}</span></label><div class="password-wrap"><input id="${scene}-${name}" name="${name}" type="password" autocomplete="new-password" placeholder="${placeholder}" ${required ? 'required' : ''}><button type="button" data-password="${scene}-${name}" aria-label="显示${label}">${icon('visibility_off')}</button></div></div>`;
  }

  function renderForm(scene) {
    const editing = scene === 'edit';
    const user = editing ? selected() : null;
    if (editing && !user) { screen(scene).querySelector('.content').innerHTML = '<div class="empty">请先在列表选择用户</div>'; screen(scene).querySelector('.app-footer').hidden = true; return; }
    const state = forms[scene] = {role:user?.role || 'user',avatar:user?.avatar || null};
    const content = screen(scene).querySelector('.content');
    content.innerHTML = `<form id="${scene}-form" data-form-scene="${scene}" novalidate><div class="form-error" role="alert" hidden></div>
      <section class="card"><div class="card-title">${icon('account_circle')}<h4>用户头像</h4><span class="tag">可选</span></div><div class="avatar-upload"><div class="avatar large" id="${scene}-avatar">${state.avatar ? `<img src="${esc(state.avatar)}" alt="用户头像">` : icon('person_outline')}</div><div class="avatar-upload-copy"><strong>设置一个容易辨认的头像</strong><p>支持 JPG、PNG 图片</p><div class="avatar-buttons"><button class="text-button" type="button" data-upload="${scene}">${icon('add_photo_alternate')}选择图片</button><button class="text-button remove-avatar" type="button" data-remove-avatar="${scene}" ${state.avatar ? '' : 'hidden'}>移除</button></div></div><input type="file" id="${scene}-avatar-file" data-avatar-file="${scene}" accept="image/jpeg,image/png" hidden></div></section>
      <section class="card"><div class="card-title">${icon('person_outline')}<h4>账号信息</h4></div><div class="form-group"><label class="field-label" for="${scene}-username">用户名<span class="required">*</span></label><input id="${scene}-username" name="username" value="${esc(user?.username || '')}" placeholder="请输入用户名" autocomplete="off" maxlength="40" required></div><div class="form-group"><label class="field-label" for="${scene}-email">邮箱<span class="required">*</span></label><input id="${scene}-email" name="email" value="${esc(user?.email || '')}" type="email" placeholder="请输入邮箱地址" autocomplete="off" maxlength="100" required></div>${passwordField(scene,'password',editing ? '新密码' : '密码',editing ? '留空则保留原密码' : '至少 6 个字符',!editing)}${passwordField(scene,'confirm',editing ? '确认新密码' : '确认密码',editing ? '再次输入新密码' : '请再次输入密码',!editing)}${editing ? '<p class="field-note">不修改密码时，这两项留空即可。</p>' : ''}</section>
      <section class="card"><div class="card-title">${icon('badge')}<h4>角色与身份</h4></div><label class="field-label">用户角色<span class="required">*</span></label><div class="role-options" role="group" aria-label="用户角色">${Object.entries(roleInfo).map(([role,info]) => `<button class="role-choice ${state.role === role ? 'selected' : ''}" type="button" data-role="${role}" data-role-scene="${scene}" aria-pressed="${state.role === role}">${icon(info.icon)}${info.label}</button>`).join('')}</div><div class="form-group"><label class="field-label" for="${scene}-doctor">医生姓名<span class="required">*</span></label><input id="${scene}-doctor" name="doctor" value="${esc(user?.doctor || '')}" placeholder="请输入医生姓名" maxlength="40" required></div></section>
      </form>`;
    const footer = screen(scene).querySelector('.app-footer');
    footer.hidden = false;
    footer.innerHTML = `<button class="button secondary" data-action="cancel" data-scene-action="${scene}">取消</button><button class="button primary" type="submit" form="${scene}-form">${editing ? '保存修改' : '添加用户'}</button>`;
  }

  function pickUser(id, view) {
    if (id != null) selectedId = Number(id);
    renderDetail(); renderForm('edit'); setView(view);
  }

  function closeSheets() { $$('.sheet[open]').forEach((dialog) => dialog.close()); }
  function confirmDelete(id, scene) {
    const user = users.find((item) => item.id === Number(id));
    if (!user) return;
    const dialog = screen(scene).querySelector('.sheet');
    dialog.innerHTML = `<div class="sheet-handle"></div><header class="sheet-head"><h4>删除用户</h4><button class="icon-button plain" data-action="close-sheet" aria-label="关闭">${icon('close')}</button></header><p class="sheet-copy">确认删除用户「${esc(user.doctor || user.username)}」？</p><div class="sheet-actions"><button class="button secondary" data-action="close-sheet">取消</button><button class="button danger" data-confirm-delete="${user.id}">确认删除</button></div>`;
    dialog.show(); dialog.querySelector('[data-action="close-sheet"]').focus({preventScroll:true});
  }

  document.addEventListener('click', (event) => {
    const nav = event.target.closest('nav [data-view]');
    if (nav) { setView(nav.dataset.view); return; }
    const filterButton = event.target.closest('[data-filter]');
    if (filterButton) { filter = filterButton.dataset.filter; renderList(); return; }
    const roleButton = event.target.closest('[data-role]');
    if (roleButton) {
      forms[roleButton.dataset.roleScene].role = roleButton.dataset.role;
      roleButton.closest('.role-options').querySelectorAll('button').forEach((button) => { button.classList.toggle('selected', button === roleButton); button.setAttribute('aria-pressed',String(button === roleButton)); });
      return;
    }
    const passwordButton = event.target.closest('[data-password]');
    if (passwordButton) {
      const input = document.getElementById(passwordButton.dataset.password);
      input.type = input.type === 'password' ? 'text' : 'password';
      passwordButton.innerHTML = icon(input.type === 'password' ? 'visibility_off' : 'visibility');
      passwordButton.setAttribute('aria-label', input.type === 'password' ? '显示密码' : '隐藏密码');
      return;
    }
    const uploadButton = event.target.closest('[data-upload]');
    if (uploadButton) { document.getElementById(`${uploadButton.dataset.upload}-avatar-file`).click(); return; }
    const remove = event.target.closest('[data-remove-avatar]');
    if (remove) { forms[remove.dataset.removeAvatar].avatar = null; document.getElementById(`${remove.dataset.removeAvatar}-avatar`).innerHTML = icon('person_outline'); remove.hidden = true; return; }
    const deletion = event.target.closest('[data-confirm-delete]');
    if (deletion) {
      users = users.filter((user) => user.id !== Number(deletion.dataset.confirmDelete));
      closeSheets(); renderList(); renderDetail(); renderForm('edit'); setView('list'); toast('用户已删除'); return;
    }
    const button = event.target.closest('[data-action]');
    if (!button) return;
    const action = button.dataset.action;
    if (action === 'overview') setView('all');
    if (action === 'back-list' || action === 'cancel') {
      if (button.dataset.sceneAction === 'add') renderForm('add');
      if (button.dataset.sceneAction === 'edit') renderForm('edit');
      setView('list');
    }
    if (action === 'add') { renderForm('add'); setView('add'); }
    if (action === 'view') pickUser(button.dataset.id,'detail');
    if (action === 'edit') pickUser(button.dataset.id,'edit');
    if (action === 'delete') confirmDelete(button.dataset.id,button.closest('.screen').dataset.scene);
    if (action === 'close-sheet') closeSheets();
    if (action === 'clear-search' || action === 'reset-filters') { query = ''; if (action === 'reset-filters') filter = 'all'; renderList(); }
    if (action === 'refresh') { renderList(); toast('列表已刷新'); }
  });

  document.addEventListener('input', (event) => {
    if (event.target.id !== 'user-search') return;
    query = event.target.value;
    const cursor = event.target.selectionStart;
    renderList();
    $('#user-search').focus({preventScroll:true});
    if (cursor != null) $('#user-search').setSelectionRange(cursor,cursor);
  });

  document.addEventListener('change', (event) => {
    const scene = event.target.dataset.avatarFile;
    if (!scene) return;
    const file = event.target.files?.[0];
    if (!file || !['image/jpeg','image/png'].includes(file.type)) { toast('请选择 JPG 或 PNG 图片',scene); return; }
    const reader = new FileReader();
    reader.onload = () => { forms[scene].avatar = String(reader.result); document.getElementById(`${scene}-avatar`).innerHTML = `<img src="${esc(reader.result)}" alt="用户头像">`; screen(scene).querySelector('[data-remove-avatar]').hidden = false; };
    reader.readAsDataURL(file);
  });

  document.addEventListener('submit', (event) => {
    const scene = event.target.dataset.formScene;
    if (!scene) return;
    event.preventDefault();
    const form = new FormData(event.target);
    const username = String(form.get('username')).trim();
    const email = String(form.get('email')).trim();
    const doctor = String(form.get('doctor')).trim();
    const password = String(form.get('password'));
    const confirm = String(form.get('confirm'));
    let error = '';
    if (!username) error = '请输入用户名';
    else if (!email || !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)) error = '请输入有效的邮箱地址';
    else if (users.some((user) => user.username === username && (scene === 'add' || user.id !== selectedId))) error = '该用户名已存在';
    else if ((scene === 'add' || password) && password.length < 6) error = '密码至少需要 6 个字符';
    else if (password !== confirm) error = '两次输入的密码不一致';
    else if (!doctor) error = '请输入医生姓名';
    const errorElement = event.target.querySelector('.form-error');
    errorElement.textContent = error; errorElement.hidden = !error;
    if (error) { screen(scene).querySelector('.content').scrollTop = 0; return; }
    const user = {id:scene === 'add' ? Math.max(0,...users.map((item) => item.id)) + 1 : selectedId, username,email,doctor,role:forms[scene].role,avatar:forms[scene].avatar,created:scene === 'add' ? '2026-10-26' : selected().created};
    if (scene === 'add') users.push(user);
    else users = users.map((item) => item.id === selectedId ? user : item);
    selectedId = user.id;
    renderList(); renderDetail(); renderForm('add'); renderForm('edit'); setView('detail'); toast(scene === 'add' ? '用户已添加' : '用户资料已更新','detail');
  });

  document.addEventListener('keydown', (event) => { if (event.key === 'Escape') closeSheets(); });
  $('#offline-toggle').addEventListener('change', (event) => $$('.offline').forEach((element) => element.hidden = !event.target.checked));
  $('#reset-demo').addEventListener('click', () => { clearTimeout(toastTimer); $$('.toast').forEach((element) => element.hidden = true); users = structuredClone(seed); selectedId = 2; filter = 'all'; query = ''; closeSheets(); renderList(); renderDetail(); renderForm('add'); renderForm('edit'); setView('all'); });
  mount(); renderList(); renderDetail(); renderForm('add'); renderForm('edit');
  const params = new URLSearchParams(location.search);
  setView(params.get('view') || 'all');
  if (params.has('capture')) document.body.classList.add('capture');
})();
