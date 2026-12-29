'use strict'

// Небольшие силуэты уникального оружия используют палитру экипировки.
function оружиеКарты(вид) {
  const дерево='stroke="#ad7745" stroke-width="5" stroke-linecap="round"'
  const грань='fill="url(#silver)" stroke="#fff3cd" stroke-width="1.5"'
  const золото='fill="url(#gold)" stroke="#fbd496" stroke-width="1"'
  const камень='<path d="M0 -7 5 0 0 7 -5 0Z" fill="url(#stone)" stroke="#ffe2ab"/>'
  const формы={
    'клинок':'<path d="M-3 28V12L-11 0 -7 -21 0 -37 8 -20 11 0 3 12V28Z" '+грань+'/><path d="M0 -31 5 -10 0 6 -6 -10Z" fill="currentColor"/><path d="M-19 0 -7 8 7 8 19 0 14 12 3 15 0 33 -4 15 -14 12Z" '+золото+'/><g transform="translate(0 11)">'+камень+'</g>',
    'копьё':'<path d="M0 -11V36" '+дерево+'/><path d="M0 -40 10 -16 0 -4 -10 -16Z" '+грань+'/><path d="M0 -33 5 -16 0 -9 -5 -16Z" fill="currentColor"/><path d="M-10 -7 0 -3 10 -7 3 1 -3 1Z" '+золото+'/>',
    'арбалет':'<path d="M-29 -2 0 19 29 -2" stroke="#fff4e0" fill="none" stroke-width="2"/><path d="M0 31V-24" '+дерево+'/><path d="M-32 4Q0 -35 32 4L29 -9Q0 -34 -29 -9Z" '+золото+'/><path d="M-2 10V-22L-7 -20 0 -36 7 -20 2 -22V10Z" '+грань+'/>'+камень,
    'сабля':'<path d="M-4 14Q6 -8 -9 -35Q19 -14 4 14Z" '+грань+'/><path d="M-13 6Q-2 16 15 5L9 16 -1 16 -5 33 -10 32 -6 15Z" '+золото+'/><g transform="translate(0 12)">'+камень+'</g>',
    'лук':'<path d="M-32 8 0 25 32 8" stroke="#fff2d6" fill="none" stroke-width="2"/><path d="M-34 11Q-24 -22 0 -14Q24 -22 34 11Q22 -15 0 -6Q-22 -15 -34 11Z" '+золото+'/><path d="M-1 27V-16L-7 -14 0 -33 7 -14 1 -16V27Z" '+грань+'/><g transform="translate(0 -10)">'+камень+'</g>',
    'посох':'<path d="M0 -8V33" '+дерево+'/><path d="M-3 30 3 13 0 36Z M-15 -28Q-13 -6 0 -8Q14 -9 15 -28L15 -12 3 -2 0 9 -3 -2 -15 -12Z" '+золото+'/><g transform="translate(0 -21)"><circle r="11" stroke="#ffdfa1" stroke-width="1.6" fill="#382554"/><ellipse rx="18" ry="5" transform="rotate(-25)" stroke="#ffe29d" stroke-width="1.7" fill="none"/>'+камень+'</g>'
  }
  return '<svg class="icon" aria-hidden="true" viewBox="-38 -38 76 76"><g transform="rotate(36)">'+формы[вид]+'</g></svg>'
}

