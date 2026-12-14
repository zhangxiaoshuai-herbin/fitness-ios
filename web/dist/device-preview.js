'use strict';

// The preview chrome is separate from app navigation and camera coordinates.
(() => {
  const root = document.documentElement;
  const desktop = matchMedia('(min-width: 460px) and (min-height: 480px) and (hover: hover) and (pointer: fine)');
  const visual = window.visualViewport;

  function layout() {
    root.toggleAttribute('data-device-preview', desktop.matches);
    if (desktop.matches) {
      const tokens = getComputedStyle(root);
      const width = parseFloat(tokens.getPropertyValue('--phone-width'));
      const height = parseFloat(tokens.getPropertyValue('--phone-height'));
      const scale = Math.min(1, (window.innerWidth - 36) / width, (window.innerHeight - 76) / height);
      root.style.setProperty('--preview-scale', String(scale));
      document.querySelector('#preview-zoom').textContent = ' · ' + Math.round(scale * 100) + '%';
    }
    const editing = document.activeElement?.matches('input, textarea, [contenteditable="true"]');
    const gap = !desktop.matches && editing && visual && Math.abs(visual.scale - 1) < .01
      ? Math.max(0, window.innerHeight - visual.height - visual.offsetTop) : 0;
    root.style.setProperty('--keyboard-gap', gap + 'px');
  }
  window.addEventListener('resize', layout);
  desktop.addEventListener('change', layout);
  visual?.addEventListener('resize', layout);
  visual?.addEventListener('scroll', layout);
  document.addEventListener('focusin', layout);
  document.addEventListener('focusout', () => requestAnimationFrame(layout));
  layout();
})();
