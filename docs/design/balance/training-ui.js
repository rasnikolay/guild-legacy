'use strict'

;(()=>{
  const $=id=>document.getElementById(id)
  const пример=Number(new URLSearchParams(location.search).get('level'))
  const герой=Training.начало(180,Number.isInteger(пример)&&пример>=1&&пример<=100?пример:18)
  const повтор=Training.повтор(), вкладки=[$('basic'),$('advanced')]
  let позже=герой.снимок().уровень>=20, ряды=[], список='', цель
  const окно=$('panel'), кнопки=[...document.querySelectorAll('nav button')]
  const значки=['star','flame','target','luck','heart','shield','eye','drop','leaf','ward',
    'sword','flame','burst','heart','eye','shield','hour','crown']
  const оттенки=['#ebc07d','#faac66','#f18f7e','#92d7ae','#ed9397','#8fbfe4','#c9aff5','#ea7793','#89d1c9','#adadff',
    '#a5dcf4','#ffcb8c','#e7b5f7','#dfa096','#c793fc','#83c2e8','#94e3d3','#ffcf7e']
  const очки=n=>n+' '+(n%10===1 && n%100!==11?'очко':[2,3,4].includes(n%10) && ![12,13,14].includes(n%100)?'очка':'очков')
  const факт=(имя,значение)=>'<div class="fact"><span>'+имя+'</span><b>'+значение+'</b></div>'
  const текст=s=>'<p class="copy">'+s+'</p>'
  const заметка=(s,тон='')=>'<p class="hint '+тон+'">'+s+'</p>'
  const стрелка=(a,b)=>a+' → '+b
  const сравнение=(a,b)=>стрелка(a,b)+' <span class="'+(b>a?'gain':'loss')+'">'+
    (b>a?'+':'−')+Math.abs(b-a)+'</span>'
  let билет=null, режим='', нажатие=null
  // Нативный dialog сразу возвращает фокус, а событие close приходит позднее.
  // Когда игрок уже выбрал кнопку на странице, повторный возврат прервал бы
  // новое нажатие. Общий обработчик нужен, если фокус действительно потерян.
  окно.addEventListener('close',e=>{
    if (окно.open) return
    билет=null
    герой.закрыть()
    $('content').replaceChildren()
    if (document.activeElement?.matches('main button:enabled')) e.stopImmediatePropagation()
  })
  // Вторая часть двойного щелчка по кнопке под открытым окном не закрывает его.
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
  bindGuildDialog(окно,()=>кнопки.find(x=>x.getAttribute('aria-pressed')==='true'))

  function строка({имя},i){
    const ряд=document.createElement('div')
    ряд.className='row grid'
    ряд.setAttribute('role','group')
    ряд.setAttribute('aria-labelledby','label'+i)
    ряд.innerHTML='<div class="name"><svg class="line" aria-hidden="true" style="--tint:'+оттенки[i]+'"><use href="#'+значки[i]+'"/></svg>'+
      '<div><b id="label'+i+'">'+имя+'</b><p id="effect'+i+'"></p></div></div>'+
      '<span class="num"></span><span class="num"></span><span class="assigned"></span><b class="total"></b>'+
      '<div class="change"><button class="step minus" aria-label="Убрать очко · '+имя+'">−</button>'+
      '<button class="step plus" aria-label="Добавить очко · '+имя+'">+</button></div>'
    $('rows').append(ряд)
    const [убрать,дать]=ряд.querySelectorAll('button')
    for (const кнопка of [убрать,дать]) {
      кнопка.setAttribute('aria-describedby','effect'+i)
      управление(кнопка,имя,кнопка===дать?1:-1)
    }
    return {ряд,убрать,дать}
  }
  function раздел(с) {
    const ранних=Training.имена.length
    const строки=позже?с.строки.slice(ранних):с.строки.slice(0,ранних)
    const ключ=[с.класс,с.уровень,позже].join('/')
    // Во время удержания кнопки не заменяем элементы, владеющие фокусом и указателем.
    if (ключ===список) return строки
    список=ключ
    const открыто=с.строки.length-ранних
    $('opened').textContent=открыто+' / '+(открыто+с.закрыто.length)
    вкладки.forEach((к,i)=>{
      к.setAttribute('aria-selected',i===Number(позже))
      к.tabIndex=i===Number(позже)?0:-1
    })
    const место=$('rows')
    место.replaceChildren()
    место.scrollTop=0
    место.setAttribute('aria-labelledby',вкладки[Number(позже)].id)
    место.classList.toggle('later',позже)
    место.style.setProperty('--count',строки.length)
    $('legend').hidden=!строки.length
    ряды=строки.map((x,i)=>строка(x,i+(позже?ранних:0)))
    if (позже && с.закрыто.length) {
      // Закрытое свойство существует здесь только как число. Его имени нет
      // ни в подписи, ни в атрибутах, ни в обработчиках ввода.
      const замки=document.createElement('section')
      замки.className=с.закрыто.length<=4?'locks few':'locks'
      замки.innerHTML='<div class="next"><span>Следующее открытие · уровень '+с.закрыто[0]+'</span>'+
        '<button aria-haspopup="dialog" id="path">Рост класса ›</button></div><div class="seals">'+
        с.закрыто.map(n=>'<div class="seal"><svg class="line" aria-hidden="true"><use href="#lock"/></svg>'+
          '<b>?</b><span>Уровень '+n+'</span></div>').join('')+'</div>'
      место.append(замки)
      $('path').onclick=открытьРост
    }
    return строки
  }
  function вкладка(индекс) {
    стоп()
    позже=индекс===1
    вывод()
    вкладки[индекс].focus({preventScroll:true})
  }
  вкладки.forEach((к,i)=>{
    к.onclick=()=>вкладка(i)
    к.onkeydown=e=>{
      if(e.altKey||e.ctrlKey||e.metaKey||!['ArrowLeft','ArrowRight','Home','End'].includes(e.key))return
      e.preventDefault()
      вкладка(e.key==='Home'?0:e.key==='End'?1:1-i)
    }
  })
  function вывод(сообщение='') {
    const с=герой.снимок()
    for (const к of кнопки) {
      к.setAttribute('aria-pressed',к.dataset.class===с.класс)
      к.classList.toggle('pending',с.черновики.includes(к.dataset.class))
    }
    $('gold').textContent=с.золото
    $('subtitle').textContent=с.класс+' · Уровень '+с.уровень
    $('role').textContent=с.класс==='Рыцарь'?'Защита':'Быстрые удары'
    $('levelHint').textContent=с.уровень===100?'Высший уровень':'Предел уровня · '+с.предел
    const оружие=с.история.find(x=>x.активен)
    $('activeWeapon').textContent=оружие.вид
    $('weaponXP').textContent='Ранг '+оружие.ранг+' · '+оружие.опыт+' опыта'
    $('weapon').setAttribute('aria-label','Владение оружием · '+оружие.вид+', ранг '+оружие.ранг)
    $('remaining').innerHTML='Свободно <b>'+с.свободно+'</b> из '+с.всего
    раздел(с).forEach((х,i)=>{
      const {ряд,дать,убрать}=ряды[i]
      ряд.classList.toggle('changed',х.добавка>0)
      ряд.dataset.hint=х.подсказка
      // Когда обе кнопки недоступны, пояснение всё ещё можно прочитать по Tab.
      ряд.tabIndex=!с.свободно && !х.добавка?0:-1
      ряд.querySelector('.name p').textContent=х.итог?х.эффект:'1 очко → '+х.шаг
      const значения=[х.основа,х.владение,х.вложено+х.добавка,х.итог]
      const имена=['От класса','От владения','Вложено','Итог']
      значения.forEach((n,j)=>{
        const ячейка=ряд.children[j+1]
        if (j===2 && х.добавка) ячейка.innerHTML=(х.вложено||'')+'<span class="gain">+'+х.добавка+'</span>'
        else ячейка.textContent=j===3?n:n||'—'
        ячейка.setAttribute('aria-label',имена[j]+' '+n)
      })
      дать.setAttribute('aria-description',с.свободно?'За одно очко · '+х.шаг:'Нет свободных очков')
      убрать.setAttribute('aria-description',х.добавка?'Вернуть одно очко':'Можно убрать только новые очки')
      for (const [к,доступ] of [[дать,с.свободно>0],[убрать,х.добавка>0]]) {
        к.setAttribute('aria-disabled',!доступ)
        к.tabIndex=доступ?0:-1
      }
    })
    $('confirm').disabled=$('cancel').disabled=!с.новых
    $('notice').classList.toggle('good',!!сообщение)
    $('notice').textContent=сообщение || (с.новых?'Выбрано · '+очки(с.новых):
      !ряды.length?'Получайте опыт в походах этим классом.':
      с.свободно?'Удерживайте «+», чтобы вложить несколько очков.':'Все очки вложены. Вернуть их можно у наставника.')
  }
  function стоп() {
    повтор.стоп()
    const старое=нажатие
    нажатие=null
    if (старое?.id!=null && старое.кнопка.hasPointerCapture(старое.id))
      старое.кнопка.releasePointerCapture(старое.id)
  }
  function управление(кнопка,имя,d) {
    const доступ=()=>!окно.open && кнопка.isConnected && кнопка.getAttribute('aria-disabled')==='false'
    function один() {
      if (!доступ() || !герой.шаг(имя,d)) return false
      вывод()
      return доступ()
    }
    function начать(ввод) {
      стоп()
      if (!доступ()) return
      нажатие={кнопка,...ввод}
      if (!один()) return стоп()
      повтор.начать(()=>{
        if (нажатие?.кнопка!==кнопка || !один()) {стоп(); return false}
        return true
      })
    }
    кнопка.addEventListener('pointerdown',e=>{
      if (!e.isPrimary || e.button!==0 || !доступ()) return
      e.preventDefault()
      кнопка.focus({preventScroll:true})
      кнопка.setPointerCapture(e.pointerId)
      начать({id:e.pointerId})
    })
    кнопка.addEventListener('lostpointercapture',e=>{
      if (нажатие?.кнопка===кнопка && нажатие.id===e.pointerId) стоп()
    })
    кнопка.addEventListener('keydown',e=>{
      if (!['Enter',' '].includes(e.key)) return
      e.preventDefault()
      if (!e.repeat) начать({клавиша:e.key})
    })
    кнопка.addEventListener('click',e=>{
      // Виртуальное нажатие от программы чтения с экрана.
      if (e.detail===0 && !нажатие) один()
    })
    кнопка.addEventListener('blur',стоп)
  }
  document.addEventListener('pointermove',e=>{
    if (нажатие?.id!==e.pointerId) return
    const r=нажатие.кнопка.getBoundingClientRect()
    if (!(e.buttons&1)||e.clientX<r.left||e.clientX>=r.right||e.clientY<r.top||e.clientY>=r.bottom) стоп()
  },true)
  document.addEventListener('pointerdown',стоп,true)
  for (const событие of ['pointerup','pointercancel','contextmenu','wheel','visibilitychange','scroll'])
    document.addEventListener(событие,стоп,true)
  for (const событие of ['blur','pagehide','hashchange','resize']) window.addEventListener(событие,стоп)
  window.addEventListener('keyup',e=>{if (нажатие?.клавиша===e.key) стоп()},true)
  // В фазе захвата на window ещё видно пояснение. Общий обработчик на
  // document скроет его сам. Лишь отдельный следующий Esc отменяет очки.
  window.addEventListener('keydown',e=>{
    if (e.key!=='Escape' || окно.open || e.repeat) return
    стоп()
    if ($('guildHint')) {
      e.preventDefault()
      return
    }
    if (герой.отменить()) вывод('Изменения отменены.')
  },true)
  for (const к of кнопки) к.onclick=()=>{
    стоп()
    if (!окно.open && герой.сменить(к.dataset.class)) {
      $('content').replaceChildren()
      вывод()
    }
  }
  $('cancel').onclick=()=>{
    стоп()
    if (герой.отменить()) вывод('Изменения отменены.')
    кнопки.find(x=>x.getAttribute('aria-pressed')==='true').focus()
  }

  // В длинном подтверждении можно дойти до прокрутки даже без мыши.
  function прокрутка() {
    const текст=$('content')
    текст.tabIndex=окно.open && текст.scrollHeight>текст.clientHeight?0:-1
  }
  $('content').addEventListener('keydown',e=>{
    if (e.target!==e.currentTarget || e.altKey || e.ctrlKey || e.metaKey) return
    const блок=e.currentTarget, шаг=блок.clientHeight-32
    const сдвиг={PageUp:-шаг,PageDown:шаг,Home:-блок.scrollHeight,End:блок.scrollHeight,ArrowUp:-42,ArrowDown:42}
    if (!Object.hasOwn(сдвиг,e.key)) return
    e.preventDefault()
    блок.scrollTop+=сдвиг[e.key]
  })
  new ResizeObserver(прокрутка).observe($('content'))
  $('content').addEventListener('toggle',прокрутка,true)
  function диалог(вид,заголовок,тело,действие='',назад='Отмена') {
    стоп()
    режим=вид
    окно.dataset.kind=вид
    окно.classList.toggle('gl-compare',вид==='рост')
    const сброс=вид==='оплата'||вид==='наставник'
    $('back').classList.toggle('gl-primary',сброс)
    $('accept').classList.toggle('gl-primary',!сброс)
    $('dialogTitle').textContent=заголовок
    $('content').innerHTML=тело
    $('actions').hidden=!действие
    $('accept').textContent=действие
    $('back').textContent=назад
    if (!окно.open) окно.showModal()
    if (действие && вид!=='рост') $('back').focus({preventScroll:true})
    $('content').scrollTop=0
    прокрутка()
  }
  function открытьРост(e) {
    const с=герой.снимок()
    цель=e.currentTarget.id==='path'?с.закрыто[0]:с.уровень<20?20:Math.min(100,с.уровень+1)
    рост()
  }
  $('level').onclick=открытьРост
  function цельРоста() {
    const с=герой.снимок(), нужно=Levels.глава(цель), достигнут=цель<=с.предел
    $('targetLevel').value=цель
    for (const к of окно.querySelectorAll('[data-goal]')) к.setAttribute('aria-pressed',+к.dataset.goal===цель)
    $('forecast').textContent=достигнут?
      'В примере · уровень '+стрелка(с.уровень,цель)+' · +'+очки((цель-с.уровень)*2)+'.':
      'Для уровня '+цель+' пройдите '+(нужно===с.глав+1?'главу '+нужно:'главы '+(с.глав+1)+'–'+нужно)+'. Предел станет '+Levels.предел(нужно)+', уровень останется '+с.уровень+'.'
    $('accept').textContent=достигнут?'Обучить до ур. '+цель:
      нужно===с.глав+1?'Завершить главу '+нужно:'Пройти главы '+(с.глав+1)+'–'+нужно
  }
  function рост() {
    const с=герой.снимок(), максимум=с.уровень===100
    const вехи=[0,3,25,30,35,40,60]
    const совет=максимум?'Достигнут высший уровень.':
      с.предел===с.уровень?'Достигнут предел. Полностью проходите главы, затем набирайте опыт этим классом в походах.':
        'Набирайте опыт в походах этим классом. На уровне '+(с.уровень+1)+' · '+с.следующее+' +1 и 2 свободных очка.'
    const выбор=максимум?'':'<div class="tryLevel"><label for="targetLevel">Проба роста</label>'+
      '<select id="targetLevel" aria-label="Целевой уровень в примере">'+
      Array.from({length:100-с.уровень},(_,i)=>'<option value="'+(с.уровень+i+1)+'">Ур. '+(с.уровень+i+1)+'</option>').join('')+
      '</select>'+[20,60,100].filter(n=>n>с.уровень).map(n=>'<button data-goal="'+n+'" aria-label="Выбрать уровень '+n+'">'+n+'</button>').join('')+
      '</div><p id="forecast" class="hint positive" aria-live="polite"></p>'
    диалог('рост','Рост класса · '+с.класс,
      '<div class="levelState"><b>Уровень '+с.уровень+'</b><span>Пройдено глав · '+с.глав+'</span><span>Предел '+с.предел+'</span></div>'+
      текст(совет)+
      '<div class="curve"><span>Глав</span>'+вехи.map(n=>'<span>'+n+'</span>').join('')+
        '<b>Предел</b>'+вехи.map(n=>'<b>'+Levels.предел(n)+'</b>').join('')+'</div>'+
      '<details><summary tabindex="0">От класса · '+очки(с.всего)+' за уровни</summary>'+
        текст('С уровня 2 за каждый новый уровень растёт одна характеристика и добавляются два свободных очка.')+
        с.строки.filter(x=>x.уровни).map(x=>факт(x.имя,x.старт+' + '+x.уровни+' = '+x.основа)).join('')+
        факт('Получено очков','2 × '+(с.уровень-1)+' = '+с.всего)+'</details>'+выбор,
      максимум?'':'Обучить','Закрыть')
    if (максимум) return
    $('targetLevel').onchange=e=>{цель=Number(e.target.value);цельРоста()}
    for (const к of окно.querySelectorAll('[data-goal]')) к.onclick=()=>{цель=Number(к.dataset.goal);цельРоста()}
    цельРоста()
  }
  function примерРоста() {
    const с=герой.снимок()
    if (цель>с.предел) {
      if (!герой.пройти(Levels.глава(цель))) return
      вывод()
      рост()
      $('back').focus()
      return
    }
    if (!герой.обучить(цель)) return
    окно.close()
    const открытие=герой.снимок().строки.length>с.строки.length
    if (открытие) позже=true
    вывод('Уровень '+цель+' · +'+очки((цель-с.уровень)*2)+'.')
    вкладки[Number(позже)].focus({preventScroll:true})
  }
  $('weapon').onclick=()=>{
    const с=герой.снимок()
    диалог('опыт','Владение оружием',
      текст('Каждые 100 опыта дают ранг. Вклад в характеристики даёт только текущее оружие класса «'+с.класс+'».')+
      с.история.map(x=>'<div class="skill"><span class="'+(x.активен?'active':'')+'">'+x.вид+
        (x.активен?' <span class="current">в руках</span>':'')+'</span><b>Ранг '+x.ранг+' · '+x.опыт+' опыта</b>'+
        '<small>'+Object.entries(x.бонус).map(([k,n])=>k+' +'+n).join(' · ')+'</small></div>').join('')+
      заметка('До следующего ранга · ещё '+с.история.find(x=>x.активен).осталось+' опыта.','positive'))
  }
  $('confirm').onclick=()=>{
    const с=герой.снимок()
    билет=герой.предложить('вложить')
    if (!билет) return
    диалог('очки','Вложить '+очки(с.новых)+'?',
      текст('Арина · '+с.класс+' · Уровень '+с.уровень)+
      с.строки.filter(x=>x.добавка).map(x=>факт(x.имя,сравнение(x.было,x.итог))).join('')+
      факт('Останется свободно',очки(с.свободно))+
      заметка('После подтверждения вернуть вложенные очки можно у наставника за '+с.цена+' золота.'),'Вложить','Назад')
  }
  function наставник(оплата=false) {
    const с=герой.снимок()
    const причина=с.новых?'Сначала примените или отмените изменения.':!с.вложено?'Пока нет вложенных очков.':
      с.цена>с.золото?'Не хватает '+(с.цена-с.золото)+' золота.':''
    билет=оплата?герой.предложить('сбросить'):null
    const титул=с.класс==='Рыцарь'?'Наставник рыцаря':'Наставник мечницы'
    const описание=оплата?'Вернуть все вложенные очки класса «'+с.класс+'» за '+с.цена+' золота?':
      'Верну вложенные очки класса «'+с.класс+'». Уровень и владение оружием сохранятся.'
    диалог(оплата?'оплата':'наставник',оплата?'Подтвердите оплату':титул,
      '<div class="mentor"><div class="face" aria-hidden="true"></div>'+текст(описание)+'</div>'+
      факт('Вложено',причина?очки(с.вложено):сравнение(с.вложено,0))+
      факт('Свободно',причина?очки(с.свободно):сравнение(с.свободно,с.всего))+
      факт('Цена',с.цена+' золота')+
      заметка(причина||'Очки другого класса останутся на месте.',причина?'warn':''),
      причина?'':оплата?'Заплатить '+с.цена:'Вернуть очки',оплата?'Назад':'Отмена')
  }
  $('teacher').onclick=()=>наставник()
  // Кнопки сохраняют место между шагами. Второе нажатие того же жеста
  // не должно выбирать уже другую команду, в том числе при возврате назад.
  окно.addEventListener('keydown',e=>{
    if (e.repeat && ['Enter',' '].includes(e.key)) e.preventDefault()
  })
  $('back').onclick=e=>{
    if (e.detail>1 || !окно.open) return
    герой.закрыть()
    if (режим==='оплата') наставник()
    else окно.close()
  }
  $('accept').onclick=e=>{
    if (e.detail>1 || !окно.open) return
    if (режим==='рост') return примерРоста()
    if (режим==='наставник') return наставник(true)
    if (!герой.подтвердить(билет)) return
    окно.close()
    вывод(режим==='очки'?'Очки вложены.':'Очки возвращены. В казне '+герой.снимок().золото+' золота.')
  }
  вывод()
})()
