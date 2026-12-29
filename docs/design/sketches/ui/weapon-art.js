'use strict'

// Знаки оружия и второй руки для двух примерок. Градиенты даёт gear-art.js.
document.body.insertAdjacentHTML('afterbegin',`<svg class="defs" aria-hidden="true" width="0" height="0"><defs>
  <g id="shaft"><path d="M0 31V-24" stroke="#ad7745" stroke-width="5" stroke-linecap="round"/><path d="M0 -8V33" stroke="url(#gold)" stroke-width="2"/></g>
  <g id="gem"><path d="M0 -7 5 0 0 7 -5 0Z" fill="url(#stone)" stroke="#ffe2ab"/></g>
  <g id="mace">
    <use href="#shaft"/>
    <g transform="translate(0 -17)">
      <use href="#shield" transform="scale(.67)" fill="url(#iron)" stroke="#ffe4a0" stroke-width="2"/>
      <use href="#ray" fill="url(#gold)" transform="scale(1.9 1.65)"/>
      <use href="#ray" fill="url(#gold)" transform="rotate(90) scale(1.55)"/>
      <use href="#gem"/>
    </g>
  </g>
  <g id="hatchet">
    <use href="#shaft"/>
    <use href="#shield" transform="translate(6 -16) rotate(-90) scale(.71 .84)" fill="url(#iron)" stroke="#ffe4a0" stroke-width="2"/>
    <path d="M-4 14Q6 -8 -9 -35Q19 -14 4 14Z" transform="translate(17 -9) scale(.95 .75)" fill="url(#silver)" stroke="#fff3cd"/>
    <use href="#gem" y="-17"/>
  </g>
  <path id="arrow" d="M-1 27V-16L-7 -14 0 -33 7 -14 1 -16V27Z" fill="url(#silver)" stroke="#fff3cd"/>
  <g id="arch">
    <path d="M-32 8 0 25 32 8" stroke="#fff2d6" fill="none" stroke-width="2"/>
    <path d="M-34 11Q-24 -22 0 -14Q24 -22 34 11Q22 -15 0 -6Q-22 -15 -34 11Z" fill="url(#gold)" stroke="#fbd496"/>
    <use href="#arrow"/><use href="#gem" y="-10"/>
  </g>
  <g id="staff">
    <path d="M0 -8V33" stroke="#ad7745" stroke-width="5" stroke-linecap="round"/>
    <path d="M-3 30 3 13 0 36Z M-15 -28Q-13 -6 0 -8Q14 -9 15 -28L15 -12 3 -2 0 9 -3 -2 -15 -12Z" fill="url(#gold)" stroke="#fbd496"/>
    <g transform="translate(0 -21)"><circle r="11" stroke="#ffdfa1" stroke-width="1.6" fill="#382554"/><ellipse rx="18" ry="5" transform="rotate(-25)" stroke="#ffe29d" stroke-width="1.7" fill="none"/><use href="#gem"/></g>
  </g>
  <g id="wand"><use href="#shaft" transform="scale(.86)"/><use href="#gem" transform="translate(0 -14) scale(2.1)"/><use href="#ray" x="11" y="-23" fill="#fff1ce"/></g>
  <g id="quiver">
    <use href="#arrow" transform="translate(-8 0) scale(.6 .92)"/>
    <use href="#arrow" transform="translate(0 -4) scale(.6 .92)"/>
    <use href="#arrow" transform="translate(8 0) scale(.6 .92)"/>
    <use href="#shield" transform="translate(0 10) scale(.65 .87)" fill="#6c3423" stroke="url(#gold)" stroke-width="4"/><use href="#gem" y="6"/>
  </g>
</defs></svg>`)
