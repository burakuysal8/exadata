// Salt okunur kilit: seçme, kopyalama, sağ tık, sürükleme, kaydetme ve yazdırma kapalı.
// Yazı alanları (input, textarea) ve sayfanın kendi "Kopyala" düğmeleri çalışmaya devam eder.
(() => {
  const css = document.createElement('style');
  css.textContent = `
html,body,body *{-webkit-user-select:none;user-select:none;-webkit-touch-callout:none}
input,textarea{-webkit-user-select:text!important;user-select:text!important}
img,svg{-webkit-user-drag:none}
@media print{html,body{background:#fff!important}body>*{display:none!important}
body::before{content:"Bu sayfa yazdırılamaz.";display:block;padding:40px;font:18px sans-serif;color:#000}}`;
  document.head.appendChild(css);
  const alan = e => { const t = e.composedPath()[0]; return t && t.matches && t.matches('input,textarea'); };
  const dur = e => { e.preventDefault(); e.stopImmediatePropagation(); };
  for (const o of ['copy', 'cut', 'contextmenu', 'dragstart']) addEventListener(o, dur, true);
  addEventListener('selectstart', e => { if (!alan(e)) dur(e); }, true);
  addEventListener('keydown', e => {
    const k = (e.key || '').toLowerCase(), c = e.ctrlKey || e.metaKey;
    if (k === 'f12' || (c && ['s', 'p', 'u'].includes(k)) || (c && (e.shiftKey || e.altKey) && ['i', 'j', 'c', 'u'].includes(k))
      || (c && ['a', 'c', 'x'].includes(k) && !alan(e))) dur(e);
  }, true);
})();
