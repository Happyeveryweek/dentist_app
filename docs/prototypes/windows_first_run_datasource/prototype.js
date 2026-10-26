(function () {
  const html = document.documentElement;
  const toastEl = document.getElementById('toast');
  let chosenPath = 'sqlite';
  let lastMode = 'sqlite';
  let toastTimer;

  function showToast(text) {
    toastEl.textContent = text;
    toastEl.hidden = false;
    clearTimeout(toastTimer);
    toastTimer = setTimeout(() => { toastEl.hidden = true; }, 2200);
  }

  function setTheme(name) {
    html.setAttribute('data-theme', name);
    document.querySelectorAll('.theme-switch .chip').forEach((btn) => {
      btn.classList.toggle('active', btn.dataset.theme === name);
    });
  }

  function setSteps(scene) {
    const map = {
      welcome: { welcome: 'active', config: '', ready: '' },
      sqlite: { welcome: 'done', config: 'active', ready: '' },
      mysql: { welcome: 'done', config: 'active', ready: '' },
      ready: { welcome: 'done', config: 'done', ready: 'active' },
    };
    const state = map[scene] || map.welcome;
    document.querySelectorAll('.step').forEach((el) => {
      el.classList.remove('active', 'done');
      const key = el.dataset.step;
      if (state[key]) el.classList.add(state[key]);
    });
  }

  function showScene(scene) {
    const wizard = document.getElementById('wizard');
    const diag = document.getElementById('scene-diagnostic');
    const isDiag = scene === 'diagnostic';
    wizard.hidden = isDiag;
    diag.hidden = !isDiag;

    if (!isDiag) {
      ['welcome', 'sqlite', 'mysql', 'ready'].forEach((id) => {
        const el = document.getElementById('scene-' + id);
        if (el) el.hidden = id !== scene;
      });
      setSteps(scene);
    }

    document.querySelectorAll('.scene-switch .chip').forEach((btn) => {
      btn.classList.toggle('active', btn.dataset.scene === scene);
    });
  }

  document.querySelectorAll('.theme-switch .chip').forEach((btn) => {
    btn.addEventListener('click', () => setTheme(btn.dataset.theme));
  });

  document.querySelectorAll('.scene-switch .chip').forEach((btn) => {
    btn.addEventListener('click', () => showScene(btn.dataset.scene));
  });

  document.querySelectorAll('input[name="path"]').forEach((input) => {
    input.addEventListener('change', () => {
      chosenPath = input.value;
      document.getElementById('card-sqlite').classList.toggle('selected', chosenPath === 'sqlite');
      document.getElementById('card-mysql').classList.toggle('selected', chosenPath === 'mysql');
    });
  });

  document.getElementById('btn-continue-path').addEventListener('click', () => {
    showScene(chosenPath === 'mysql' ? 'mysql' : 'sqlite');
  });

  document.querySelectorAll('[data-go]').forEach((btn) => {
    btn.addEventListener('click', () => showScene(btn.dataset.go));
  });

  document.getElementById('btn-pick-sqlite').addEventListener('click', () => {
    const demo = 'D:\\ClinicData\\existing_clinic.sqlite';
    document.getElementById('sqlite-path').value = demo;
    document.getElementById('sqlite-default-name').textContent = 'existing_clinic.sqlite';
    document.getElementById('sqlite-default-path').textContent = demo;
    document.querySelector('#sqlite-form .badge').textContent = '已有文件';
    document.querySelector('#sqlite-form .badge').className = 'badge info';
    showToast('已选择现有独立库（演示）');
  });

  document.getElementById('btn-save-sqlite').addEventListener('click', () => {
    lastMode = 'sqlite';
    const path = document.getElementById('sqlite-path').value;
    const name = path.split(/[/\\]/).pop();
    document.getElementById('ready-title').textContent = '本机独立 SQLite 已就绪';
    document.getElementById('ready-desc').textContent = '下次启动将直接使用该文件，无需再次配置。';
    document.getElementById('ready-meta').innerHTML =
      '<div><strong>模式</strong> · 本机独立 SQLite</div>' +
      '<div><strong>文件</strong> · <span class="mono">' + name + '</span></div>' +
      '<div><strong>路径</strong> · <span class="mono">' + path + '</span></div>';
    showScene('ready');
    showToast('配置已保存（演示）');
  });

  document.getElementById('toggle-password').addEventListener('click', () => {
    const input = document.getElementById('db-password');
    const btn = document.getElementById('toggle-password');
    const show = input.type === 'password';
    input.type = show ? 'text' : 'password';
    btn.setAttribute('aria-pressed', String(show));
    btn.setAttribute('aria-label', show ? '隐藏密码' : '显示密码');
  });

  document.getElementById('btn-test').addEventListener('click', () => {
    const feedback = document.getElementById('connection-feedback');
    feedback.textContent = '正在测试…';
    feedback.className = '';
    setTimeout(() => {
      const host = document.getElementById('host').value.trim();
      const port = document.getElementById('port').value.trim();
      const db = document.getElementById('database').value.trim();
      if (!host || !port || !db) {
        feedback.textContent = '请先填写主机、端口与数据库名';
        feedback.className = 'bad';
        return;
      }
      feedback.textContent = '连接成功（演示）· ' + host + ':' + port + '/' + db;
      feedback.className = 'ok';
      showToast('测试连接成功（演示）');
    }, 500);
  });

  document.getElementById('btn-save-mysql').addEventListener('click', () => {
    const host = document.getElementById('host').value.trim();
    const port = document.getElementById('port').value.trim();
    const db = document.getElementById('database').value.trim();
    const user = document.getElementById('db-user').value.trim();
    if (!host || !port || !db || !user) {
      showToast('请完整填写主库连接信息');
      return;
    }
    lastMode = 'mysql';
    document.getElementById('mysql-edit-badge').textContent = '已保存';
    document.getElementById('mysql-edit-badge').className = 'badge success';
    document.getElementById('ready-title').textContent = 'MySQL 主库配置已保存';
    document.getElementById('ready-desc').textContent = '重启后将连接主库，并维护本机专属副本。';
    document.getElementById('ready-meta').innerHTML =
      '<div><strong>模式</strong> · MySQL 主库</div>' +
      '<div><strong>连接</strong> · <span class="mono">' + host + ':' + port + '/' + db + '</span></div>' +
      '<div><strong>账号</strong> · <span class="mono">' + user + '</span></div>';
    showScene('ready');
    showToast('配置已保存（演示）');
  });

  document.getElementById('btn-restart-demo').addEventListener('click', () => {
    showToast(lastMode === 'mysql' ? '请完整关闭后重启以连接主库（演示）' : '请完整关闭后重启以使用独立库（演示）');
  });

  document.getElementById('btn-structure-check').addEventListener('click', () => {
    showToast('将打开数据源选择并执行结构检测（演示）');
  });
  document.getElementById('btn-open-settings').addEventListener('click', () => {
    showToast('将打开正式数据源配置页（演示）');
  });

  // Keyboard: Esc clears toast
  document.addEventListener('keydown', (e) => {
    if (e.key === 'Escape') toastEl.hidden = true;
  });

  const boot = (location.hash || '').replace(/^#/, '') || 'welcome';
  const allowed = ['welcome','sqlite','mysql','ready','diagnostic'];
  showScene(allowed.includes(boot) ? boot : 'welcome');
})();
