'use strict'

;(() => {
  const $ = id => document.getElementById(id)
  const уровень = Number(new URLSearchParams(location.search).get('level'))
  const герой = Training.начало(180, Number.isInteger(уровень) && уровень >= 1 && уровень <= 100 ? уровень : 18)
  const повтор = Training.повтор()
  const окно = $('panel')
  const выбор = new Map()
  const классы = [...document.querySelectorAll('[data-class]')]
  const группы = [
    ['Атака', [0,1,2,3,10,12,14,16]],
    ['Защита', [4,5,6,9,11,15]],
    ['Поддержка', [7,8,13,17]]
  ]
  const рисунки = [
    'M14 1 17 10 26 14 17 17 14 27 11 17 2 14 11 10ZM14 8v12M8 14h12M5 5l4 4m10 10 4 4M23 5l-4 4M5 23l4-4',
    'M13 26Q0 21 9 10q0 5 3 6C9 10 17 8 14 2q9 5 6 13l3-4q5 11-7 15c5-6-2-6-1-10q-6 6-2 10Z',
    'M3 5q0 11 8 15l4-5Q9 13 3 5ZM25 5q0 11-8 15l-4-5q6-2 12-10ZM7 23l4-4m6 0 4 4m-13-1 4 2m4 0 4-2M14 3l2 5-2 3-2-3Z',
    'M14 14C0 1 18-3 14 14c13-14 17 4 0 0 14 13-4 17 0 0-13 14-17-4 0 0ZM15 13Q11 19 4 25',
    'M14 25Q-2 14 4 6q6-5 10 2 4-7 10-2 6 8-10 19ZM5 14h5l2-4 3 9 2-5h6',
    'M14 2 4 6v8q2 8 10 12 8-4 10-12V6ZM14 6 8 9v5q1 4 6 8 5-4 6-8V9ZM14 6v16',
    'M1 14Q14 0 27 14 14 28 1 14ZM14 9a5 5 0 1 0 .1 0M14 2v3M5 5l2 2m16-2-2 2',
    'M14 2C13 8 5 13 6 19a8.2 8.2 0 0 0 16 0c1-6-7-11-8-17ZM10 18q0 4 4 4M18 7l4 4',
    'M4 20Q1 8 24 3q0 21-16 20ZM2 26 19 9M12 16l1-6m0 5 6 1',
    'M14 2 4 5 3 14l4 7 7 5 7-5 4-7-1-9ZM14 5l2 7 5 2-5 2-2 6-2-6-5-2 5-2ZM5 21l-2 3m20-3 2 3',
    'M5 23 23 5m-8 2 10-4-4 10-1-5ZM8 10 4 12l8 12 10-9-4-2m-5-9L5 4v4',
    'M14 26V9M2 5l8 5 4 9 4-9 8-5-3 11-9 10-9-10ZM14 1l2 4-2 4-2-4Z',
    'M13 1l3 9 9-5-5 9 7 4-10 1-3 8-3-8-10-2 7-4-5-9 9 6ZM14 11v6',
    'M14 26C-4 12 4 0 14 10 24 0 32 12 14 26ZM14 12v8m-4-4h8M14 2v4',
    'M14 2 24 12 14 26 4 12ZM14 7l5 6-5 7-5-7ZM2 6l3 2m21-2-3 2',
    'M4 5h20v7q0 8-10 14Q4 20 4 12Zm0 10 10-6 10 6M7 19l7-4 7 4',
    'M6 3h16m-16 22h16M8 3q0 8 6 11-6 3-6 11M20 3q0 8-6 11 6 3 6 11M9 8h10M10 22l4-4 4 4',
    'M3 7l6 7 5-11 5 11 6-7-3 14H6ZM6 25h16M14 12l2 4-2 2-2-2Z'
  ]
  const краски = ['#ffd087','#ffa076','#f59583','#99dfab','#fa9994','#9fcbee','#c6b0f2','#f18c91','#90dec1','#a8b8ff',
    '#f3bb76','#f3d996','#efa09c','#e3adcb','#bca8ee','#a0d3ed','#97e3c9','#f2d592']
  const знак = i => '<path d="'+рисунки[i]+'"/>'
  const очки = n => n+' '+(n%10===1 && n%100!==11?'очко':[2,3,4].includes(n%10) && ![12,13,14].includes(n%100)?'очка':'очков')
  const строка = (a,b) => '<div class="line"><span>'+a+'</span><b>'+b+'</b></div>'
  const текст = (id,x) => { if ($(id).textContent !== String(x)) $(id).textContent=x }
  const текущая = () => $('rows').querySelector('[aria-pressed=true]')
  let ряды = [], состав = '', нажатие = null

  function список(с) {
    const ключ = с.класс+'-'+с.строки.length
    if (состав===ключ) return
    состав=ключ
    GuildHints.clear()
    $('rows').innerHTML=группы.map(([группа,индексы])=>{
      const доступно=индексы.filter(i=>i<с.строки.length)
      return '<section><h3>'+группа+'</h3>'+доступно.map(i=>{
        const x=с.строки[i]
        return '<button class="stat" data-index="'+i+'" data-hint="'+x.подсказка+'" style="--ink:'+краски[i]+'">'+
          '<svg viewBox="0 0 28 28" aria-hidden="true">'+знак(i)+'</svg><span>'+x.имя+'</span><small></small><b></b></button>'
      }).join('')+'</section>'
    }).join('')
    ряды=[...$('rows').querySelectorAll('button')]
    $('rows').scrollTop=0
    const порог=с.закрыто[0]
    $('next').innerHTML=порог
      ? '<svg aria-hidden="true"><use href="#lock"/></svg><span>Следующее открытие <b>Ур. '+порог+'</b></span><small>Закрыто '+с.закрыто.length+'</small>'
      : '<svg aria-hidden="true"><use href="#tree"/></svg><span>Все свойства открыты</span>'
    $('next').dataset.hint=порог?'Рост класса. Открытия на уровнях '+с.закрыто.join(', ')+'.':'Посмотреть рост класса.'
  }
  function вывод(показать=false) {
    const с=герой.снимок()
    const номер=выбор.get(с.класс)??0
    const x=с.строки[номер]
    const оружие=с.история.find(v=>v.активен)
    список(с)
    for (const b of классы) {
      b.setAttribute('aria-pressed',String(b.dataset.class===с.класс))
      b.classList.toggle('draft',с.черновики.includes(b.dataset.class))
    }
    текст('gold',с.золото)
    текст('identity',(с.класс==='Рыцарь'?'Защита':'Атака')+' · ур. '+с.уровень)
    текст('levelInfo','Уровень '+с.уровень+' из '+с.предел)
    текст('weaponInfo',оружие.вид+' · ранг '+оружие.ранг)
    текст('price','Вернуть очки · '+с.цена+' зол.')
    for (const b of ряды) {
      const i=Number(b.dataset.index)
      const r=с.строки[i]
      b.setAttribute('aria-pressed',String(i===номер))
      b.tabIndex=i===номер?0:-1
      b.querySelector('small').textContent=r.добавка?'+'+r.добавка:''
      b.querySelector('b').textContent=r.итог
      b.setAttribute('aria-label',r.имя+' · '+r.итог+(r.добавка?', добавлено '+r.добавка:''))
    }
    if (показать) текущая().scrollIntoView({block:'nearest'})
    текст('free',с.свободно)
    текст('budget','из '+с.всего)
    if ($('statName').textContent!==x.имя) {
      $('largeIcon').innerHTML=знак(номер)
      $('largeIcon').style.color=краски[номер]
      текст('statName',x.имя)
      текст('meaning',x.подсказка)
    }
    текст('total',x.итог)
    текст('effect',x.эффект)
    $('effect').classList.toggle('gain',x.добавка>0)
    текст('base',x.основа)
    текст('skill',x.владение)
    текст('spent',x.вложено+(x.добавка?' + '+x.добавка:''))
    текст('forecastLabel',с.свободно?'За следующее очко':'Нет свободных очков')
    текст('forecast',с.свободно?x.шаг:с.новых?'Можно отменить выбор':
      с.вложено && с.золото>=с.цена?'Очки вернёт наставник':с.уровень<100?'За новый уровень +2 очка':'Все очки вложены')
    $('forecast').classList.toggle('gain',с.свободно>0)
    текст('added',x.добавка?'+'+очки(x.добавка):'Добавить')
    $('added').classList.toggle('gain',x.добавка>0)
    $('minus').setAttribute('aria-disabled',String(x.добавка===0))
    $('plus').setAttribute('aria-disabled',String(с.свободно===0))
    $('undo').disabled=$('apply').disabled=!с.новых
    текст('apply','Применить'+(с.новых?' · '+с.новых:''))
    текст('status',с.класс+', '+x.имя+' '+x.итог+'. '+x.эффект+'. Свободно '+очки(с.свободно))
  }

  function выбрать(b) {
    стоп()
    выбор.set(герой.снимок().класс,Number(b.dataset.index))
    вывод(true)
    b.focus({preventScroll:true})
  }
  $('rows').onclick=e=>{
    const b=e.target.closest('button')
    if (b) выбрать(b)
  }
  $('rows').onkeydown=e=>{
    const i=ряды.indexOf(e.target)
    if (i<0) return
    const j={ArrowDown:i+1,ArrowUp:i-1,Home:0,End:ряды.length-1}[e.key]
    if (j==null) return
    e.preventDefault()
    if (ряды[j]) выбрать(ряды[j])
  }
  for (const b of классы) b.onclick=()=>{
    стоп()
    if (герой.сменить(b.dataset.class)) вывод(true)
  }

  function стоп() {
    повтор.стоп()
    const ввод=нажатие
    нажатие=null
    if (ввод?.id!=null && ввод.b.hasPointerCapture(ввод.id)) ввод.b.releasePointerCapture(ввод.id)
  }
  function шаги(b,d) {
    const можно=()=>!окно.open && b.getAttribute('aria-disabled')==='false'
    function один() {
      if (!можно() || !герой.шаг($('statName').textContent,d)) return false
      вывод()
      return можно()
    }
    function начать(ввод) {
      стоп()
      нажатие={b,...ввод}
      if (!один()) return стоп()
      повтор.начать(()=>{
        if (нажатие?.b!==b || !один()) { стоп();return false }
        return true
      })
    }
    b.onpointerdown=e=>{
      if (!e.isPrimary || e.button!==0 || !можно()) return
      e.preventDefault()
      b.focus({preventScroll:true})
      b.setPointerCapture(e.pointerId)
      начать({id:e.pointerId})
    }
    b.onlostpointercapture=e=>{if (нажатие?.b===b && e.pointerId===нажатие.id) стоп()}
    b.onkeydown=e=>{
      if (!['Enter',' '].includes(e.key)) return
      e.preventDefault()
      if (!e.repeat) начать({key:e.key})
    }
    b.onclick=e=>{if (!e.detail && !нажатие) один()}
    b.onblur=стоп
  }
  шаги($('minus'),-1)
  шаги($('plus'),1)
  document.addEventListener('pointermove',e=>{
    if (e.pointerId!==нажатие?.id) return
    const r=нажатие.b.getBoundingClientRect()
    if (!(e.buttons&1) || e.clientX<r.left || e.clientX>=r.right || e.clientY<r.top || e.clientY>=r.bottom) стоп()
  },true)
  for (const имя of ['pointerdown','pointerup','pointercancel','wheel','scroll','visibilitychange','contextmenu'])
    document.addEventListener(имя,стоп,true)
  for (const имя of ['blur','pagehide','resize']) window.addEventListener(имя,стоп)
  window.addEventListener('keyup',e=>{if (нажатие?.key===e.key) стоп()},true)
  function отмена() {
    стоп()
    if (!герой.отменить()) return
    вывод(true)
    текущая().focus({preventScroll:true})
  }
  $('undo').onclick=отмена
  document.addEventListener('keydown',e=>{
    if (!окно.open && e.key==='Escape' && !e.defaultPrevented && !e.repeat) отмена()
  })

  // До обработки границ отличаем двойное нажатие по открывшей окно кнопке.
  let повторФона=false
  окно.addEventListener('pointerdown',()=>{повторФона=false},true)
  окно.addEventListener('mousedown',e=>{
    повторФона=e.target===окно && e.detail>1
    if (повторФона) e.preventDefault()
  },true)
  окно.addEventListener('pointerup',e=>{
    if (!повторФона) return
    повторФона=false
    e.preventDefault()
    e.stopImmediatePropagation()
  },true)
  окно.addEventListener('close',e=>{
    if (окно.open) return
    герой.закрыть()
    $('content').replaceChildren()
    $('accept').onclick=null
    // Уведомление о закрытии может прийти уже во время следующего нажатия.
    if (document.activeElement?.matches('main button:enabled')) e.stopImmediatePropagation()
  })
  bindGuildDialog(окно,текущая)
  $('back').onclick=()=>окно.close()
  function прокрутка() {
    const тело=$('content')
    тело.tabIndex=тело.scrollHeight>тело.clientHeight?0:-1
  }
  // В фоновой вкладке клавиши приходят в список, но браузер не всегда прокручивает его.
  function листатьИзменения(e) {
    const тело=e.currentTarget
    if (e.target!==тело || e.defaultPrevented || e.ctrlKey || e.altKey || e.metaKey) return
    const строка=тело.querySelector('.line').offsetHeight
    const страница=Math.max(1,тело.clientHeight-строка)
    switch (e.key) {
      case 'Home': тело.scrollTop=0; break
      case 'End': тело.scrollTop=тело.scrollHeight; break
      case 'PageUp': тело.scrollTop-=страница; break
      case 'PageDown': тело.scrollTop+=страница; break
      case 'ArrowUp': тело.scrollTop-=строка; break
      case 'ArrowDown': тело.scrollTop+=строка; break
      case ' ': тело.scrollTop+=e.shiftKey?-страница:страница; break
      default: return
    }
    e.preventDefault()
  }
  window.addEventListener('resize',()=>{if (окно.open) прокрутка()})
  function диалог(название,тело,действие,выполнить) {
    стоп()
    GuildHints.clear()
    текст('dialogTitle',название)
    $('content').onkeydown=null
    $('content').innerHTML=тело
    $('accept').hidden=!действие
    текст('accept',действие||'')
    $('accept').onclick=e=>{
      if (!окно.open || e.detail>1 || !выполнить) return
      if (выполнить()===false) return
      вывод(true)
      окно.close()
    }
    текст('back',действие?'Назад':'Закрыть')
    окно.showModal()
    $('content').scrollTop=0
    прокрутка()
    $('back').focus()
  }
  $('apply').onclick=()=>{
    const с=герой.снимок()
    const билет=герой.предложить('вложить')
    if (!билет) return
    const изменения=с.строки.filter(x=>x.добавка).map(x=>строка(x.имя,x.было+' → '+x.итог)).join('')
    диалог('Вложить '+очки(с.новых)+'?', '<p>'+с.класс+' · уровень '+с.уровень+'</p>'+изменения+
      '<p>Останется '+очки(с.свободно)+'. Вернуть вложенные очки можно у наставника за золото.</p>',
      'Вложить',()=>герой.подтвердить(билет))
    $('content').onkeydown=листатьИзменения
  }
  $('mentor').onclick=()=>{
    const с=герой.снимок()
    const билет=герой.предложить('сбросить')
    const причина=с.новых?'Сначала примените или отмените выбор.':!с.вложено?'В этом классе пока нет вложений.':
      с.золото<с.цена?'Не хватает золота · '+(с.цена-с.золото):'Остальные классы и владение оружием сохранятся.'
    const возврат=с.новых||!с.вложено?строка('Вложено',с.вложено):строка('Свободные очки',с.свободно+' → '+с.всего)
    диалог('Наставник', '<p>'+с.класс+' · вернуть вложенные очки</p>'+возврат+строка('Цена',с.цена+' золота')+'<p>'+причина+'</p>',
      билет?'Вернуть за '+с.цена+' зол.':'',()=>герой.подтвердить(билет))
  }
  $('weapon').onclick=()=>{
    const с=герой.снимок()
    const сейчас=с.история.find(x=>x.активен)
    диалог('Владение оружием','<p>'+с.класс+' · '+сейчас.вид+'</p>'+с.история.map(x=>строка(
      x.активен?'<strong>'+x.вид+'</strong>':x.вид,'Ранг '+x.ранг)).join('')+
      '<p>До следующего ранга · '+сейчас.осталось+' опыта. Учитывается только активное оружие.</p>')
  }

  function рост(кПорогу) {
    const с=герой.снимок()
    const шапка='<p>'+с.класс+' · уровень '+с.уровень+'</p>'
    if (с.уровень===100) return диалог('Рост класса',шапка+'<p>Пройдено глав · 60. Достигнут предел класса.</p>')
    let цель=кПорогу && с.закрыто.length ? с.закрыто[0] : с.уровень+1
    const варианты=[...new Set([с.уровень+1,с.закрыто[0],20,60,100])].filter(x=>x>с.уровень)
    function прогноз() {
      const m=герой.снимок()
      const нужно=Levels.глава(цель)
      текст('cap','Пройдено глав · '+m.глав+' из 60. Предел · '+m.предел)
      текст('goal',цель)
      $('target').value=цель
      for (const b of $('targets').children) b.setAttribute('aria-pressed',String(Number(b.dataset.goal)===цель))
      текст('yield','За обучение +'+очки((цель-m.уровень)*2))
      текст('need',нужно>m.глав?'Сначала завершите главу '+нужно+'. Победы поднимают только предел.':'Можно обучить выбранный класс в походе.')
      const главы=нужно===m.глав+1?'Пройти главу '+нужно:'Пройти главы '+(m.глав+1)+'–'+нужно
      текст('accept',нужно>m.глав?главы:'Обучить до '+цель)
      прокрутка()
    }
    диалог('Рост класса · проба',шапка+'<p id="cap"></p>'+
      '<label for="target">Цель · уровень <b id="goal"></b></label><input id="target" type="range" min="'+(с.уровень+1)+'" max="100">'+
      '<div id="targets">'+варианты.map(n=>'<button data-goal="'+n+'">'+n+'</button>').join('')+'</div>'+
      '<p id="yield"></p><p id="need" role="status"></p>','Обучить',()=>{
        if (герой.пройти(Levels.глава(цель))) {
          вывод()
          прогноз()
          $('target').focus()
          return false
        }
        if (!герой.обучить(цель)) return false
        const n=герой.снимок().строки.length
        if (n>с.строки.length) выбор.set(с.класс,n-1)
        return true
      })
    $('target').oninput=e=>{цель=Number(e.target.value); прогноз()}
    $('targets').onclick=e=>{if (e.target.dataset.goal) {цель=Number(e.target.dataset.goal);прогноз()}}
    прогноз()
  }
  $('level').onclick=()=>рост(false)
  $('next').onclick=()=>рост(true)
  вывод()
})()
