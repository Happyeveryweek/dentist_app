'use strict';

// 只检查静态资源和纯状态逻辑；不启动浏览器，不代表视觉或 DOM 交互验收。
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const prototype = require('./prototype.js');

let checks = 0;
function check(name, body) {
  body();
  checks++;
  process.stdout.write(`PASS ${name}\n`);
}
check('五个步骤齐全', () => assert.equal(prototype.STEPS.length, 5));
check('示例日期为指定日期', () => assert.equal(prototype.createDraft().date, '2026-11-07'));
check('完整示例通过四项必填检查', () => assert.deepEqual(prototype.validateDraft(prototype.createDraft()), {}));
check('空表单定位四项必填', () => assert.deepEqual(Object.keys(prototype.validateDraft(prototype.createDraft(true))),
  ['chief', 'history', 'diagnosis', 'treatment']));
check('空白字符不能替代主诉', () => assert.ok(prototype.validateDraft({...prototype.createDraft(), chief: '  \n'}).chief));
check('治疗模板替换原方案且不修改输入对象', () => {
  const before = prototype.createDraft();
  const after = prototype.applyTemplate(before, 'treatment', '示例新方案');
  assert.equal(after.treatment, '示例新方案');
  assert.notEqual(before.treatment, after.treatment);
  assert.equal(after.notes, before.notes);
  assert.equal(after.number, before.number);
});
check('医嘱模板追加并保留原文', () => {
  const before = prototype.createDraft();
  const after = prototype.applyTemplate(before, 'notes', '示例新增医嘱');
  assert.equal(after.notes, `${before.notes}\n\n示例新增医嘱`);
  assert.equal(after.treatment, before.treatment);
});
check('空医嘱应用模板不加空段', () => assert.equal(
  prototype.applyTemplate(prototype.createDraft(true), 'notes', '示例医嘱').notes, '示例医嘱'));
check('不接受未知模板类型', () => assert.throws(() => prototype.applyTemplate(prototype.createDraft(), 'unknown', '文本')));
check('选择子类型保留完整类型名', () => assert.deepEqual(prototype.toggleDisease(['高血压'], '高血压', '原发性'), ['高血压 - 原发性']));
check('同组子类型可多选且可单独取消', () => {
  const selected = prototype.toggleDisease(['药物过敏 - 青霉素'], '药物过敏', '头孢类');
  assert.equal(selected.length, 2);
  assert.deepEqual(prototype.toggleDisease(selected, '药物过敏', '青霉素'), ['药物过敏 - 头孢类']);
});
check('取消父类清空其子类型但保留其他组', () => assert.deepEqual(
  prototype.toggleDisease(['高血压 - 原发性', '高血压 - 继发性', '心脏病'], '高血压'), ['心脏病']));
check('选择操作不修改原集合，可放弃临时选择', () => {
  const committed = ['龋齿 - 中龋'];
  const working = [...committed];
  const updated = prototype.toggleDisease(working, '牙周病');
  assert.equal(updated.length, 2);
  assert.deepEqual(committed, ['龋齿 - 中龋']);
});
check('示例牙齿记录标识唯一', () => assert.equal(new Set(prototype.TEETH_RECORDS.map(row => row.id)).size, prototype.TEETH_RECORDS.length));
check('2026 年 11 月日历星期正确', () => {
  const days = prototype.calendarDays('2026-11');
  assert.equal(days[0], '2026-11-01');
  assert.equal(days[6], '2026-11-07');
  assert.equal(days.filter(Boolean).length, 30);
});
check('闰年二月与跨年切月正确', () => {
  assert.equal(prototype.calendarDays('2024-02').filter(Boolean).length, 29);
  assert.equal(prototype.shiftMonth('2026-12', 1), '2027-01');
  assert.equal(prototype.shiftMonth('2026-01', -1), '2025-12');
});
check('文本内容进入 HTML 前转义', () => assert.equal(
  prototype.escapeHTML('<script>"&\''), '&lt;script&gt;&quot;&amp;&#39;'));
check('HTML 入口的本地资源存在', () => {
  const html = fs.readFileSync(path.join(__dirname, 'index.html'), 'utf8');
  for (const match of html.matchAll(/(?:src|href)="([^"]+)"/g)) {
    assert.ok(fs.existsSync(path.resolve(__dirname, match[1])), match[1]);
  }
});
check('本地字体与两枚复用图标存在', () => {
  for (const file of ['../../../android_app/assets/fonts/NotoSansSC-Regular.ttf',
    '../android_ai_assistant_v1/assets/check.svg', '../android_ai_assistant_v1/assets/lock.svg']) {
    assert.ok(fs.existsSync(path.resolve(__dirname, file)), file);
  }
});
check('所有直接调用的图标均可解析', () => {
  const iconSource = fs.readFileSync(path.resolve(__dirname, '../android_patient_statistics_redesign/icons.js'), 'utf8');
  const icons = vm.runInNewContext(`${iconSource}; MATERIAL_ICON_URLS;`);
  const source = fs.readFileSync(path.join(__dirname, 'prototype.js'), 'utf8');
  for (const [, name] of source.matchAll(/icon\('([\w_]+)'\)/g)) {
    assert.ok(icons[name] || ['check', 'lock'].includes(name), name);
  }
});
check('输入模板标识唯一且两类模板都有内容', () => {
  for (const rows of Object.values(prototype.TEMPLATES)) {
    assert.ok(rows.length > 0);
    assert.equal(new Set(rows.map(row => row.id)).size, rows.length);
    assert.ok(rows.every(row => row.title && row.content));
  }
});

// 仅捕获字符串生成结果，不解析或执行浏览器布局、事件交互。
function captureMarkup(search = '') {
  let pages = '', panel = '';
  const screens = {classList: {toggle() {}}, set innerHTML(value) { pages = value; }};
  const app = {
    querySelector(selector) {
      if (selector === '.sheet-layer') return null;
      if (selector === '.app-body') return {style: {}};
      return {focus() {}};
    },
    querySelectorAll() { return []; },
    insertAdjacentHTML(_, value) { panel = value; },
  };
  const document = {
    activeElement: null,
    getElementById() { return screens; },
    querySelectorAll() { return []; },
    querySelector() { return app; },
    addEventListener() {},
  };
  const iconSource = fs.readFileSync(path.resolve(__dirname, '../android_patient_statistics_redesign/icons.js'), 'utf8');
  const source = fs.readFileSync(path.join(__dirname, 'prototype.js'), 'utf8');
  vm.runInNewContext(`${iconSource}\n${source}`, {document, window: {location: {search}}, URLSearchParams});
  return {pages, panel};
}
check('五页初始标记可生成，字段 ID 不重复', () => {
  const {pages} = captureMarkup();
  assert.equal([...pages.matchAll(/class="mobile-app"/g)].length, 5);
  const identifiers = [...pages.matchAll(/\bid="([^"]+)"/g)].map(match => match[1]);
  assert.equal(new Set(identifiers).size, identifiers.length);
  for (const title of prototype.STEPS) assert.ok(pages.includes(title), title);
});
check('各类选择面板初始标记均可生成', () => {
  for (const type of ['treatment', 'notes', 'systemic', 'dental', 'allergy', 'teeth', 'date']) {
    const {panel} = captureMarkup(`?sheet=${type}`);
    assert.ok(panel.includes('role="dialog"'), type);
    assert.ok(panel.includes('class="sheet-footer"'), type);
  }
});
process.stdout.write(`${checks} checks passed. No browser was run.\n`);
