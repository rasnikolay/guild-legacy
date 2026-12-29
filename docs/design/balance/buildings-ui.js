'use strict'
;(() => {
  const $ = selector => document.querySelector(selector)
  const icon = id => `<svg aria-hidden="true"><use href="#${id}"/></svg>`
  const names = {gold:'Золото', metal:'Металл', wood:'Брёвна'}
  const keys = Object.keys(names)
  const roman = ['I','II','III','IV','V','VI','VII','VIII','IX','X']
  const chapter = n => roman[Math.min(roman.length - 1, Math.floor(n / 40))]
  const duration = s => [s >= 60 && Math.floor(s / 60) + ' мин', s % 60 && (s % 60) + ' с'].filter(Boolean).join(' ')
  const sites = ['forge','sawmill','mine','market','workshop']
  const titles = {market:'Ряды'}
  const cases = [
    {label:'Начало', n:0, site:'sawmill'},
    {label:'Глава V', n:160},
    {label:'Глава X', n:360},
    {label:'После покупки', n:160, mode:'покупка', info:'За снаряжение отдали 96 золота и 21 металл.'},
    {label:'Без запаса', n:160, mode:'ноль', info:'Даже с пустым складом двор приносит доход.'}
  ]
  const params = new URLSearchParams(location.search)
  const light = params.get('light') === '1'
  $('#land').append($(light ? '#dayScene' : '#duskScene').content.cloneNode(true))
  if (!light) {
    $('#town').classList.add('dusk')
    const south = $('#finished').cloneNode()
    south.id = 'mills'
    $('#land').append(south)
  }
  let construction = params.get('view') === 'build'
  let current, snapshot, plan, timer, tipOwner, tipTimer, pendingTip
  const now = () => Math.floor(performance.now()) + current.offset
  const active = id => id === snapshot.стройка?.id
  const built = p => p.id === 'forge' || p.уровень > 0
  const restoring = p => p.id === 'mine' && !built(p)
  const missingUpgrade = () => !snapshot.кузница.редкость && Smithing.развитие(snapshot.n, 1).доступно
  const siteButton = id => $(`button[data-site="${id}"]`)
  const sources = k => snapshot.источники.filter(x => x[k])
  const income = $('#income')
  const forgeArt = $('#place').getAttribute('src')
  const scene = createInterior(() => { hideTip(); tab(false); tick() })
  bindGuildDialog(income, () => $('#supply'))

  // Та же кузница и тот же склад. Проверяем условия заказа без выдачи вещи и оплаты.
  function showForge() {
    const level = snapshot.уровни.forge
    const grade = current.grade
    const sword = {слот:0, качество:grade, заточка:0}
    const quote = Smithing.расчёт(sword, 'редкость', snapshot.n, level)
    const required = Smithing.доступКачества(sword.слот, quote.после.качество)
    const future = active('forge') ? 'Идут работы' : plan.причина === 'глава' ?
      'С главы ' + chapter(plan.нужен) : 'Нужна стройка'
    $('#services').innerHTML = ['Заточка','Редкость','Зачарование'].map((name, i) => {
      const available = level >= i
      const hint = available ? 'Доступно' : i === level + 1 ? future : missingUpgrade() ? 'После редкости' : 'С главы X'
      return `<span>${name}<small class="${available ? 'gain' : ''}">${icon(available ? 'check' : 'lock')}${hint}</small></span>`
    }).join('')
    for (const button of $('#goods').children) button.setAttribute('aria-pressed', Number(button.dataset.grade) === grade)
    const color = i => `<b style="color:${Smithing.цветаТекста[i]}">${Smithing.цвета[i]}</b>`
    const text = `${color(grade)} → ${color(quote.после.качество)} · ${quote.сек} с
      <p>Удар ${Smithing.сила(sword)} → ${Smithing.сила(quote.после)} · Цвет в добыче с ${Smithing.метка(required)}</p>`
    if ($('#estimate').dataset.grade !== String(grade)) {
      $('#estimate').dataset.grade = grade
      $('#estimate').innerHTML = text
    }
    let enough = true
    $('#materials').innerHTML = quote.цена.map((cost,i) => {
      const k = ['gold','metal'][i]
      const have = snapshot.запасы[k]
      const lack = cost > have
      if (lack) enough = false
      return `<div>${icon(k)} ${names[k]} · ${cost}
        <small>В запасе ${have}</small>
        <span class="${lack ? 'lack' : 'gain'}">${lack ? 'Не хватает ' + (cost - have) : 'Хватает'}</span></div>`
    }).join('')
    $('#verdict').className = quote.доступно && enough ? 'gain' : 'lack'
    $('#verdict').textContent = !level ? active('forge') ? 'Повышение редкости откроется после завершения стройки.' :
      'Сначала улучшите кузницу для повышения редкости.' :
      !quote.доступно ? 'Нужный цвет ещё не доступен для оружия.' :
      enough ? 'Можно повысить редкость. Запасов хватает.' : 'Редкость открыта. Нужно накопить материалы.'
  }
  const builtIncome = () => snapshot.источники.filter(x => x.имя === plan.имя || x.имя === plan.пристройка)
  const rate = x => keys.filter(k => x[k]).map(k => `${icon(k)} +${x[k]}/мин`).join(' · ')
  const isForge = () => plan.id === 'forge'
  const developing = () => scene.open && !$('#inside').hidden
  const hasRoom = () => plan.причина !== 'готово'
  function showInterior() {
    $('#forgeTitle').textContent = plan.имя
    const spot = $('#workSpot')
    if (!hasRoom() && spot === document.activeElement) {
      const target = $('#roomDesk').hidden ? $('#panelToggle') : $('#develop')
      target.focus({preventScroll:true})
    }
    spot.hidden = !hasRoom()
    spot.classList.toggle('improving',active(plan.id))
    if (hasRoom()) {
      spot.querySelector('span').textContent = active(plan.id) ? 'Стройка · ' + snapshot.стройка.осталось + ' с' : spot.dataset.title
      spot.setAttribute('aria-label',spot.textContent + ' · Развитие')
    }
    $('#smithOrder').hidden = !isForge()
    $('#services').hidden = !isForge()
    $('#production').hidden = isForge()
    if (isForge()) showForge()
    else {
      const progress = !hasRoom() ? 'Всё доступное построено.' :
        active(plan.id) ? plan.пристройка + ' · ещё ' + snapshot.стройка.осталось + ' с' :
        plan.пристройка + (plan.причина === 'глава' ? ' · с главы ' + chapter(plan.нужен) : ' · в разделе «Развитие»')
      $('#production').innerHTML = `<h3>${({mine:'Добыча металла',sawmill:'Заготовка брёвен',market:'Торговля',workshop:'Работа мастеров'})[plan.id]}</h3>` +
        builtIncome().map(x=>`<div class="split">${x.имя}<strong class="gain">${rate(x)}</strong></div>`).join('') +
        `<p>${progress}</p>`
    }
  }

  // Один проект и одна кнопка оплаты для двух входов. При выходе возвращаем их во двор.
  function tab(develop) {
    const into = develop ? $('#inside') : $('.project')
    if ($('#about').parentElement !== into) {
      into.append($('#about'), $('#bill'))
      if (!develop) into.append($('#outing'))
    }
    $('#inside').hidden = !develop
    $('#serviceBody').hidden = develop
    $('#develop').setAttribute('aria-pressed',develop)
    $('#service').setAttribute('aria-pressed',!develop)
    $('#bill').hidden = !construction && !develop
    scene.panel(true)
    $('#roomDesk').scrollTop = 0
  }
  function enter(from) {
    if (!built(plan) || scene.open) return
    hideTip()
    tick()
    tab(false)
    scene.enter(plan.id,from,showInterior)
  }
  function view(build) {
    construction = build
    $('#outside').setAttribute('aria-pressed',!build)
    $('#construct').setAttribute('aria-pressed',build)
    $('#town').dataset.view = build ? 'build' : 'yard'
    tick()
  }
  $('#outside').onclick = () => view(false)
  $('#construct').onclick = () => view(true)
  $('#enter').onclick = e => enter(e.currentTarget)
  $('#visit').onclick = e => {
    if (built(plan)) return enter(e.currentTarget)
    view(true)
    siteButton(plan.id).focus({preventScroll:true})
  }
  $('#service').onclick = () => tab(false)
  $('#develop').onclick = () => tab(true)
  for (const id of ['service','work']) $('#'+id+'Spot').onclick = () => {
    const develop = id === 'work'
    tab(develop)
    const target = develop ? $('#develop') : isForge() ? $('#goods [aria-pressed=true]') : $('#service')
    target.focus({preventScroll:true})
    if (!matchMedia('(prefers-reduced-motion: reduce)').matches) {
      const area = develop ? $('#about') : isForge() ? $('#goods') : $('#production')
      area.animate([{filter:'brightness(1.45)'},{filter:'none'}],{duration:380})
    }
  }
  function yard() {
    $('#outing').hidden = construction
    $('#bill').hidden = !construction && !developing()
    $('#enter').hidden = !construction || !built(plan)
    $('#enter').setAttribute('aria-label','Войти · ' + plan.имя)
    if (construction) return
    const open = built(plan)
    const services = ['Заточка','Редкость','Чары'].slice(0,plan.уровень + 1).join(' · ')
    $('#benefit').innerHTML = open ? icon('check') + (isForge() ? services : builtIncome().map(rate).join(' · ')) :
      icon(plan.id) + (restoring(plan) ? 'Восстановление' : 'Новая постройка')
    $('#entryNote').textContent = active(plan.id) ? 'Работы идут · ещё ' + snapshot.стройка.осталось + ' с' :
      open ? !hasRoom() ? 'Всё доступное построено.' : plan.причина === 'глава' ?
        'Новое улучшение с главы ' + chapter(plan.нужен) + '.' : 'Внутри откройте «Развитие» · ' + plan.сек + ' с' :
      'Срок работ · ' + plan.сек + ' с'
    const label = open ? ({forge:'Войти в кузницу',sawmill:'Войти на лесопилку',mine:'Войти в рудник',market:'Войти в торговые ряды',workshop:'Войти в мастерскую'})[plan.id] :
      restoring(plan) ? 'К восстановлению' : 'К строительству'
    if ($('#visit').textContent !== label) $('#visit').textContent = label
    $('#visit').setAttribute('aria-controls',open ? 'furnace' : 'bill')
  }
  for (const button of $('#goods').children) button.onclick = () => {
    current.grade = Number(button.dataset.grade)
    showForge()
  }

  function notify(message) {
    clearTimeout(timer)
    $('#toast').textContent = message
    $('#toast').hidden = !message
    if (message) timer = setTimeout(() => { $('#toast').hidden = true }, 3400)
  }

  function stockTip() {
    if (!tipOwner) return
    const tip = $('#tip')
    const k = tipOwner.dataset.resource
    const pos = tipOwner.getBoundingClientRect()
    tip.innerHTML = k ? `<b>${names[k]} · +${snapshot.доход[k]} в минуту</b>` +
      sources(k).map(x => `<p>${x.имя}<span class="gain">+${x[k]}</span></p>`).join('') :
      'Сначала в этом примере'
    tip.hidden = false
    tip.style.top = (k ? pos.bottom + 5 : pos.top - tip.offsetHeight - 5) + 'px'
    tip.style.left = Math.max(6, Math.min(innerWidth - tip.offsetWidth - 8, pos.left)) + 'px'
  }

  function hideTip() {
    clearTimeout(tipTimer)
    pendingTip = null
    tipOwner?.removeAttribute('aria-describedby')
    tipOwner = null
    $('#tip').hidden = true
  }

  function details() {
    const paid = active(plan.id)
    const done = plan.причина === 'готово'
    $('#planTitle').textContent = (plan.пристройка || plan.имя) + ' · ' +
      (paid ? 'Работы оплачены' : done ? 'Работает' : restoring(plan) ? 'Цена восстановления' : 'Запасы и цена строительства')
    $('#sources').innerHTML = keys.map(k => {
      const need = plan.нехватка[k]
      const rest = snapshot.запасы[k]
      return `<div class="detail">
        <div class="detailHead">${icon(k)}${names[k]}</div>
        <div class="amount">${rest} <span class="gain">+${snapshot.доход[k]}/мин</span></div>
        ${sources(k).map(x => `<p>${x.имя}</p><p class="amount">+${x[k]}/мин</p>`).join('')}
        ${done ? '' : `<p>${paid ? 'Потрачено' : 'Цена'} · ${plan.цена[k]}</p>
          <div class="amount ${need ? 'lack' : 'gain'}">${paid ? 'Оплачено' : need ? 'Не хватает ' + need : 'Хватает'}</div>`}
      </div>`
    }).join('')
    $('#shortage').textContent = plan.причина === 'ресурсы'
      ? `При таком доходе хватит через ${duration(plan.ждать)}. ${restoring(plan) ? 'Восстановление' : 'Стройка'} займёт ещё ${plan.сек} с.`
      : $('#note').textContent || $('#outcome').textContent || 'Запасов хватает.'
  }

  function openIncome() {
    hideTip()
    details()
    income.showModal()
  }

  for (const k of keys) {
    const button = document.createElement('button')
    button.className = 'stock'
    button.dataset.resource = k
    button.setAttribute('aria-haspopup','dialog')
    button.innerHTML = `${icon(k)}<span><small>${names[k]}</small><b></b><i></i></span>`
    button.onclick = openIncome
    $('#stocks').append(button)
  }
  let closing = false
  for (const button of document.querySelectorAll('.stock, #again')) {
    button.onpointerenter = button.onfocus = () => {
      if (income.open || closing || tipOwner === button || pendingTip === button) return
      hideTip()
      pendingTip = button
      tipTimer = setTimeout(() => {
        pendingTip = null
        tipOwner = button
        button.setAttribute('aria-describedby','tip')
        stockTip()
      }, 700)
    }
    button.onpointerleave = button.onblur = button.onpointercancel = () => {
      if (tipOwner === button || pendingTip === button) hideTip()
    }
  }
  addEventListener('blur',hideTip)
  // Браузер обычно возвращает фокус при закрытии сразу. В фоновой вкладке
  // само событие close может прийти уже после следующего Tab или нового окна.
  income.addEventListener('close', e => {
    if (income.open) return
    closing = false
    hideTip()
    const target = document.activeElement
    if (target instanceof HTMLButtonElement && target.getClientRects().length && !income.contains(target)) {
      e.stopImmediatePropagation()
    }
  }, true)
  income.addEventListener('beforetoggle', e => { closing = e.newState === 'closed' })
  $('#supply').onclick = openIncome
  addEventListener('resize', stockTip)
  addEventListener('keydown', e => {
    if (e.key === 'Escape' && !e.repeat && !income.open) {
      if (tipOwner) hideTip()
      else if (scene.open) { hideTip(); scene.leave() }
      else if (pendingTip) hideTip()
      else if (construction) {
        view(false)
        siteButton(plan.id).focus({preventScroll:true})
      }
    }
    if (e.repeat && (e.key === 'Enter' || e.key === ' ') && e.target.closest('button')) e.preventDefault()
  })

  function drawMap() {
    const {стройка} = snapshot
    $('#sparks').hidden = !стройка
    $('#sparks').dataset.site = стройка?.id || ''
    $('#works').toggleAttribute('hidden',!стройка)
    $('#works').dataset.site = стройка?.id || ''
    $('#shed').toggleAttribute('hidden',snapshot.уровни.sawmill < 2)
    if (light) $('#ruin').hidden = !!snapshot.уровни.mine
    for (const p of snapshot.здания) {
      const pin = siteButton(p.id)
      const visible = built(p) && (light || p.id !== 'forge')
      const patch = $(`[data-done="${p.id}"]`)
      const target = visible ? 'visible' : 'hidden'
      if (patch.getAttribute('visibility') !== target) patch.setAttribute('visibility',target)
      pin.disabled = !built(p) && p.причина === 'глава'
      pin.setAttribute('aria-pressed', p === plan)
      const working = active(p.id)
      const helpHere = working && p === plan && construction
      const [tone, glyph, hint] = working ? ['building','time', helpHere ? 'Помочь −1 с' : стройка.осталось + ' с'] :
        restoring(p) ? ['ruin','time','Заброшен'] :
        !construction && built(p) ? ['done','check','Войти ›'] :
        p.причина === 'готово' && p.пристройка ? ['done','check','С навесом'] :
        p.причина === 'готово' || p.причина === 'глава' && built(p) ? ['done','check','Работает'] :
        p.причина === 'глава' ? ['closed','lock','Глава ' + chapter(p.нужен)] :
        p.причина === 'стройка' ? ['busy','time','Занято'] :
        p.причина === 'ресурсы' ? ['low','time',duration(p.ждать)] : ['ready','star',p.действие]
      pin.dataset.tone = tone
      pin.toggleAttribute('data-timer', helpHere)
      const title = helpHere ? стройка.осталось + ' с' : titles[p.id] || p.имя
      pin.querySelector('b').textContent = title
      const line = pin.querySelector('small')
      if (line.textContent !== hint) line.innerHTML = icon(glyph) + hint
      const description = helpHere ? 'Осталось ' + title + '. Помочь на одну секунду' :
        tone === 'low' ? 'Запасов хватит через ' + hint : hint
      pin.setAttribute('aria-label', pin.disabled ? 'Участок закрыт. ' + hint : p.имя + '. ' + description)
    }
  }

  function road() {
    const step = (kind, glyph, label, info) =>
      `<div class="step ${kind}">${icon(glyph)}<span><b>${label}</b><small>${info}</small></span></div>`
    const services = ['Заточка','Редкость','Зачарование']
    $('#path').innerHTML = (plan.id === 'forge' ? services.map((name,i) => {
      if (i <= plan.уровень) return step('done','check',name,'Доступно')
      if (i === plan.цель && plan.причина !== 'глава') return step('current','star',name,active('forge') ? 'Идёт стройка' : 'Улучшение')
      return step('','lock',name,i === 1 ? 'С главы V' : missingUpgrade() ? 'Сначала редкость' : 'С главы X')
    }) : keys.map(k => {
      const gain = plan.после[k] > plan.до[k]
      return step(gain ? 'current' : 'done', k, names[k], '+' + plan.до[k] + (gain ? ' → +' + plan.после[k] : '') + '/мин')
    })).join('<i></i>')
  }

  function project() {
    const {id,имя,уровень,нужен,причина,эффект} = plan
    const smith = id === 'forge'
    const locked = причина === 'глава'
    const done = причина === 'готово'
    const working = active(id)
    const place = $('#place')
    const finished = id === 'sawmill' || id === 'mine' ? '#mills' : '#finished'
    const photo = smith ? forgeArt : $(built(plan) ? finished : restoring(plan) && light ? '#ruin' : '#panorama').getAttribute('src')
    if (place.getAttribute('src') !== photo) place.src = photo
    place.style.transform = smith ? '' : 'scale(2.6)'
    // У высокой вывески и у самого входа разные центры на панораме.
    place.style.transformOrigin = ({mine:'1% 75%',sawmill:'88% 81%',market:'7% 41%',workshop:'45% 21%'})[id] || ''
    place.style.objectPosition = smith ? '' : place.style.transformOrigin
    if (restoring(plan) && light) place.style.objectPosition = place.style.transformOrigin = '24% 40%'
    $('#badge').innerHTML = icon(id)
    $('#building').textContent = имя
    $('#condition').textContent = working ? 'Стройка идёт' : done ? 'Работает' : locked ?
      (smith ? 'Следующее улучшение' : 'Свободный участок') + ' · Глава ' + chapter(нужен) :
      нужен ? `${chapter(нужен - 1)}–40 пройден · Глава ${chapter(нужен)} открыта` : 'Свободный участок'
    let effect = эффект
    let explain = done ? 'Доход уже учтён в запасах двора.' :
      ({sawmill:'Заготовьте брёвна для рудника.',mine:'Добывайте металл для лесопилки и кузницы.',
        market:'Торговля принесёт золото на новые постройки.',workshop:'Мастера дают двору золото и металл.'})[id]
    let extra = ''
    if (restoring(plan)) {
      $('#condition').textContent = working ? 'Идёт восстановление' : 'Заброшен'
      explain = working ? 'Добыча начнётся после восстановления.' : 'Восстановите выработку для добычи металла.'
    }
    if (plan.пристройка) {
      $('#condition').textContent = done ? 'Сушильный навес готов' : working ? 'Идёт пристройка' :
        locked ? 'Пристройка · Глава ' + chapter(нужен) : 'Можно пристроить навес'
      effect = plan.пристройка
      explain = (done ? 'Уже даёт ' : 'Добавит ') + эффект + '. Лесопилка продолжает работу.'
    }
    if (smith) {
      effect = !уровень ? 'Повышение редкости' : locked ? 'Редкость доступна' : done ? 'Зачарование доступно' : 'Зачарование снаряжения'
      explain = !уровень ? 'Повысить редкость можно до цвета, который уже выпадает для этого места.' :
        locked ? 'Заточка и повышение редкости работают. В главе X можно открыть зачарование.' :
        done ? 'Теперь в кузнице можно зачаровать вещь. Заточка и повышение редкости сохранены.' :
        'Откройте чары для вещей. Заточка и повышение редкости останутся доступны.'
      if (!уровень && locked) explain = 'Заточка уже работает. Пройдите IV–40, чтобы улучшить кузницу.'
      if (missingUpgrade()) {
        if (!working) $('#condition').textContent = 'Для чар сначала откройте редкость'
        explain = 'Сначала редкость, затем чары. Цвет вещи должен быть доступен в добыче для её места.'
      }
      if (snapshot.n >= 160) {
        const dust = snapshot.пыль ? 'Пыль · ' + snapshot.пыль + ' в запасе' : 'Пыль · с первой победы на V–1'
        extra = icon('dust') + `<div><strong>${dust}</strong>Эпическая → <em>оранжевая</em>. На стройку не нужна.</div>`
      }
    } else {
      extra = keys.filter(k => done ? snapshot.источники.some(x => x.имя === имя && x[k]) : plan.после[k] > plan.до[k])
        .map(k => `<span>${icon(k)} ${names[k]} · +${plan.до[k]}${done ? '' : ' → +' + plan.после[k]}/мин</span>`).join('')
    }
    $('#effect').textContent = effect
    $('#explain').textContent = explain
    $('#extra').innerHTML = extra
  }

  function bill() {
    const {id, можно, причина, цена, нехватка, нужен, сек, ждать} = plan
    const working = active(id)
    const done = причина === 'готово'
    const low = причина === 'ресурсы'
    const locked = причина === 'глава'
    $('#billTitle').textContent = done ? 'Доход двора в минуту' : working ? 'Уже оплачено' : 'Стоимость'
    $('#costs').innerHTML = keys.map(k => {
      const have = snapshot.запасы[k]
      const text = done ? names[k] : working ? 'В запасе ' + have :
        нехватка[k] ? 'Не хватает ' + нехватка[k] : 'Останется ' + (have - цена[k])
      return `<div class="charge" aria-label="${names[k]}">
        <span>${icon(k)}${done ? '+' + snapshot.доход[k] : цена[k]}</span>
        <small class="${нехватка[k] ? 'lack' : ''}">${text}</small></div>`
    }).join('')
    const note = $('#note')
    note.classList.toggle('warn',low)
    note.textContent = working ? 'Работы идут сами. Нажатие снимает секунду.' :
      low ? 'Хватит через ' + duration(ждать) + '.' :
      locked ? 'Сначала пройдите ' + chapter(нужен - 1) + '–40.' :
      done ? '' : !можно ? (ждать ? 'Запасов хватит через ' + duration(ждать) + '.' : 'Мастера заняты на другом участке.') :
      id === 'forge' ? 'Заточка доступна и во время работ.' : ''
    const order = $('#order')
    const result = $('#outcome')
    order.dataset.action = low ? 'income' : 'start'
    order.hidden = !можно && !low
    $('#help').hidden = !working
    if (working) $('#help').textContent = 'Помочь · −1 с   /   Осталось ' + snapshot.стройка.осталось + ' с'
    result.hidden = !order.hidden || working
    result.classList.toggle('locked', !working && !done)
    const action = id === 'forge' ? 'Улучшить кузницу' : restoring(plan) ? 'Восстановить рудник' : plan.пристройка ? 'Пристроить навес' : 'Построить'
    const title = low ? 'Где взять ресурсы' : action + ' · ' + сек + ' с'
    if (order.textContent !== title) order.textContent = title
    if (low) {
      order.setAttribute('aria-haspopup','dialog')
      note.textContent += (restoring(plan) ? ' Восстановление · ' : ' Стройка · ') + сек + ' с.'
    } else order.removeAttribute('aria-haspopup')
    result.innerHTML = result.hidden ? '' :
      done ? icon('check') + (id === 'mine' ? 'Рудник восстановлен' : 'Постройка завершена') :
      locked ? icon('lock') + 'С главы ' + chapter(нужен) + ' · ' + сек + ' с' :
      icon('time') + snapshot.стройка.имя + ' · ещё ' + snapshot.стройка.осталось + ' с'
  }

  const next = () => [40,160,161,240,360].find(n => n > snapshot.n)
  function render() {
    snapshot = current.model.снимок()
    plan = snapshot.здания.find(x => x.id === current.selected)
    $('#chapter').textContent = 'Глава ' + chapter(snapshot.n)
    for (const k of keys) {
      const b = $(`[data-resource="${k}"]`)
      b.querySelector('b').textContent = snapshot.запасы[k]
      b.querySelector('i').textContent = '+' + snapshot.доход[k] + '/мин'
    }
    const to = next()
    $('#pass').hidden = !to
    $('#pass').textContent = to === 161 ? 'Пройти V–1' : to ? 'До главы ' + chapter(to) : ''
    drawMap()
    road()
    project()
    bill()
    yard()
    if (income.open) details()
    if (scene.open) showInterior()
    stockTip()
  }

  function tick(help = false) {
    const {завершено} = current.model.обновить(now(), help)
    if (завершено) {
      const p = current.model.предложение(завершено)
      const firstMill = p.id === 'sawmill' && p.уровень === 1
      const wood = firstMill && current.model.снимок().источники.find(x=>x.имя === p.имя).wood
      notify(p.id === 'forge' ? p.уровень === 1 ? 'Можно повышать редкость' : 'Зачарование доступно' :
        firstMill ? p.имя + ' · +' + wood + ' брёвен в минуту' : (p.пристройка || p.имя) + ' · ' + p.эффект)
    }
    const helping = document.activeElement === $('#help')
    render()
    if (helping && $('#help').hidden) (developing() ? $('#develop') : siteButton(plan.id)).focus({preventScroll:true})
  }

  for (const id of sites) {
    const pin = document.createElement('button')
    pin.className = 'pin'
    pin.dataset.site = id
    pin.innerHTML = `<span class="flag">${icon(id)}</span><span><b></b><small></small></span><i class="foot"></i>`
    pin.onclick = () => {
      const help = construction && current.selected === id && active(id)
      current.selected = id
      notify('')
      tick(help)
      if (!construction) {
        if (built(plan)) enter(pin)
        else view(true)
      }
    }
    $('#plots').append(pin)
  }

  // На последней секунде под указателем может оказаться следующий заказ.
  // Повторные щелчки по таймеру не должны ни начать, ни оплатить его.
  let lastHelp
  const distance = (a,b) => Math.hypot(a.clientX - b.clientX, a.clientY - b.clientY)
  $('#help').onclick = e => {
    lastHelp = e.detail ? e : null
    if (active(plan.id)) tick(true)
  }

  // По вывеске, указателю и зданию можно нажать. Перетаскивание ничего не выбирает.
  let press
  const board = document
  const mill = siteButton('sawmill')
  const shed = $('#shed')
  // Готовый навес ведёт на ту же лесопилку без второй остановки Tab.
  const actionAt = node => node?.closest('#shed') ? mill :
    node?.closest('.pin, #order, #help, #enter, #visit, #backYard, .fixture, #tabs button, #panelToggle')
  shed.onclick = () => {
    mill.focus({preventScroll:true})
    mill.click()
  }
  board.addEventListener('pointerdown', e => {
    const target = actionAt(e.target)
    press = target && e.button === 0 && e.isPrimary ? {target, start:e} : null
  }, true)
  board.addEventListener('pointermove', e => {
    if (press && distance(press.start,e) > 5) press = null
  }, true)
  board.addEventListener('pointercancel', () => { press = null }, true)
  window.addEventListener('blur', () => { press = null })
  board.addEventListener('pointerup', e => {
    if (press) press.ended = press.start.pointerId === e.pointerId && distance(press.start,e) <= 5 &&
      press.target === actionAt(document.elementFromPoint(e.clientX,e.clientY))
  }, true)
  board.addEventListener('click', e => {
    const target = actionAt(e.target)
    if (target && e.detail && !(press?.ended && press.target === target)) e.stopImmediatePropagation()
    press = null
  }, true)

  // Кнопка о нехватке может смениться заказом, пока игрок держит её нажатой.
  const order = $('#order')
  let intent
  function remember() { intent = {model:current.model, plan, action:order.dataset.action} }
  order.onpointerdown = remember
  order.onkeydown = e => { if (!e.repeat && (e.key === 'Enter' || e.key === ' ')) remember() }
  order.onclick = e => {
    const pressed = intent
    intent = null
    if (lastHelp && e.detail && distance(lastHelp,e) <= 5 && (e.detail > 1 || e.timeStamp - lastHelp.timeStamp < 500)) {
      lastHelp = e
      return
    }
    lastHelp = null
    if (pressed && (pressed.model !== current.model || pressed.plan.id !== plan.id || pressed.action !== order.dataset.action)) return
    if (order.dataset.action === 'income') return openIncome()
    if (current.model.начать(pressed?.plan || plan, now())) {
      notify('')
      render()
      ;(developing() ? $('#help') : siteButton(plan.id)).focus({preventScroll:true})
    } else tick()
  }

  function select(example, reset = false) {
    current = example
    if (reset || !current.model) {
      current.offset = 0
      current.grade = 1
      current.selected = current.site || 'forge'
      current.model = Buildings.проба(current.n, {режим:current.mode, сейчас:now()})
    }
    for (const c of cases) c.button.setAttribute('aria-pressed', c === current)
    notify(current.info || '')
    tick()
  }

  cases.forEach(c => {
    const button = c.button = document.createElement('button')
    button.textContent = c.label
    button.onclick = () => select(c)
    $('#examples').append(button)
  })
  $('#pass').onclick = () => {
    const to = next()
    if (!to || !current.model.пройти(to)) return
    if (!snapshot.стройка) current.selected = ({40:'market',240:'workshop'})[to] || 'forge'
    notify(to === 161 ? 'Первая победа на V–1 · +1 пыль' : 'Открыта глава ' + chapter(to))
    tick()
    if (!next()) siteButton(plan.id).focus({preventScroll:true})
  }
  $('#advance').onclick = () => { current.offset += 60000; tick() }
  $('#again').onclick = () => { hideTip(); select(current, true) }
  const requested = Number(params.get('n') ?? 160)
  const n = Number.isInteger(requested) && requested >= 0 && requested <= 400 ? requested : 160
  const mode = params.get('mode') === 'ноль' || (params.get('mode') === 'покупка' && n >= 80) ? params.get('mode') : undefined
  const preset = cases.find(c => c.n === n && c.mode === mode)
  select(preset || {n, mode, site:({0:'sawmill',40:'market',240:'workshop'})[n] || 'forge'})
  view(construction)
  let second = Math.floor(now() / 1000)
  setInterval(() => {
    const t = Math.floor(now() / 1000)
    if (second !== t) { second = t; tick() }
  }, 125)
  document.addEventListener('visibilitychange', () => { if (!document.hidden) tick() })
})()
