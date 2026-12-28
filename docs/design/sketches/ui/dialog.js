/* BIZ-006. Не закрывать окно, пока не проверены обе границы щелчка. */
function bindGuildBackdrop(layer, panel, identity, dismiss) {
  let start = null;
  let suppress = false;
  const cancel = () => { start = null; };
  const outside = e => {
    const rect = panel.getBoundingClientRect();
    return e.clientX < rect.left || e.clientX >= rect.right ||
      e.clientY < rect.top || e.clientY >= rect.bottom;
  };
  const travelled = e => Math.hypot(e.clientX - start.x, e.clientY - start.y) > 5;
  document.addEventListener('pointerdown', () => { suppress = false; }, true);
  layer.addEventListener('pointerdown', e => {
    const key = identity();
    if (!key || start || e.button !== 0 || !e.isPrimary || !outside(e)) return cancel();
    start = {id:e.pointerId, x:e.clientX, y:e.clientY, key};
    if (e.isTrusted) {
      try { layer.setPointerCapture(e.pointerId); } catch { cancel(); }
    }
  }, true);
  layer.addEventListener('pointermove', e => {
    if (start && (e.pointerId !== start.id || travelled(e) || !outside(e))) cancel();
  }, true);
  for (const event of ['pointercancel','lostpointercapture','wheel','scroll','contextmenu','close']) {
    layer.addEventListener(event, cancel, true);
  }
  window.addEventListener('blur', cancel);
  document.addEventListener('visibilitychange', cancel);
  layer.addEventListener('pointerup', e => {
    const accepted = start && start.key === identity() && e.button === 0 && e.isPrimary &&
      start.id === e.pointerId && outside(e) && !travelled(e);
    cancel();
    if (!accepted) return;
    e.preventDefault();
    suppress = true;
    dismiss();
  }, true);
  document.addEventListener('click', e => {
    if (!suppress || e.detail === 0) return;
    suppress = false;
    e.preventDefault();
    e.stopImmediatePropagation();
  }, true);
  return cancel;
}

function bindGuildDialog(panel, returnFallback) {
  let origin = null;
  const show = panel.showModal.bind(panel);
  const close = panel.querySelector('.gl-close');
  const cancel = bindGuildBackdrop(panel, panel, () => panel.open, () => panel.close());
  panel.showModal = () => {
    if (panel.open) return;
    origin = document.activeElement;
    cancel();
    show();
    (panel.querySelector('[autofocus]') || close).focus({preventScroll: true});
  };
  panel.addEventListener('keydown', e => {
    if (e.key !== 'Tab' || e.ctrlKey || e.altKey || e.metaKey) return;
    const items = [...panel.querySelectorAll('button:enabled,input:enabled,a[href],select:enabled,textarea:enabled,[tabindex]')]
      .filter(el => el.tabIndex >= 0 && el.getClientRects().length);
    const pos = items.indexOf(document.activeElement);
    if (!items.length || (pos >= 0 && (e.shiftKey ? pos > 0 : pos < items.length - 1))) return;
    e.preventDefault();
    items[e.shiftKey ? items.length - 1 : 0].focus();
  });
  panel.addEventListener('close', () => {
    if (panel.open) return;
    const target = origin?.isConnected && !origin.disabled && origin !== document.body && origin.getClientRects().length
      ? origin : returnFallback?.();
    target?.focus({preventScroll:true});
    origin = null;
  });
  close.onclick = () => panel.close();
}
