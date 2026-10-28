const frames = [document.getElementById('bottom-frame'), document.getElementById('dialog-frame')];
document.querySelectorAll('[data-scene]').forEach(button => {
  button.addEventListener('click', () => {
    document.querySelectorAll('[data-scene]').forEach(item => {
      const selected = item === button;
      item.classList.toggle('active', selected);
      item.setAttribute('aria-pressed', String(selected));
    });
    frames.forEach((frame, index) => {
      const params = new URLSearchParams({screen: button.dataset.scene, capture: ''});
      if (index === 1) params.set('layout', 'dialog');
      frame.src = 'index.html?' + params;
    });
  });
});
document.getElementById('size').addEventListener('change', event => {
  document.body.classList.toggle('compact', event.target.value === 'compact');
});
