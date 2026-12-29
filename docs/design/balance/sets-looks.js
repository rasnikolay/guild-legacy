'use strict'

// Сравнение оформления. В обычной примерке управление и палитра не меняются.
;(() => {
  const типографика = /^#type([1-3])$/.exec(location.hash)
  const match = типографика || /^#looks([1-5])$/.exec(location.hash)
  if (!match) return
  if (!типографика) delete document.body.dataset.type
  const имена = типографика ? ['Классика','Без засечек','Таблица'] : ['Золото', 'Пергамент', 'Сталь', 'Знамя', 'Панель']
  const переключатель = document.createElement('div')
  переключатель.id = 'looks'
  переключатель.setAttribute('role','group')
  переключатель.setAttribute('aria-label','Оформление карточки')
  переключатель.innerHTML = имена.map((v,i)=>'<button data-look="'+(i+1)+'"><b>'+(i+1)+'</b>'+v+'</button>').join('')
  document.body.prepend(переключатель)
  const карточка = document.getElementById('gearTip')
  const тело = document.getElementById('tipBody')
  const источник = () => document.querySelector('[aria-controls="gearTip"][aria-expanded="true"]')
  let последний = 'part4'
  new MutationObserver(() => {
    последний = источник()?.id || последний
  }).observe(тело,{childList:true})
  function колонка() {
    const элемент = источник()
    const место = innerWidth>940 ? '.collection' : элемент?.closest('.hero') ? '.inspect' : '.hero'
    const a = document.querySelector(место).getBoundingClientRect()
    for (const [k,v] of Object.entries({x:a.left,y:a.top,w:a.width,h:a.height})) {
      карточка.style.setProperty('--dock-'+k,v+'px')
    }
  }
  window.addEventListener('resize', колонка)
  window.addEventListener('scroll', колонка, true)
  new MutationObserver(колонка).observe(карточка, {attributes:true,attributeFilter:['class','hidden']})
  function выбрать(n) {
    document.body.dataset.skin = типографика ? 1 : n
    if (типографика) document.body.dataset.type=n
    for (const b of переключатель.children) b.setAttribute('aria-pressed',String(+b.dataset.look===n))
    if (карточка.hidden) {
      const к = document.getElementById(последний) || document.querySelector('[data-part], [data-weapon]') || document.querySelector('[data-slot]')
      if (к) { к.blur(); к.focus({preventScroll:true}); if (карточка.hidden) к.dispatchEvent(new Event('focus')) }
    }
    if (!карточка.hidden && !карточка.classList.contains('pinned')) тело.click()
    карточка.scrollTop=0
    window.dispatchEvent(new Event('resize'))
  }
  переключатель.addEventListener('pointerdown', e => e.preventDefault())
  переключатель.addEventListener('click', e => {
    e.stopPropagation()
    const кнопка=e.target.closest('button')
    if (кнопка) выбрать(+кнопка.dataset.look)
  })
  document.addEventListener('keydown', e => {
    if (e.altKey||e.shiftKey||e.ctrlKey||e.metaKey||!/^[1-5]$/.test(e.key)) return
    e.preventDefault()
    if (+e.key<=имена.length) выбрать(+e.key)
  })
  выбрать(Number(match[1]))
})()