function подсказкиДобычи(окно,доля) {
  const блок=окно.querySelector('#gearTip')
  const контент=блок.querySelector('#tipBody')
  const закрыть=блок.querySelector('#tipClose')
  const маркер=блок.querySelector('#tipAction')
  let текущая=null, закреплена=false, таймаут, возврат=false
  let ожидание, ожидает=null
  const пояснения={
    'Качество':'В прогнозе указаны возможные варианты качества, в находке — качество выданной вещи.',
    'Удар':'Усиливает удары героя по противникам. Значение показано без заточки.',
    'Защита':'Снижает урон, который получает герой. Значение показано без заточки.',
    'По группе':'Дополнительный урон по группе противников.',
    'По боссу':'Дополнительный урон по боссу.',
    'Предел заточки':'До какого уровня можно заточить это оружие.',
  }
  const данные=new WeakMap()
  const вид=к=>к.особая?оружиеКарты(к.вид):illustration(к.слот,null,к.качество)
  const рамка=к=>'<span class="relic" style="--edge:'+Smithing.цветаТекста[к.качество]+'">'+вид(к)+'</span>'
  function значок(э,x) {
    const к=Regions.карточка(Smithing,э,x.доля&&!x.экземпляр?{...x,цвет:3}:x)
    return '<button type="button" class="dropIcon" aria-controls="gearTip" aria-expanded="false" aria-label="'+к.имя+' · свойства" data-item="'+x.id+'" data-key="'+(x.экземпляр??'forecast-'+э.n+'-'+x.id)+'">'+рамка(к)+'</button>'
  }

  function привязать() {
    if(!текущая || блок.hidden || закреплена)return
    // До нажатия список неподвижен. Оставляем свободной саму иконку
    // и короткий путь от неё внутрь подсказки.
    const a=текущая.getBoundingClientRect()
    const слева=a.left-16,справа=innerWidth-a.right-16
    блок.style.maxWidth=Math.max(слева,справа)+'px'
    const р=блок.getBoundingClientRect()
    const снаружи=окно.getBoundingClientRect().left-8-р.width
    const x=снаружи>=8?снаружи:справа>=р.width?a.right+8:a.left-8-р.width
    блок.style.left=x+'px'
    const действие=окно.querySelector('[data-wins]').getBoundingClientRect()
    const верх=окно.querySelector('.dismiss').getBoundingClientRect().bottom+3
    const итоги=окно.querySelector('#wins')
    const надИтогом=снаружи<8 && текущая.closest('#pool') && итоги.childElementCount
    const низ=Math.min(innerHeight-8,действие.top-8,надИтогом?итоги.getBoundingClientRect().top-6:Infinity)
    const предел=низ-р.height
    const где=a.top+a.height/2-р.height/2
    блок.style.top=Math.max(предел>=верх?верх:8,Math.min(предел,где))+'px'
  }

  function показатьСтроку(кнопка) {
    // У одной победы бывает несколько находок. Если вся строка
    // помещается, возвращаем в поле зрения и номер, и соседние вещи.
    const строка=кнопка.closest('.win')
    const список=окно.querySelector(закреплена?'.lootList':'#wins')
    const цель=строка && строка.offsetHeight<=список.clientHeight?строка:кнопка
    цель.scrollIntoView({block:'nearest',inline:'nearest'})
  }

  function убрать(вернуть=false) {
    отменитьПоказ()
    clearTimeout(таймаут)
    const кнопка=текущая
    текущая=null
    закреплена=false
    блок.classList.remove('pinned')
    закрыть.hidden=true
    блок.hidden=true
    кнопка?.setAttribute('aria-expanded','false')
    if(вернуть && кнопка?.isConnected && окно.open) {
      возврат=true
      кнопка.focus({preventScroll:true})
      показатьСтроку(кнопка)
      возврат=false
    }
  }

  function отменитьПоказ() {
    clearTimeout(ожидание)
    ожидает=null
  }

  function ждать(к) {
    if(закреплена||возврат||ожидает===к)return
    clearTimeout(таймаут)
    if(текущая===к)return
    if(текущая)убрать()
    отменитьПоказ()
    ожидает=к
    ожидание=setTimeout(()=>{
      if(к.isConnected && !document.hidden)показать(к)
      отменитьПоказ()
    },GuildHints.delay)
  }

  function отложить(e) {
    if(ожидает===e.currentTarget)отменитьПоказ()
    if(!текущая||закреплена)return
    clearTimeout(таймаут)
    таймаут=setTimeout(()=>{if(!закреплена)убрать()},220)
  }

  function показать(кнопка,фиксировать=false) {
    if(!окно.open || возврат || (закреплена && !фиксировать))return
    отменитьПоказ()
    clearTimeout(таймаут)
    if(текущая!==кнопка) {
      текущая?.setAttribute('aria-expanded','false')
      блок.scrollTop=0
    }
    текущая=кнопка
    закреплена=фиксировать
    кнопка.setAttribute('aria-expanded','true')
    const {э,x,шанс}=данные.get(кнопка)
    const к=Regions.карточка(Smithing,э,x.доля&&!x.экземпляр?{...x,цвет:3}:x)
    const прогноз=!!x.доля&&!x.экземпляр
    const рост=прогноз?'<p class="tipNote">Среди этих находок '+доля(x.доля)+' легендарных. За победу · '+доля(x.доля*шанс.число/100)+'.</p>':к.особая?'<p class="tipNote">Сила '+(к.качество===2?'эпического':'легендарного')+' оружия. Только заточка.</p>':''
    const качество=к.особая?'Уникальный · '+к.вид:к.вид
    блок.style.setProperty('--edge',Smithing.цветаТекста[к.качество])
    контент.innerHTML='<div class="tipTop">'+рамка(к)+'<div><span id="itemName">'+к.имя+'</span><small>'+качество+'</small></div></div>'+
      '<div class="tipLine"><span>Качество</span><b>'+(прогноз?'Эпич. / легенд.':['Обычное','Добротное','Редкое','Эпическое','Легендарное'][к.качество])+'</b></div>'+
      к.свойства.map(([поле,v],i)=>'<div class="tipLine"><span>'+поле+'</span><strong>+'+v+(прогноз&&i===0?'…'+(v+6):'')+'</strong></div>').join('')+рост+
      '<div class="tipLine tipOrigin"><span>'+э.метка+' · '+шанс.подпись+'</span><b>'+(шанс.число?доля(шанс.число):'—')+'</b></div>'
    for(const строка of контент.querySelectorAll('.tipLine')){
      const поле=строка.querySelector('span').textContent
      строка.dataset.hint=пояснения[поле]??(x.экземпляр?'Шанс получения этой вещи в указанном бою.':'Шанс получения вещи за одну победу указанного вида.')
      if(закреплена)строка.tabIndex=0
    }
    блок.classList.toggle('pinned',закреплена)
    закрыть.hidden=!закреплена
    маркер.textContent=закреплена?'Карточка закреплена':'Нажмите, чтобы закрепить'
    блок.hidden=false
    if(закреплена) {
      // Теперь карточке принадлежит отдельная колонка. После переноса
      // длинных строк выбранная вещь должна оставаться видимой в списке.
      блок.style.left=блок.style.top=блок.style.maxWidth=''
      показатьСтроку(кнопка)
    }else привязать()
  }

  function заполнить(э,строки,впервые,последние,запуск) {
    const id=закреплена?текущая?.dataset.key:null
    const выдано=new Map(последние.flatMap(бой=>бой.вещи.map(x=>[x.экземпляр,x])))
    const заметка=окно.querySelector('#expired')
    заметка.textContent=''
    убрать()
    const кнопки=[...окно.querySelectorAll('.dropIcon')]
    for(const к of кнопки) {
      const x=выдано.get(к.dataset.key)??строки.find(x=>x.id===к.dataset.item)
      const шанс=x.экземпляр?{подпись:'бой №'+x.номер,число:x.шансВыдачи}
        :впервые && x.первая ? {подпись:'первая победа',число:x.первая}:{подпись:'повтор',число:x.повтор}
      данные.set(к,{э,x,шанс})
      к.addEventListener('pointerenter',e=>{if(e.pointerType!=='touch')ждать(к)})
      к.addEventListener('pointerleave',отложить)
      к.addEventListener('focus',()=>{if(к.matches(':focus-visible'))ждать(к)})
      к.addEventListener('blur',отложить)
      к.addEventListener('click',e=>{
        if(e.detail>1)return
        показать(к,true)
        if(e.detail===0)закрыть.focus({preventScroll:true})
      })
    }
    const была=кнопки.find(к=>к.dataset.key===id)
    if(была)показать(была,true)
    else if(id && запуск) {
      заметка.textContent='Карточка прошлой серии закрыта.'
      запуск.focus({preventScroll:true})
    }
  }
  блок.addEventListener('pointerenter',()=>clearTimeout(таймаут))
  блок.addEventListener('pointerleave',отложить)
  блок.addEventListener('click',e=>{
    if(текущая && !закреплена && !e.target.closest('button'))показать(текущая,true)
  })
  закрыть.addEventListener('click',e=>{e.stopPropagation();убрать(true)})
  // Повторный cancel в одном диалоге браузер может запретить отменять.
  // Обрабатываем Esc до него, удержание не должно закрыть второй слой.
  окно.addEventListener('keydown',e=>{
    if(e.key!=='Escape' || e.isComposing || (!текущая && !e.repeat))return
    e.preventDefault()
    if(!e.repeat)убрать(true)
  })
  окно.addEventListener('cancel',e=>{
    if(!текущая)return
    e.preventDefault()
    убрать(true)
  })
  окно.addEventListener('close',()=>убрать())
  document.addEventListener('visibilitychange',отменитьПоказ)
  window.addEventListener('blur',отменитьПоказ)
  window.addEventListener('resize',привязать)
  окно.addEventListener('scroll',привязать,true)
  return {значок,заполнить}
}
