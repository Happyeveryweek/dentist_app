'use strict';
const pets = [
  {id:'tooth', name:'牙宝', english:'PEARL', copy:'珍珠白牙冠，薄荷围巾。诊所的小小门面。', palette:'珍珠白 / 薄荷绿'},
  {id:'dragon', name:'小龙', english:'JADE', copy:'奶油色龙角，青玉色小尾巴。精神又温和。', palette:'青玉绿 / 奶油白'},
  {id:'snake', name:'小蛇', english:'MINT', copy:'小小盘尾，圆圆脸。安静陪你梳理每条记录。', palette:'浅薄荷 / 玉石绿'},
  {id:'dog', name:'小狗', english:'TOFFEE', copy:'焦糖垂耳，奶油小爪。随叫随到的小伙伴。', palette:'焦糖棕 / 奶油黄'},
  {id:'sheep', name:'小羊', english:'CLOUD', copy:'云朵卷毛，可可小蹄。给忙碌添一点松弛。', palette:'奶油白 / 燕麦米'}
];
const root = document.documentElement;
let selected = pets[0].id;
const image = (pet, size, alt = pet.name) => `<img src="assets/${pet.id}.png" width="${size}" height="${size}" alt="${alt}">`;
const sizeExamples = pet => [48,64,96].map(size => `<div class="size-item">${image(pet,size)}<span>${size} × ${size}</span></div>`).join('');

document.querySelector('#gallery').innerHTML = pets.map(pet => `<article class="pet-card" id="${pet.id}"><span class="selected-tag" hidden>已选择</span><button class="pet-select" data-select="${pet.id}" aria-pressed="false" type="button"><div class="pet-stage">${image(pet,168)}</div><h3>${pet.name}</h3><span class="english">${pet.english}</span><p class="description">${pet.copy}</p></button><div class="card-bottom"><span>${pet.palette}</span><button type="button" data-detail="${pet.id}" aria-label="放大查看${pet.name}">放大查看 ↗</button></div></article>`).join('');
document.querySelector('#mobile-picker').innerHTML = pets.map(pet => `<button type="button" data-select="${pet.id}" aria-pressed="false">${image(pet,64)}<span>${pet.name}</span></button>`).join('');

function selectPet(id) {
  const pet = pets.find(item => item.id === id);
  if (!pet) return;
  selected = id;
  document.querySelectorAll('[data-select]').forEach(button => button.setAttribute('aria-pressed',String(button.dataset.select === id)));
  document.querySelectorAll('.pet-card').forEach(card => {
    card.classList.toggle('selected',card.id === id);
    card.querySelector('.selected-tag').hidden = card.id !== id;
  });
  document.querySelector('#selected-name').textContent = pet.name;
  document.querySelector('#welcome-name').textContent = `你好，我是${pet.name}。`;
  for (const target of ['welcome-img','fab-img']) {
    const img = document.getElementById(target);
    img.src = `assets/${id}.png`;
    img.alt = `${pet.name}${target === 'fab-img' ? '悬浮入口' : '欢迎形象'}`;
  }
  document.querySelector('#sizes').innerHTML = sizeExamples(pet);
}
document.addEventListener('click',event => {
  const button = event.target.closest('button');
  if (!button) return;
  if (button.dataset.select) selectPet(button.dataset.select);
  if (button.dataset.detail) {
    const pet = pets.find(item => item.id === button.dataset.detail);
    selectPet(pet.id);
    document.querySelector('#detail-img').src = `assets/${pet.id}.png`;
    document.querySelector('#detail-img').alt = `${pet.name}大图`;
    document.querySelector('#detail-title').textContent = pet.name;
    document.querySelector('#detail-copy').textContent = pet.copy;
    document.querySelector('#detail-sizes').innerHTML = sizeExamples(pet);
    document.querySelector('#detail').showModal();
  }
});
document.querySelector('#theme').addEventListener('click',event => {
  const light = root.dataset.theme !== 'light';
  root.dataset.theme = light ? 'light' : 'dark';
  event.currentTarget.textContent = light ? '切换深色背景' : '切换浅色背景';
  event.currentTarget.setAttribute('aria-pressed',String(light));
});
const motionButton = document.querySelector('#motion');
function setMotion(on) {
  root.dataset.motion = on ? 'on' : 'off';
  motionButton.setAttribute('aria-pressed',String(on));
  motionButton.textContent = `轻动效：${on ? '开' : '关'}`;
}
setMotion(!matchMedia('(prefers-reduced-motion: reduce)').matches);
motionButton.addEventListener('click',() => setMotion(root.dataset.motion !== 'on'));
document.querySelector('#close-detail').addEventListener('click',() => document.querySelector('#detail').close());
document.querySelector('#detail').addEventListener('click',event => {
  if (event.target !== event.currentTarget) return;
  const box = event.currentTarget.getBoundingClientRect();
  if (event.clientX < box.left || event.clientX > box.right || event.clientY < box.top || event.clientY > box.bottom) event.currentTarget.close();
});
const initial = location.hash.slice(1);
selectPet(pets.some(pet => pet.id === initial) ? initial : selected);
