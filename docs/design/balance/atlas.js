'use strict'

;(() => {
  const снимок=history.state?.world
  const R=Regions, S=Smithing, d=R.добыча(S,Math.random,Math.random,Quality,снимок?.добыча)
  const $=q=>document.querySelector(q), all=q=>[...document.querySelectorAll(q)]
  const поле=(q,v)=>{ $(q).textContent=v }
  const знак=(id,стиль='')=>'<svg class="'+стиль+'" aria-hidden="true"><use href="#'+id+'"/></svg>'
  const доля=p=>p.toLocaleString('ru-RU',{maximumFractionDigits:3})+'%'
  const предмет=(э,строка)=>строка.уникальная?'<span style="color:'+S.цветаТекста[э.особая.качество]+'">'+строка.имя+'</span>':строка.имя
  const окно=$('#loot'), источники=$('#sources'), карточки=подсказкиДобычи(окно,доля)
  const параметры=new URLSearchParams(location.search)
  const пример=параметры.get('n')
  // Для демонстрации первое открытие ставит игрока перед V–40. Ни ссылка
  // на часть, ни просмотр наград не меняют пройденные этапы.
  const вход=/^\d+$/.test(пример)&&Number(пример)<=400?Number(пример):199
  const путь=World.путь(снимок?.n??вход)
  const рубежи=[10,20,30,40], попытки=new Map(), выбор=new Map()
  for(const [n,длина] of снимок?.серии??[])попытки.set(n,d.история({n}).slice(-длина))
  const поздний=()=>['Киль','Буревестник'].includes(Favorite.текущий())
  const части=()=>Favorite.источники(Favorite.текущий())
  const номер=n=>(n-1)%40+1
  const цель=n=>части().filter(x=>x.n===n)
  const вГлаве=г=>части().filter(x=>World.глава(x.n)===г)
  const звезда='<span aria-hidden="true" class="fav">★</span>'
  const метки=г=>{
    const ряд=вГлаве(г)
    return ряд.length?Favorite.текущий()+' · этапы '+[...new Set(ряд.map(x=>номер(x.n)))].join(', '):''
  }
  let текущий=null,камера,таймер=0,послеОкна=null,охрана=0,запись=0
  const этап=()=>текущий>160&&текущий%10===0?R.рубеж(World.глава(текущий).г-5,номер(текущий)):null
  function запомнить(){
    clearTimeout(запись)
    const world={n:путь.число(),вид:камера?.вид(),выбор:[...выбор],
      добыча:d.сохранить(),серии:[...попытки].map(([n,бои])=>[n,бои.length])}
    const hash=текущий?'#'+S.метка(текущий).replace('–','-'):''
    const адрес=location.href.split('#')[0]+hash
    try{history.replaceState({...history.state,world},'',адрес)}
    catch{history.replaceState({...history.state,world},'')}
  }
  function сообщение(заголовок,текст,мс=3100){
    clearTimeout(таймер)
    поле('#reportTitle',заголовок)
    поле('#reportBody',текст)
    $('#report').hidden=false
    таймер=setTimeout(()=>{$('#report').hidden=true},мс)
  }
  function запрет(г){
    if(текущий)обзор()
    сообщение(путь.видно(г.г)?'Глава '+г.рим+' закрыта':'Путь за Кратером скрыт',путь.причина(г.г))
  }
  function шапка(){
    const имя=Favorite.текущий(), откуда=Favorite.откуда()
    const место=текущий?цель(текущий):[]
    $('#back').hidden=!откуда
    $('#back').href=Favorite.ссылка((откуда||'equipment')+'.html')
    поле('#back',откуда==='sets'?'← Комплекты':'← Снаряжение')
    $('#mapTitle').hidden=!!текущий||!!откуда
    $('#toMap').hidden=!текущий
    $('#target').hidden=!имя
    поле('#favoriteName',имя)
    поле('#currentPart',место.length?S.метка(текущий)+' · '+место.map(x=>x.имя).join(', '):'')
    $('#sourcesOpen').dataset.hint=поздний()?'Где открывается шанс на легендарное качество для каждой части':'Где можно найти каждую часть комплекта'
    $('#clearFavorite').setAttribute('aria-label','Снять звезду с комплекта «'+имя+'»')
    const г=World.глава(текущий)
    поле('#journey',г?г.рим+' · '+г.имя+' · '+путь.счёт(г.г)+'/40':
      'Пройдено глав · '+Math.floor(путь.число()/40)+' из 10')
    $('#journey').hidden=!!имя
    const далее=путь.число()+1
    $('#advance').hidden=!г||далее>400
    if(г&&далее<=400)поле('#advance',(далее===текущий?'Пройти ':'К этапу ')+S.метка(далее))
  }
  $('#back').addEventListener('click',e=>{
    if(!Favorite.откуда()||e.ctrlKey||e.metaKey||e.shiftKey||e.altKey)return
    e.preventDefault()
    запомнить()
    Favorite.вернуться()
  })
  function обзор({разведка=false,весь=false,фокус=false}={}){
    const г=путь.цель(),n=путь.счёт(г.г)
    текущий=null
    $('#report').hidden=true
    $('#overview').hidden=false
    $('.card').hidden=$('#trail').hidden=true
    $('#atlas').classList.remove('in-chapter')
    поле('#currentChapter','Глава '+г.рим)
    поле('#currentName',г.имя)
    $('#enter').setAttribute('aria-label','Войти · '+г.имя)
    поле('#progressLabel',n===40?'Все главы пройдены':n===39?'Последний рубеж':'Пройдено этапов')
    поле('#progressText',n+' из 40')
    all('#progressTrack i').forEach((b,i)=>b.style.setProperty('--done',Math.min(10,Math.max(0,n-i*10))*10+'%'))
    поле('#march',n===40?'К главе X':(n===39?'Пройти ':'К этапу ')+S.метка(путь.число()+1))
    шапка()
    if(камера)камера.обзор({разведка,весь,фокус})
    if(разведка)сообщение('Дикие земли','Разведчики нашли тропу к фьордам за Кратером.',6500)
    запомнить()
  }
  const ближний=г=>(г.г-1)*40+Math.min(40,путь.счёт(г.г)+1)
  function войти(г,n=выбор.get(г.г)??ближний(г),мгновенно=false){
    if(!г||окно.open||источники.open||World.глава(n)!==г)return
    if(!путь.вход(г.г))return запрет(г)
    $('#report').hidden=true
    $('#overview').hidden=true
    $('.card').hidden=$('#trail').hidden=false
    $('#atlas').classList.add('in-chapter')
    поле('#chapter','Глава '+г.рим)
    поле('#area',г.имя)
    $('#party').innerHTML=знак('crew')+(г.мест===1?'Основатель':'До '+г.мест+' героев')
    const список=вГлаве(г)
    $('#steps').replaceChildren(...рубежи.map(m=>{
      const к=document.createElement('button')
      const адрес=(г.г-1)*40+m, особая=R.список[г.г-5]
      const поиск=особая?.на===m
      const вещи=список.filter(x=>Math.ceil(номер(x.n)/10)===m/10)
      к.dataset.n=m
      к.innerHTML=(вещи.length?звезда:'')+m+(поиск?знак('star','star'):'')
      const точка=г.г>=5?R.рубеж(г.г-5,m).имя:'Рубеж '+m
      к.dataset.hint=[точка,поиск?особая.оружие:'',...вещи.map(x=>номер(x.n)+' · '+x.имя)].filter(Boolean).join(' · ')
      к.setAttribute('aria-label',S.метка(адрес)+' · '+к.dataset.hint)
      return к
    }))
    открытьЭтап(n)
    камера.глава(г,мгновенно)
    $('#toMap').focus({preventScroll:true})
  }
  function тропа(n){
    const первый=Math.floor((n-1)/10)*10+1
    const шаги=Array.from({length:10},(_,i)=>{
      const m=первый+i,b=document.createElement('button')
      const вещи=цель(m)
      b.dataset.point=m
      b.dataset.state=m<=путь.число()?'done':m===путь.число()+1?'next':'ahead'
      b.setAttribute('aria-pressed',String(m===n))
      b.setAttribute('aria-label','Этап '+S.метка(m)+(m<=путь.число()?' · пройден':m===путь.число()+1?' · следующий':' · впереди'))
      b.innerHTML=номер(m)+(вещи.length?звезда:'')
      b.dataset.hint=[b.getAttribute('aria-label'),...вещи.map(x=>x.имя)].join(' · ')
      b.onclick=()=>{открытьЭтап(m);$('#trail [aria-pressed=true]').focus({preventScroll:true})}
      return b
    })
    $('#trail').replaceChildren(...шаги)
  }
  function открытьЭтап(n){
    const г=World.глава(n)
    if(!г||!путь.вход(г.г))return
    текущий=n
    выбор.set(г.г,n)
    const э=этап(), вещи=цель(n).map(x=>x.имя).join(', ')
    шапка()
    тропа(n)
    all('#steps button').forEach(b=>b.setAttribute('aria-pressed',String(+b.dataset.n===Math.ceil(номер(n)/10)*10)))
    $('#plan').open=false
    $('#plan').hidden=$('#open').hidden=!э
    $('#allParts').hidden=!!э||!Favorite.текущий()
    if(э){
      поле('#site',э.имя)
      поле('#type',n%20?'Мини-босс':'Элитный босс')
      поле('#signal',э.сигнал)
      поле('#tip',э.решение)
      награда(э)
    }else{
      поле('#site','Этап '+S.метка(n))
      поле('#type',n%10?'Обычный этап':n%20?'Мини-босс':'Элитный босс')
      поле('#signal',вещи?(поздний()?'С этого этапа доступно легендарное качество.':'Здесь можно найти часть комплекта.')+' Находка не гарантирована.':
        n<=путь.число()?'Путь уже пройден.':n===путь.число()+1?'Отряд готов к следующему бою.':'Сначала пройдите '+S.метка(n-1)+'.')
      поле('#prize',вещи?Favorite.текущий():'Следующий рубеж')
      поле('#special',вещи||S.метка(Math.ceil(n/10)*10))
    }
    запомнить()
  }
  function дальше(итог){
    if(!итог)return
    if(итог.финал){
      обзор({разведка:итог.разведка,весь:true})
      $('#march').focus({preventScroll:true})
      if(!итог.разведка)сообщение('Глава '+World.глава(итог.этап).рим+' пройдена',
        итог.следующий?'Открыта следующая земля · '+путь.цель().имя:'Путь пройден. Можно вернуться в любую главу.')
    }else{
      открытьЭтап(итог.следующий)
      камера.отметить()
    }
  }
  function пройти(n,e){
    if(e.detail>1||performance.now()<охрана||окно.open||источники.open)return
    const итог=путь.победа(n)
    if(!итог)return
    охрана=performance.now()+(итог.разведка?2150:340)
    if(n>160&&n%10===0){
      const э=R.рубеж(World.глава(n).г-5,номер(n))
      попытки.set(n,d.выиграть(э,1))
    }
    дальше(итог)
  }
  $('#enter').onclick=e=>{if(e.detail<2&&performance.now()>=охрана)войти(путь.цель(),ближний(путь.цель()))}
  $('#march').onclick=e=>{
    if(текущий||e.detail>1||performance.now()<охрана)return
    const n=путь.число()+1
    if(n<=400&&n%40===0)пройти(n,e)
    else войти(путь.цель(),Math.min(400,n))
  }
  $('#advance').onclick=e=>{
    if(!текущий||e.detail>1||performance.now()<охрана)return
    const n=путь.число()+1
    if(n===текущий)пройти(n,e)
    else войти(путь.цель(),n)
  }
  const назад=весь=>обзор({весь,фокус:true})
  $('#toMap').onclick=()=>назад(false)
  document.addEventListener('keydown',e=>{
    if(e.defaultPrevented||окно.open||источники.open||e.repeat)return
    if(e.key==='Escape'){
      if(!$('#report').hidden)$('#report').hidden=true
      else if(текущий)назад(false)
      else камера.обзор({весь:true})
    }
  })
  function награда(э) {
    const был=d.история(э).length>0
    const у=э.особая
    const вещь=цель(э.n).length&&поздний()?d.строки(э)[0]:null
    if(вещь?.доля) {
      const шанс=вещь.доля*(был?вещь.повтор:вещь.первая)/100
      поле('#prize',(был?'Повтор':'Первая победа')+' · легендарное качество '+доля(шанс))
      поле('#special',э.приз)
    } else if(у) {
      const вид=э.тип
      поле('#prize',(вид==='сабля'?'Уникальная ':'Уникальный ')+вид+' · '+доля(d.строки(э).at(-1).повтор))
      $('#special').innerHTML=знак('star')+предмет(э,{уникальная:true,имя:у.имя})
    } else {
      поле('#prize',был?'Повторная победа · 15%':'Первая победа · 100%')
      поле('#special',э.приз)
    }
  }
  $('#steps').addEventListener('click',e=>{
    const к=e.target.closest('button')
    if(к&&текущий)открытьЭтап((World.глава(текущий).г-1)*40+Number(к.dataset.n))
  })
  $('#steps').addEventListener('keydown',e=>{
    if(!['ArrowLeft','ArrowRight'].includes(e.key))return
    e.preventDefault()
    const шаги=all('#steps button')
    const i=(шаги.indexOf(e.target)+(e.key==='ArrowRight'?1:-1)+шаги.length)%шаги.length
    шаги[i].focus()
    шаги[i].click()
  })
  function список(э,запуск=null){
    const строки=d.строки(э), бои=d.история(э)
    const впервые=бои.length===0
    поле('#heading','Добыча · '+э.метка)
    $('#once').classList.toggle('now',впервые)
    $('#again').classList.toggle('now',!впервые)
    const колонка=(v,теперь)=>'<td class="'+(v?(теперь?'now':''):'off')+'">'+(v?доля(v):'—')+'</td>'
    $('#pool').innerHTML=строки.map(x=>'<tr><td><div class="dropLine">'+карточки.значок(э,x)+'<span>'+(x.уникальная?знак('star'):'')+предмет(э,x)+'</span></div></td>'+колонка(x.первая,впервые)+колонка(x.повтор,!впервые)+'</tr>').join('')
    const у=э.особая
    $('#odds').hidden=!у
    if(у) поле('#odds',строки.at(-1).повтор===у.шанс/100
      ? 'Первая копия найдена. Следующая · '+доля(у.шанс/100)
      : 'До первой находки '+доля(строки.at(-1).первая)+', затем '+доля(у.шанс/100))
    const последние=попытки.get(э.n)??[]
    поле('#count','Побед · '+бои.length)
    поле('#result',впервые?'Проба наград':'Находок за серию · '+последние.flatMap(x=>x.вещи).length)
    $('#wins').innerHTML=последние.map(x=>'<div class="win"><i>№'+x.номер+'</i><span>'+(x.вещи.map(v=>'<span class="found">'+карточки.значок(э,v)+предмет(э,v)+'</span>').join(' ')||'Без вещей')+'</span></div>').join('')
    $('#wins').scrollTop=0
    const доступ=путь.доступен(э.n)
    for(const к of all('[data-wins]'))к.disabled=!доступ
    if(!доступ)поле('#result','Для боя пройдите '+S.метка(э.n-1))
    карточки.заполнить(э,строки,впервые,последние,запуск)
    награда(э)
  }
  $('#open').addEventListener('click',e=>{
    if(e.detail>1||окно.open||!этап())return
    список(этап())
    окно.showModal()
    $('#loot .dismiss').focus()
  })
  for(const к of all('[data-wins]')) к.addEventListener('click',e=>{
    if(e.detail>1||!окно.open||!этап()||!путь.доступен(текущий))return
    const э=этап()
    попытки.set(э.n,d.выиграть(э,Number(к.dataset.wins)))
    const итог=путь.победа(э.n)
    if(итог)послеОкна=итог
    запомнить()
    список(э,к)
    if(послеОкна?.разведка)поле('#result','Кратер пройден · путь за горы открыт')
  })
  bindGuildBackdrop(окно,окно,()=>окно.open,()=>окно.close())
  $('#loot .dismiss').onclick=()=>окно.close()
  окно.addEventListener('close',()=>{
    if(окно.open)return
    if(послеОкна){
      дальше(послеОкна)
      if(!послеОкна.финал)$('#advance').focus()
      послеОкна=null
    }else $('#open').focus()
  })
  document.addEventListener('keydown',e=>{if(e.repeat&&(e.key==='Enter'||e.key===' '))e.preventDefault()})
  bindGuildDialog(источники,()=>$('#sourcesOpen'))
  function показатьИсточники(n=текущий){
    const ряд=части()
    if(!ряд.length)return
    поле('#sourceTitle','★ '+Favorite.текущий()+' · '+ряд.length+' частей')
    поле('#sourceNote',поздний()?'С этих этапов вещи для указанных мест могут выпасть в легендарном качестве. Находка не гарантирована.':'Этапы, где можно найти часть комплекта. Находка не гарантирована.')
    $('#parts').replaceChildren(...ряд.map(x=>{
      const г=World.глава(x.n),вход=путь.вход(г.г),видно=путь.видно(г.г)
      const строка=document.createElement('button')
      строка.dataset.stage=x.n
      if(x.n===n)строка.setAttribute('aria-current','step')
      строка.setAttribute('aria-disabled',String(!вход))
      const место=GearPath.места[x.слот]
      const подпись=место.startsWith(x.имя)?место:x.имя+' · '+место
      const вид=вход?x.n%10?'Обычный этап':'Рубеж':видно?'После '+S.метка(40*(г.г-1)):'После V–40'
      строка.innerHTML='<b>'+(видно?S.метка(x.n):'Туман')+'</b><strong>'+подпись+'</strong><span>'+вид+'</span>'
      строка.dataset.hint=вход?г.имя+' · '+S.метка(x.n):путь.причина(г.г)
      строка.onclick=()=>{
        if(!путь.вход(г.г))return
        источники.close()
        войти(г,x.n)
        источники.addEventListener('close',()=>$('#trail [aria-pressed=true]')?.focus({preventScroll:true}),{once:true})
      }
      return строка
    }))
    источники.showModal()
    $('#parts [aria-current]')?.scrollIntoView({block:'nearest'})
  }
  for(const к of [$('#sourcesOpen'),$('#allParts')])к.onclick=()=>показатьИсточники()
  $('#clearFavorite').onclick=()=>{
    Favorite.выбрать('')
    const b=Favorite.откуда()?'#back':текущий?'#toMap':'#enter'
    $(b).focus({preventScroll:true})
  }
  window.addEventListener('favoritechange',()=>{
    if(источники.open)источники.close()
    камера.отметить()
    if(текущий)войти(World.глава(текущий),текущий,true)
    else шапка()
  })

  function поАдресу(n){
    const г=World.глава(n)
    if(!г)return
    if(!путь.вход(г.г)){
      запрет(г)
      запомнить()
      return
    }
    войти(г,n,true)
    if(этап()&&!Favorite.откуда()&&!параметры.has('favorite')&&параметры.get('loot')==='1')$('#open').click()
  }
  const начало=World.адрес(location.hash)
  if(снимок?.выбор)for(const [г,n] of снимок.выбор)if(World.глава(n)?.г===г)выбор.set(г,n)
  шапка()
  камера=worldCamera($('#terrain'),{путь,войти,назад,запрет,изображение:'sketches/art/world.png',метки,
    сцена:снимок?.вид,сохранить:()=>{clearTimeout(запись);запись=setTimeout(запомнить,140)}})
  if(начало&&путь.вход(World.глава(начало).г))поАдресу(начало)
  else {
    обзор()
    if(начало)поАдресу(начало)
  }
  window.addEventListener('hashchange',()=>{
    if(окно.open)окно.close()
    if(источники.open)источники.close()
    const n=World.адрес(location.hash)
    if(n)поАдресу(n)
    else обзор()
  })
})()
