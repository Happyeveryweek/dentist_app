(() => {
  const DEFAULT_SQLITE =
    '/data/user/0/com.example.dentist_app/app_flutter/dentist_standalone.db';
  const PICKED_SQLITE =
    '/storage/emulated/0/Download/clinic_backup_standalone.db';

  const state = {
    scene: 'welcome',
    path: 'sqlite',
    sqliteMode: 'create', // create | existing
    sqlitePath: DEFAULT_SQLITE,
    readyMode: 'sqlite',
    mysqlSaved: false,
  };

  const $ = (sel, root = document) => root.querySelector(sel);
  const $$ = (sel, root = document) => [...root.querySelectorAll(sel)];

  const notes = {
    welcome: {
      title: '选择数据路径',
      description:
        '新设备无 sync_profile_v2.json 时进入本屏。默认推荐本机独立 SQLite，避免把用户推去填 MySQL。',
      steps: [
        '确认是否单机使用本机库',
        '多机共用诊所主库则选 MySQL',
        '点底部「下一步」',
      ],
      impl: '缺配置 → firstRunRequired；勿再只设 diagnosticRequired。',
    },
    sqlite: {
      title: '本机 SQLite 确认',
      description:
        '展示应用私有默认路径，一键创建。高级区才暴露「选择已有文件」，与现网 inspectStandalone 约束一致。',
      steps: [
        '核对默认文件名与私有目录',
        '一般直接「创建并使用」',
        '仅在恢复旧库时展开高级选项',
      ],
      impl: '落地需 selectStandaloneAllowCreate；现网 selectStandalone 不会创建。',
    },
    mysql: {
      title: 'MySQL 主库',
      description:
        '主机默认留空并强调局域网 IP。手机上的 localhost 不会连到 Windows 诊所电脑。',
      steps: [
        '填写诊所电脑局域网 IP 与端口',
        '可先「测试」再保存',
        '保存后进入完成页并提示重启',
      ],
      impl: '保存语义对齐 selectMysql；正式设置页 SyncConfigurationPage 仍保留。',
    },
    ready: {
      title: '完成并重启',
      description: '摘要展示所选模式。完整关闭应用后新数据源才生效。',
      steps: ['核对模式与路径/主机', '完整划掉应用进程', '重新打开进入登录'],
      impl: 'configurationRequiresRestart = true；勿假装已连上业务会话。',
    },
    diagnostic: {
      title: '独立诊断页',
      description:
        '仅配置损坏或会话打不开时出现。文案明确「不是首次安装引导」。',
      steps: [
        '结构检测只读报告',
        '可打开正式数据源配置',
        '新设备缺配置应走首次向导',
      ],
      impl: '与 firstRunRequired 分流，对齐 Windows DatabaseDiagnosticsPage 注释。',
    },
  };

  function showToast(text) {
    const el = $('#toast');
    el.textContent = text;
    el.hidden = false;
    clearTimeout(showToast._t);
    showToast._t = setTimeout(() => {
      el.hidden = true;
    }, 2200);
  }

  function setTheme(theme) {
    document.documentElement.dataset.theme = theme;
    $$('.theme-switch .chip').forEach((b) =>
      b.classList.toggle('active', b.dataset.theme === theme),
    );
  }

  function updateNotes(scene) {
    const n = notes[scene] || notes.welcome;
    $('#note-title').textContent = n.title;
    $('#note-description').textContent = n.description;
    const ol = $('#note-steps');
    ol.innerHTML = '';
    n.steps.forEach((s) => {
      const li = document.createElement('li');
      li.textContent = s;
      ol.appendChild(li);
    });
    $('#note-impl').textContent = n.impl;
  }

  function setStepDots(scene) {
    let step = 1;
    let caption = '步骤 1 / 3 · 选择数据路径';
    if (scene === 'sqlite' || scene === 'mysql') {
      step = 2;
      caption =
        scene === 'sqlite'
          ? '步骤 2 / 3 · 确认本机独立库'
          : '步骤 2 / 3 · 填写主库连接';
    } else if (scene === 'ready') {
      step = 3;
      caption = '步骤 3 / 3 · 完成并重启';
    }
    $$('.step-dots .dot').forEach((d) => {
      d.classList.toggle('on', Number(d.dataset.dot) <= step);
    });
    $('#step-caption').textContent = caption;
  }

  function renderReady() {
    const mysql = state.readyMode === 'mysql';
    $('#ready-title').textContent = mysql
      ? 'MySQL 主库配置已保存'
      : '本机独立 SQLite 已就绪';
    $('#ready-desc').textContent = mysql
      ? '下次启动将连接主库并初始化本机副本。请完整关闭应用后重新打开。'
      : '下次启动将直接使用该文件，无需再次配置。请完整关闭应用后重新打开。';
    const host = $('#host').value.trim() || '（未填）';
    const port = $('#port').value || '3306';
    const db = $('#database').value.trim() || 'dentist';
    const fileLabel =
      state.sqliteMode === 'existing'
        ? state.sqlitePath.split('/').pop()
        : 'dentist_standalone.db';
    $('#ready-meta').innerHTML = mysql
      ? `<div><strong>模式</strong> · MySQL 主库</div>
         <div><strong>主机</strong> · <span class="mono">${host}:${port}</span></div>
         <div><strong>库名</strong> · ${db}</div>`
      : `<div><strong>模式</strong> · 本机独立 SQLite</div>
         <div><strong>方式</strong> · ${
           state.sqliteMode === 'existing' ? '选用已有文件' : '应用私有目录创建'
         }</div>
         <div><strong>文件</strong> · <span class="mono">${fileLabel}</span></div>`;
  }

  function updateFooter(scene) {
    const footer = $('#wizard-footer');
    const back = $('#btn-back');
    const primary = $('#btn-primary');
    const hint = $('#footer-hint');
    if (scene === 'diagnostic' || scene === 'ready') {
      footer.hidden = scene === 'diagnostic';
      if (scene === 'ready') footer.hidden = true;
      return;
    }
    footer.hidden = false;
    if (scene === 'welcome') {
      back.hidden = true;
      hint.textContent = '可随时在「设置 · 数据源」中更改';
      primary.innerHTML =
        '下一步<svg class="icon"><use href="#i-arrow"/></svg>';
    } else if (scene === 'sqlite') {
      back.hidden = false;
      hint.textContent = '保存后需完整重启';
      primary.textContent =
        state.sqliteMode === 'existing' ? '确认并保存' : '创建并使用';
    } else if (scene === 'mysql') {
      back.hidden = false;
      hint.textContent = '连接变更在完整重启后生效';
      primary.textContent = '保存配置';
    }
  }

  function showScene(scene) {
    state.scene = scene;
    $$('.scene-switch .chip').forEach((b) =>
      b.classList.toggle('active', b.dataset.scene === scene),
    );

    const isDiag = scene === 'diagnostic';
    $('#wizard').hidden = isDiag;
    $('#scene-diagnostic').hidden = !isDiag;

    if (!isDiag) {
      ['welcome', 'sqlite', 'mysql', 'ready'].forEach((id) => {
        const el = $(`#scene-${id}`);
        if (el) el.hidden = id !== scene;
      });
      setStepDots(scene);
      updateFooter(scene);
      if (scene === 'ready') renderReady();
      if (scene === 'sqlite') {
        $('#sqlite-default-path').textContent = DEFAULT_SQLITE;
        if (state.sqliteMode === 'create') {
          $('#sqlite-path').value = '';
          $('#sqlite-path').placeholder = '\u672a\u9009\u62e9 \u00b7 \u5c06\u4f7f\u7528\u4e0a\u65b9\u9ed8\u8ba4\u8def\u5f84';
        }
      }
    }
    updateNotes(scene);
  }

  function syncPathCards() {
    $('#card-sqlite').classList.toggle('selected', state.path === 'sqlite');
    $('#card-mysql').classList.toggle('selected', state.path === 'mysql');
  }

  function looksLikeLocalhost(host) {
    const h = host.trim().toLowerCase();
    return h === 'localhost' || h === '127.0.0.1' || h === '::1' || h === '0.0.0.0';
  }

  function primaryAction() {
    if (state.scene === 'welcome') {
      showScene(state.path === 'mysql' ? 'mysql' : 'sqlite');
      return;
    }
    if (state.scene === 'sqlite') {
      state.readyMode = 'sqlite';
      if (state.sqliteMode === 'create') state.sqlitePath = DEFAULT_SQLITE;
      showScene('ready');
      showToast(
        state.sqliteMode === 'existing'
          ? '已保存：使用所选独立库（演示）'
          : '已创建并保存本机独立库（演示）',
      );
      return;
    }
    if (state.scene === 'mysql') {
      const host = $('#host').value.trim();
      if (!host) {
        showToast('请填写诊所电脑的局域网 IP');
        $('#host').focus();
        return;
      }
      if (looksLikeLocalhost(host)) {
        showToast('手机上请勿使用 localhost，请改填局域网 IP');
        $('#connection-feedback').textContent =
          '主机像是本机回环地址，手机无法借此连到 Windows';
        $('#connection-feedback').className = 'bad';
        return;
      }
      state.readyMode = 'mysql';
      state.mysqlSaved = true;
      $('#mysql-edit-badge').textContent = '已保存';
      $('#mysql-edit-badge').className = 'badge success';
      showScene('ready');
      showToast('MySQL 配置已保存（演示）');
    }
  }

  // Events
  $$('.theme-switch .chip').forEach((btn) => {
    btn.addEventListener('click', () => setTheme(btn.dataset.theme));
  });
  $$('.scene-switch .chip').forEach((btn) => {
    btn.addEventListener('click', () => showScene(btn.dataset.scene));
  });

  $$('input[name="path"]').forEach((input) => {
    input.addEventListener('change', () => {
      state.path = input.value;
      syncPathCards();
    });
  });
  $('#card-sqlite').addEventListener('click', () => {
    state.path = 'sqlite';
    $('input[value="sqlite"]').checked = true;
    syncPathCards();
  });
  $('#card-mysql').addEventListener('click', () => {
    state.path = 'mysql';
    $('input[value="mysql"]').checked = true;
    syncPathCards();
  });

  $('#btn-primary').addEventListener('click', primaryAction);
  $('#btn-back').addEventListener('click', () => showScene('welcome'));
  $$('[data-go]').forEach((btn) => {
    btn.addEventListener('click', () => showScene(btn.dataset.go));
  });

  $('#btn-pick-sqlite').addEventListener('click', () => {
    state.sqliteMode = 'existing';
    state.sqlitePath = PICKED_SQLITE;
    $('#sqlite-path').value = PICKED_SQLITE;
    showToast('已模拟选择已有独立库');
    updateFooter('sqlite');
  });

  $('#sqlite-advanced').addEventListener('toggle', (e) => {
    if (!e.target.open && state.sqliteMode === 'existing') {
      // keep existing selection; user can clear by re-picking create flow via reset
    }
  });

  $('#toggle-password').addEventListener('click', () => {
    const input = $('#db-password');
    const show = input.type === 'password';
    input.type = show ? 'text' : 'password';
    $('#toggle-password').setAttribute('aria-pressed', String(show));
  });

  $('#btn-test').addEventListener('click', () => {
    const host = $('#host').value.trim();
    const fb = $('#connection-feedback');
    if (!host) {
      fb.textContent = '请先填写主机地址';
      fb.className = 'bad';
      return;
    }
    if (looksLikeLocalhost(host)) {
      fb.textContent = '检测到 localhost：手机无法连到诊所电脑，请改局域网 IP';
      fb.className = 'bad';
      return;
    }
    fb.textContent = `演示：已探测 ${host}:${$('#port').value || 3306}（未真实连接）`;
    fb.className = 'ok';
    showToast('测试连接为演示回执');
  });

  $('#btn-restart-demo').addEventListener('click', () => {
    showToast('请完整划掉应用后重新打开（演示）');
  });
  $('#btn-structure-check').addEventListener('click', () => {
    showToast('结构检测为演示：只读报告，不改库');
  });
  $('#btn-open-settings').addEventListener('click', () => {
    showToast('正式版将打开 SyncConfigurationPage');
  });

  // Init — support ?scene= and ?theme= for screenshot automation
  const params = new URLSearchParams(location.search);
  const bootTheme = params.get('theme') || 'purplePinkGray';
  const bootScene = params.get('scene') || 'welcome';
  setTheme(bootTheme);
  if (bootScene === 'sqlite' || bootScene === 'mysql' || bootScene === 'ready') {
    if (bootScene === 'mysql' || (bootScene === 'ready' && params.get('mode') === 'mysql')) {
      state.path = 'mysql';
      state.readyMode = params.get('mode') === 'mysql' ? 'mysql' : 'sqlite';
      if (params.get('mode') === 'mysql') {
        $('#host').value = '192.168.1.10';
        state.mysqlSaved = true;
      }
    } else {
      state.path = 'sqlite';
      state.readyMode = 'sqlite';
    }
    syncPathCards();
  }
  showScene(bootScene);
})();
