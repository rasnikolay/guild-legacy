'use strict'
// Перемещаем камеру, а не модель двора. Кнопки привязаны к точкам самой иллюстрации.
function createInterior(onLeave) {
  const $ = s => document.querySelector(s)
  const town = $('#town'), room = $('#furnace'), stage = $('#roomStage'), canvas = $('#roomCanvas')
  const land = $('#land'), stocks = $('#stocks'), income = $('#income')
  const service = $('#serviceSpot'), work = $('#workSpot')
  const desk = $('#roomDesk'), toggle = $('#panelToggle')
  const rooms = {
    forge:    {center:.445, point:['Кузнец', .528, .713, .235], project:['Верстак', .332, .655, .16]},
    sawmill:  {center:.644, point:['Станок', .48, .625, .23], project:['Чертёж', .81, .815, .13]},
    mine:     {center:.588, point:['Горнячка', .715, .735, .44]},
    market:   {center:.50, point:['Торговка', .54, .745, .48]},
    workshop: {center:.53, point:['Макет', .405, .728, .34]}
  }
  const motion = matchMedia('(prefers-reduced-motion: reduce)')
  const clamp = (x, min, max) => Math.min(max, Math.max(min, x))
  let source, art, moving = false, lastClick, lastEntry
  let zoom = 1, cx = .5, cy = .5, adjusted = false
  const touches = new Map()

  function inFrame(spot) {
    const r = spot.getBoundingClientRect(), box = stage.getBoundingClientRect()
    const lens = $('#lens').getBoundingClientRect()
    return r.left >= box.left+4 && r.right <= box.right-4 && r.bottom <= box.bottom-4 &&
      r.top >= $('.roomTop').getBoundingClientRect().bottom+4 &&
      (r.bottom < lens.top-4 || r.left > lens.right+4)
  }
  function paint() {
    if (room.hidden) return
    const w = stage.clientWidth, h = stage.clientHeight
    if (!w || !h) return
    const ratio = art.naturalWidth / art.naturalHeight || 16/9
    const width = Math.max(w, h*ratio) * zoom, height = width/ratio
    cx = clamp(adjusted ? cx : rooms[room.dataset.site].center, w/(2*width), 1-w/(2*width))
    cy = clamp(adjusted ? cy : .5, h/(2*height), 1-h/(2*height))
    canvas.style.width = width + 'px'
    canvas.style.height = height + 'px'
    canvas.style.transform = `translate(${w/2-cx*width}px,${h/2-cy*height}px)`
    $('#outLens').setAttribute('aria-disabled', zoom <= 1)
    $('#inLens').setAttribute('aria-disabled', zoom >= 2.5)
    const target = document.activeElement
    if ((target === service || target === work) && !inFrame(target)) stage.focus({preventScroll:true})
  }
  function reset() { zoom = 1; adjusted = false; paint() }
  function move(dx, dy) {
    adjusted = true
    cx += dx/canvas.offsetWidth
    cy += dy/canvas.offsetHeight
    paint()
  }
  function scale(by, at) {
    const next = clamp(zoom*by, 1, 2.5)
    if (next === zoom) return
    adjusted = true
    if (at) {
      const r = stage.getBoundingClientRect()
      cx += (at.clientX-r.left-r.width/2) / canvas.offsetWidth * (1-zoom/next)
      cy += (at.clientY-r.top-r.height/2) / canvas.offsetHeight * (1-zoom/next)
    }
    zoom = next
    paint()
  }
  $('#centerLens').onclick = reset
  $('#inLens').onclick = () => scale(1.25)
  $('#outLens').onclick = () => scale(.8)
  function panel(show) {
    desk.hidden = !show
    room.classList.toggle('viewOnly',!show)
    toggle.setAttribute('aria-expanded',show)
    toggle.setAttribute('aria-label',show ? 'Осмотреть помещение без панели' : 'Показать панель здания')
    toggle.querySelector('span').textContent = show ? 'Осмотреть' : 'Показать панель'
    service.setAttribute('aria-pressed',show && !$('#serviceBody').hidden)
    work.setAttribute('aria-pressed',show && !$('#inside').hidden)
    paint()
  }
  toggle.onclick = () => panel(desk.hidden)
  const resize = new ResizeObserver(paint)
  for (const control of [stage,service,work]) resize.observe(control)
  window.addEventListener('resize',paint)
  stage.onwheel = e => {
    if (!e.deltaY) return
    e.preventDefault()
    scale(Math.exp(-e.deltaY * (e.deltaMode ? .06 : .0025)),e)
  }
  stage.onkeydown = e => {
    if (e.altKey || e.ctrlKey || e.metaKey) return
    // У окна уже мог измениться размер, а ResizeObserver ещё не вызван.
    if (e.target.matches('.fixture') && !inFrame(e.target)) {
      paint()
      if (e.key === 'Enter' || e.key === ' ') e.preventDefault()
      return
    }
    const step = e.shiftKey ? 100 : 44
    const spot = e.target.closest('.fixture')?.getBoundingClientRect()
    const anchor = spot && {clientX:spot.left+spot.width/2,clientY:spot.top}
    switch (e.code) {
      case 'KeyA': case 'ArrowLeft': move(-step,0); break
      case 'KeyD': case 'ArrowRight': move(step,0); break
      case 'KeyW': case 'ArrowUp': move(0,-step); break
      case 'KeyS': case 'ArrowDown': move(0,step); break
      case 'Equal': case 'NumpadAdd': scale(1.25,anchor); break
      case 'Minus': case 'NumpadSubtract': scale(.8,anchor); break
      case 'Home': reset(); break
      default: return
    }
    e.preventDefault()
  }
  stage.onpointerdown = e => {
    if (e.button || e.target.closest('#lens')) return
    touches.set(e.pointerId, e)
    // У кнопки оставляем обычный щелчок. При перетаскивании его отменит общая проверка жеста.
    if (!e.target.closest('button')) stage.setPointerCapture(e.pointerId)
  }
  const gap = (a,b) => Math.hypot(a.clientX-b.clientX,a.clientY-b.clientY)
  window.addEventListener('pointermove', e => {
    const before = touches.get(e.pointerId)
    if (!before) return
    touches.set(e.pointerId,e)
    const other = [...touches.values()].find(x => x !== e)
    if (!other) move(before.clientX-e.clientX, before.clientY-e.clientY)
    else if (gap(before,other)) scale(gap(e,other)/gap(before,other), other)
  })
  for (const event of ['pointerup','pointercancel','lostpointercapture']) {
    window.addEventListener(event,e=>touches.delete(e.pointerId))
  }
  window.addEventListener('blur',()=>touches.clear())
  for (const spot of [service,work]) spot.onfocus = () => {
    if (!spot.matches(':focus-visible')) return
    if (!inFrame(spot)) {
      adjusted = true
      cx = spot.offsetLeft/canvas.offsetWidth
      cy = spot.offsetTop/canvas.offsetHeight
      paint()
    }
  }

  function locate(button, point) {
    if (!point) return
    const [label,x,y,hit] = point
    button.querySelector('span').textContent = label
    button.dataset.title = label
    button.style.setProperty('--reach',hit)
    button.style.left = 100*x + '%'
    button.style.top = 100*y + '%'
  }
  function choose(id) {
    art = canvas.querySelector(`[data-room="${id}"]`)
    for (const image of canvas.querySelectorAll('img')) image.hidden = image !== art
    locate(service,rooms[id].point)
    locate(work,rooms[id].project)
    art.onload = paint
  }

  // Одна смена плана в обе стороны. Во время неё обе сцены исключены из ввода.
  async function travel(entering) {
    moving = true
    lastEntry = lastClick?.detail ? lastClick : null
    lastClick = null
    touches.clear()
    town.inert = room.inert = true
    if (!motion.matches) {
      const door = $(`.pin[data-site="${room.dataset.site}"] .foot`).getBoundingClientRect()
      const picture = land.getBoundingClientRect(), map = $('#map').getBoundingClientRect()
      const x = door.left + door.width/2, y = door.top + door.height*.56
      const dx = (map.left + map.width/2 - x) * .5, dy = (map.top + map.height/2 - y) * .5
      const timing = {duration:480, easing:'ease-in-out', direction:entering ? 'normal' : 'reverse',fill:'both'}
      const origin = `${x-picture.left}px ${y-picture.top}px`
      const tracks = [
        land.animate([
          {transformOrigin:origin,transform:'translate(-50%,-50%) scale(1)'},
          {transformOrigin:origin,transform:`translate(calc(-50% + ${dx}px),calc(-50% + ${dy}px)) scale(2.15)`}
        ], timing),
        ...[...town.querySelectorAll('#plots,#works,#sparks,#toast,header,footer,.project,#path')].map(el =>
          el.animate([{opacity:1},{opacity:0,offset:.32},{opacity:0}],timing)),
        room.animate([{opacity:0},{opacity:0,offset:.29},{opacity:1}],timing)
      ]
      // В фоновой вкладке кадры могут быть приостановлены. Не оставляем оба экрана заблокированными.
      let timeout
      await Promise.race([
        Promise.all(tracks.map(a=>a.finished.catch(()=>{}))),
        new Promise(resolve=>{timeout = setTimeout(resolve, timing.duration+65)})
      ])
      clearTimeout(timeout)
      for (const a of tracks) a.cancel()
    }
    moving = false
    if (!entering) {
      room.hidden = true
      $('header').append(stocks)
      document.body.classList.remove('indoors')
      onLeave()
    }
    const scene = entering ? room : town
    scene.inert = false
    const target = entering ? $('#backYard') : source.getClientRects().length && !source.disabled ?
      source : $('.pin[aria-pressed=true]')
    target.focus({preventScroll:true})
  }
  function enter(id, from, render) {
    if (moving || !room.hidden || income.open) return
    source = from
    room.dataset.site = id
    room.hidden = false
    document.body.classList.add('indoors')
    $('.roomTop').append(stocks)
    choose(id)
    render()
    reset()
    travel(true)
  }
  function leave() {
    if (moving || room.hidden || income.open) return
    travel(false)
  }
  $('#backYard').onclick = leave
  // При отключённом движении второй щелчок может уже попасть на следующую сцену.
  const repeated = e => lastEntry && e.timeStamp - lastEntry.timeStamp < 450 && gap(lastEntry,e) <= 5
  document.addEventListener('pointerdown', e => {
    if (!moving && !repeated(e)) return
    // Не отдаём фокус новой кнопке даже на нажатии, до события click.
    e.stopImmediatePropagation()
    e.preventDefault()
  },true)
  document.addEventListener('click', e => {
    if (moving || e.detail && repeated(e)) {
      e.stopImmediatePropagation()
      e.preventDefault()
      return
    }
    if (e.detail || !lastClick) {
      lastClick = e
      setTimeout(() => { if (lastClick === e) lastClick = null }, 0)
    }
  },true)
  return {enter, leave, panel, get open(){return !room.hidden}}
}
