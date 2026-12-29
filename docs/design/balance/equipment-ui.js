'use strict'

;((E,A) => {
  const $=s=>document.querySelector(s), все=s=>[...document.querySelectorAll(s)]
  const мир=E.шкаф(), узко=matchMedia('(max-width:1079px)')
  let данные=мир.снимок(), фильтр=null, выбор=мир.сравнить(данные.сумка[0].id), итог=null
  const параметры=new URLSearchParams(location.search)
  const названия=[...A.места]
  названия[8]='Лев. рука'
  названия[10]='Плечи'
  const качества=['Обычное','Добротное','Редкое','Эпическое','Легендарное']
  const коды={булава:'mace',топор:'hatchet',кинжал:'blade',жезл:'wand',посох:'staff',лук:'arch',колчан:'quiver','парирующий клинок':'blade'}
  const окончание={булава:'булаву',печать:'печать',брошь:'брошь',реликвия:'реликвию'}
  const подпись=x=>x.вид==='наплечники'?'Плечи':x.вид[0].toUpperCase()+x.вид.slice(1)
  const имя=x=>подпись(x)+(x.заточка?' +'+x.заточка:'')
  const можно=x=>A.проверить(x,E.класс).можно
  const знак=(x,число=false)=>{
    const вид=коды[x.вид]?'<svg aria-hidden="true" class="icon" viewBox="-38 -38 76 76"><use transform="rotate(36)" href="#'+коды[x.вид]+'"/></svg>':
      illustration(x.вид==='фокус'?15:x.слот,x.набор==='Киль'?0:x.набор?1:null,x.качество)
    return '<span class="glyph q'+x.качество+'">'+вид+
      (число&&x.заточка?'<b>+'+x.заточка+'</b>':'')+(!можно(x)?'<i aria-hidden="true">×</i>':'')+'</span>'
  }
  const найдено=id=>[...данные.надето,...данные.сумка].find(x=>x.id===id)
  const надпись=x=>имя(x)+' · '+качества[x.качество]+(x.материал?' · '+x.материал:'')+(x.набор?' · '+x.набор:'')+(!можно(x)?' · не подходит':'')
  function место(x) {
    return E.тип(x.слот)===12 && E.тип(фильтр)===12 ? фильтр : x.слот
  }
  function вещи() {
    return данные.сумка.filter(x=>(фильтр===null||E.тип(x.слот)===E.тип(фильтр))&&(!$('#allowed').checked||можно(x)))
  }
  function панель(имя) {
    $('main').dataset.pane=имя
    все('#switch button').forEach(b=>b.setAttribute('aria-pressed',String(b.dataset.pane===имя)))
    if (узко.matches) убрать()
    кнопкаДействия()
  }
  function одежда() {
    for(const [id,места] of [['#left',[4,10,1,6,9,2,5,3]],['#right',[7,11,0,8,12,13,14,15]]]){
      $(id).innerHTML=места.map(k=>{
        const x=данные.надето[k]
        return '<button class="slot" data-slot="'+k+'" data-item="'+x.id+'" aria-label="'+
          A.места[k]+' · '+надпись(x)+'">'+знак(x)+'<small>'+названия[k]+'</small></button>'
      }).join('')
    }
  }
  function сумка() {
    const список=вещи()
    $('#reset').textContent=фильтр===null?'Все места':названия[фильтр]+'  ×'
    $('#reset').disabled=фильтр===null
    $('#count').textContent=список.length+' из '+данные.сумка.length
    $('#grid').innerHTML=список.map(x=>'<button class="slot" data-item="'+x.id+'" aria-label="'+надпись(x)+'">'+
      знак(x,true)+'<small>'+подпись(x)+'</small></button>').join('') || '<p>Нет подходящих вещей для этого места.</p>'
    $('#grid').scrollTop=0
  }
  function подсветка(){
    все('#wear .slot').forEach(b=>b.setAttribute('aria-pressed',String(+b.dataset.slot===(выбор?.слот??итог?.слот??фильтр))))
    все('#bag .slot').forEach(b=>b.setAttribute('aria-pressed',String(b.dataset.item===выбор?.вещь.id)))
    все('#finger button').forEach(b=>b.setAttribute('aria-pressed',String(+b.dataset.ring===выбор?.слот)))
  }
  const вопросы={
    ...A.свойства,Сила:'Усиливает базовый удар и лечение героя.',
    Здоровье:'Сколько урона может выдержать герой до потери сознания.',
    'По группе':'Бонус к урону, пока на поле не меньше двух противников.',
    'По боссу':'Бонус к урону по боссу. Считается отдельно от урона по группе.',
    Защита:'Бонус комплекта к защите Арины. Действуют все собранные пороги.'
  }
  const пояснить=имя=>' data-hint="'+вопросы[имя]+'"'
  const коротко=имя=>имя==='Сопротивление магии'?'<span class="long">Сопротивление магии</span><span class="brief">Маг. защита</span>':имя
  const цвет=n=>n>0?'plus':n<0?'minus':''
  const сумма=n=>n>0?'+'+n:n<0?'−'+(-n):'0'
  const ярлык=(набор,слот)=>{
    if(!набор)return 'Вне комплекта'
    const n=Favorite.источники(набор).find(x=>E.тип(x.слот)===E.тип(слот))?.n
    return '<button data-set-name="'+набор+'" data-set-count="'+(данные.наборы[набор]??0)+'"'+
      (n?' data-set-source="'+n+'"':'')+'>'+набор+'</button>'
  }
  function свойство(имя,v,дельта=0){
    return '<div class="stat '+цвет(дельта)+'" tabindex="0"'+пояснить(имя)+'><span>'+коротко(имя)+
      '</span><b>'+(v?'+'+v:дельта<0?'0':'—')+'</b></div>'
  }
  const свойства=x=>[x.основа,...x.доп].map(y=>свойство(y.имя,y.значение)).join('')
  function пара(x,заголовок,правая,строки){
    const свойстваПары=строки.map(y=>свойство(y.имя,правая?y.после:y.до,правая?y.после-y.до:0)).join('')
    return '<div class="card q'+x.качество+'"><div class="from">'+заголовок+'</div>'+
      '<button data-item="'+x.id+'" aria-label="'+надпись(x)+'">'+знак(x)+'</button><h3>'+имя(x)+'</h3>'+
      '<small>'+качества[x.качество]+(x.материал?' · '+x.материал:'')+'</small>'+
      '<div class="spec">'+свойстваПары+'</div><p>'+ярлык(x.набор,x.слот)+'</p></div>'
  }
  const расчёт='Пробная оценка. Здоровье даёт по 1 баллу за единицу, остальные характеристики и бонусы комплектов по 5. Учитываются только меняющиеся пороги. Это ориентир для сравнения, исход боя зависит от цели и класса.'
  function оценка(п){
    const x=E.сравнение(п)
    if(!x)return ''
    const объяснение=расчёт+'\nБыло '+x.до.основа+' за вещь и '+x.до.комплекты+' за комплект. Станет '+x.после.основа+' и '+x.после.комплекты+'.'
    const шкала=y=>Math.round(y.итог/Math.max(1,x.до.итог,x.после.итог)*100)
    return '<div class="score" tabindex="0" data-hint="'+объяснение+'">'+
      '<div><b>'+x.до.итог+'</b><i style="--pct:'+шкала(x.до)+'%"></i></div>'+
      '<div><small>Оценка с бонусами</small><b class="'+цвет(x.итог)+'">'+сумма(x.итог)+'</b></div>'+
      '<div><b class="'+цвет(x.итог)+'">'+x.после.итог+'</b><i style="--pct:'+шкала(x.после)+'%"></i></div></div>'
  }
  const строкаБонуса=v=>v.map((a,i)=>a?'+'+a+' '+['по группе','по боссу','к защите'][i]:'').filter(Boolean).join(' · ')
  function пороги(имя,n){
    return SetEffects[имя].map((v,i)=>{
      const порог=2*i+2, есть=n>=порог
      return '<div class="tier '+(есть?'on':'off')+'"><b>'+порог+'</b><span>'+строкаБонуса(v)+
        '</span><small>'+(есть?'✓ Действует':'Ещё '+(порог-n))+'</small></div>'
    }).join('')
  }
  function бонусы(п) {
    return E.сменаПорогов(п).map(x=>{
      const слово=x.получен?(итог?'Добавлено':'Добавится'):(итог?'Снято':'Снимется')
      const значения=x.значения.map((a,i)=>a?'<span tabindex="0"'+пояснить(E.имена[i])+'>'+сумма(x.получен?a:-a)+' '+['по группе','по боссу','к защите'][i]+'</span>':'').filter(Boolean)
      return '<div class="shift '+(x.получен?'plus':'minus')+'"><b>'+ярлык(x.имя)+' · '+x.после+'/8</b>'+
        '<span class="verb">'+слово+'</span><span class="effect">'+значения.join(' · ')+'</span></div>'
    }).join('')
  }
  function кнопкаДействия(){
    const кнопка=$('#put')
    $('#review').disabled=!итог&&!выбор
    $('#review').textContent=итог?'Итог замены':выбор?'Сравнить':'Выберите вещь'
    кнопка.disabled=!итог&&!выбор?.можно
    if(итог)кнопка.textContent='К сумке'
    else if(выбор?.можно)кнопка.textContent='Надеть '+(окончание[выбор.вещь.вид]??выбор.вещь.вид)
    else кнопка.textContent=выбор?'Не подходит':'Выберите вещь'
  }
  function сравнение() {
    const п=выбор??итог
    $('#undo').disabled=!данные.отмена
    $('#finger').hidden=!выбор || E.тип(выбор.слот)!==12
    подсветка()
    $('#outcome').textContent=итог?'✓ '+имя(п.вещь)+' · надето':''
    $('#action').textContent=п?(итог?'Замена выполнена':п.слот===0?'Замена оружия':E.тип(п.слот)===12?'Замена кольца':A.места[п.слот]):'Сравнение'
    кнопкаДействия()
    $('#verdict').innerHTML=оценка(п)
    if(!п){
      $('#comparison').innerHTML='<p>Выберите вещь из сумки, чтобы сравнить её с надетой.</p>'
      $('#effects').innerHTML=''
      return
    }
    const строки=E.свойства(п.прежняя,п.вещь)
    $('#compare').classList.toggle('long-pair',строки.length>=4||!п.можно||!!итог||E.сменаПорогов(п).length>0)
    $('#comparison').innerHTML=пара(п.прежняя,итог?'В сумке':'Надето',false,строки)+
      пара(п.вещь,итог?'Надето':'Выбрано в сумке',true,строки)
    if(!п.можно) {
      const годится=A.классы.filter(x=>A.проверить(п.вещь,x).можно)
      $('#effects').innerHTML='<h3 class="minus">Не подходит рыцарю</h3><p>'+п.причина+'</p><p>Могут носить · '+годится.join(', ')+'</p>'
    }else{
      $('#effects').innerHTML=бонусы(п)
    }
    $('#compare').scrollTop=0
  }
  const подсказка=$('#itemTip'), лист=$('#totals')
  let таймер=0, источник=null, закреплено=false, блокировать=false
  let стопНаведения=false, точка=null
  function убрать(вернуть=false) {
    clearTimeout(таймер)
    if(вернуть)стопНаведения=true
    const узел=источник
    источник=null
    закреплено=false
    подсказка.hidden=true
    узел?.removeAttribute('aria-expanded')
    if (вернуть && узел?.isConnected && узел.offsetWidth) {
      блокировать=true
      узел.focus({preventScroll:true})
      блокировать=false
    }
  }
  function поставить(){
    if(!источник?.isConnected||!источник.offsetWidth) return убрать()
    const c=источник.getBoundingClientRect()
    const слева=c.left-12,справа=innerWidth-c.right-12
    подсказка.style.width=''
    const цель=подсказка.offsetWidth
    const изСумки=источник.closest('#grid')&&!узко.matches
    const левее=изСумки?слева>=цель||слева>справа:справа<цель&&слева>справа
    const место=левее?слева:справа
    if(место<цель)подсказка.style.width=Math.max(182,место)+'px'
    const w=подсказка.offsetWidth, h=подсказка.offsetHeight
    const x=левее?c.x-w-6:c.right+6, y=c.top+(c.height-h)/2
    подсказка.style.left=Math.max(6,Math.min(x,innerWidth-w-6))+'px'
    подсказка.style.top=Math.max(6,Math.min(y,innerHeight-h-6))+'px'
  }
  function показать(b,держать=false){
    if(блокировать||лист.open||!b.isConnected||(!держать&&закреплено))return
    const x=найдено(b.dataset.item)
    if(!x)return
    убрать()
    источник=b
    закреплено=держать
    b.setAttribute('aria-expanded','true')
    const n=данные.наборы[x.набор], где=данные.надето.includes(x)?'Надето':'В сумке'
    $('#tipContent').innerHTML='<div class="summary">'+знак(x)+'<div><h3 id="tipHeading">'+имя(x)+'</h3>'+
      '<small>'+где+' · '+качества[x.качество]+'</small></div></div>'+
      (x.материал?'<p>Материал · '+x.материал+'</p>':'')+свойства(x)+
      (можно(x)?'':'<p class="minus">'+A.проверить(x,E.класс).причина+'</p>')+
      (x.набор?'<div class="bar"><h3>'+ярлык(x.набор,x.слот)+'</h3><span>'+n+' / 8</span></div>'+пороги(x.набор,n):'<p>Вне комплекта</p>')+
      '<small class="note">'+(закреплено?'Закреплено · Esc':'Нажмите, чтобы закрепить')+'</small>'
    подсказка.hidden=false
    подсказка.scrollTop=0
    поставить()
  }
  function позже(b){
    clearTimeout(таймер)
    if(закреплено||блокировать)return
    if(источник&&источник!==b)убрать()
    таймер=setTimeout(()=>показать(b),GuildHints.delay)
  }
  function спрятать(){
    clearTimeout(таймер)
    if(!закреплено)таймер=setTimeout(()=>{
      if(!подсказка.querySelector('[data-set-name][aria-expanded=true]'))убрать()
    },200)
  }
  document.addEventListener('pointerdown',e=>{точка={x:e.clientX,y:e.clientY}})
  document.addEventListener('pointermove',e=>{
    if(стопНаведения&&точка&&(точка.x!==e.clientX||точка.y!==e.clientY)){
      стопНаведения=false
      const b=e.target.closest('button[data-item]')
      if(b)позже(b)
    }
    точка={x:e.clientX,y:e.clientY}
  })
  document.addEventListener('pointerover',e=>{
    if(стопНаведения)return
    const b=e.target.closest('button[data-item]')
    if(b && !b.contains(e.relatedTarget) && e.pointerType!=='touch')позже(b)
  })
  document.addEventListener('pointerout',e=>{
    const b=e.target.closest('button[data-item]')
    if(b && !b.contains(e.relatedTarget))спрятать()
  })
  подсказка.addEventListener('pointerenter',()=>clearTimeout(таймер))
  подсказка.addEventListener('pointerleave',спрятать)
  подсказка.addEventListener('click',e=>{
    if(e.detail>1||e.target.closest('[data-set-name]'))return
    if(e.target.closest('#tipClose'))убрать(true)
    else if(источник)показать(источник,true)
  })
  document.addEventListener('focusin',e=>{
    const b=e.target.closest('button[data-item]')
    if(подсказка.contains(e.target)){ clearTimeout(таймер); return }
    if(блокировать||e.target.closest('#setCard'))return
    if(закреплено&&источник!==b)убрать()
    if(b?.matches(':focus-visible'))позже(b)
    else if(!закреплено)убрать()
  })
  document.addEventListener('keydown',e=>{
    if(лист.open||e.defaultPrevented)return
    if(e.repeat && (e.key==='Enter'||e.key===' '))return e.preventDefault()
    if(e.key==='Escape'){
      clearTimeout(таймер)
      if(!подсказка.hidden)убрать(true)
      else if(фильтр!==null || узко.matches){
        if(фильтр!==null)сменитьФильтр(null)
        else панель('bag')
        навести($('#grid [aria-pressed=true]')??$('#grid button')??$('#switch [data-pane="bag"]'))
        запомнить()
      }
    }
    if(e.key==='F1'&&e.target.matches('[data-item]')){
      e.preventDefault()
      показать(e.target,true)
      $('#tipClose').focus({preventScroll:true})
    }
  })
  function сменитьФильтр(k,явно=false){
    убрать()
    фильтр=k
    const список=вещи()
    const прежний=список.find(x=>x.id===выбор?.вещь.id)
    const x=прежний??список[0]
    итог=null
    выбор=x?мир.сравнить(x.id,прежний&&(!явно||k===null)?выбор.слот:место(x)):null
    сумка()
    сравнение()
    панель('bag')
  }
  function обновить(){
    убрать()
    данные=мир.снимок()
    одежда()
    сумка()
    сравнение()
  }
  function навести(b) {
    if(!b)return
    блокировать=true
    b.focus({preventScroll:true})
    b.scrollIntoView({block:'nearest',inline:'nearest'})
    блокировать=false
  }
  $('#wear').onclick=e=>{
    const b=e.target.closest('[data-slot]')
    if (!b || e.detail>1)return
    const k=Number(b.dataset.slot)
    сменитьФильтр(k===фильтр?null:k,true)
    if(!узко.matches)показать(b,true)
  }
  $('#grid').onclick=e=>{
    const b=e.target.closest('[data-item]')
    if(!b||e.detail>1)return
    const x=найдено(b.dataset.item)
    убрать()
    итог=null
    выбор=мир.сравнить(x.id,место(x))
    сравнение()
    панель('compare')
    if(узко.matches)навести($('#switch [data-pane="compare"]'))
    else показать(b,true)
  }
  $('#comparison').onclick=e=>{
    const b=e.target.closest('[data-item]')
    if(b&&e.detail<=1)показать(b,true)
  }
  $('#grid').addEventListener('scroll',()=>{if(источник?.closest('#grid'))закреплено?поставить():убрать()})
  $('#compare').addEventListener('scroll',()=>{if(источник?.closest('#compare'))закреплено?поставить():убрать()})
  $('#reset').onclick=()=>сменитьФильтр(null)
  $('#allowed').onchange=()=>сменитьФильтр(фильтр)
  все('#switch button').forEach(b=>b.onclick=()=>панель(b.dataset.pane))
  все('#finger button').forEach(b=>b.onclick=()=>{
    if(!выбор||E.тип(выбор.слот)!==12)return
    убрать()
    выбор=мир.сравнить(выбор.вещь.id,+b.dataset.ring)
    сравнение()
  })
  $('#review').onclick=e=>{
    if(e.detail>1)return
    панель('compare')
    навести($('#switch [data-pane="compare"]'))
  }
  $('#put').onclick=e=>{
    if(e.detail>1||(узко.matches&&$('main').dataset.pane!=='compare'))return
    if(итог){
      сменитьФильтр(null)
      навести($('#grid button'))
      return
    }
    if(!мир.надеть(выбор))return
    итог=выбор
    выбор=null
    панель('compare')
    обновить()
  }
  $('#undo').onclick=e=>{
    if(e.detail>1)return
    const п=мир.отменить()
    if(!п)return
    фильтр=null
    выбор=п
    итог=null
    обновить()
    панель('compare')
    if(!узко.matches)навести(все('#grid button').find(b=>b.dataset.item===п.вещь.id))
    else навести($('#switch [data-pane="compare"]'))
  }
  bindGuildDialog(лист,()=>$('#heroSheet'))
  $('#heroSheet').onclick=()=>{
    убрать()
    const сейчас=E.показатели(данные)
    const будет=выбор?.можно?E.показатели(выбор.после):null
    const строки=['Сила','Здоровье',...Training.имена,...E.имена].map(имя=>{
      const основа=E.рост.строки.find(x=>x.имя===имя)?.итог??данные.база[имя]??0
      const вклад=сейчас[имя]-основа
      const примерка=будет?'<strong class="'+цвет(будет[имя]-сейчас[имя])+'">'+будет[имя]+'</strong>':''
      return '<div tabindex="0"'+пояснить(имя)+'><span>'+имя+'</span><b>'+(основа||'—')+'</b><b>'+(вклад?'+'+вклад:'—')+'</b><strong>'+сейчас[имя]+'</strong>'+примерка+'</div>'
    }).join('')
    $('#totalContent').innerHTML=(будет?'<p>Примерка · '+имя(выбор.вещь)+'</p>':'')+
      '<div class="totals'+(будет?' forecast':'')+'"><div><span>Показатель</span><span>У героя</span><span>Вещи</span><span>Сейчас</span>'+
      (будет?'<span>Примерка</span>':'')+'</div>'+строки+'</div><h3>Бонусы комплектов</h3>'+
      Object.entries(данные.наборы).map(([имя,n])=>
        '<p><b>'+имя+' · '+n+'/8</b> '+(строкаБонуса(E.прибавка(имя,n))||'Без бонусов')+'</p>').join('')
    лист.showModal()
  }
  addEventListener('resize',()=>{
    if(закреплено&&history.state?.setCard?.itemTip&&подсказка.contains(document.activeElement)&&источник?.offsetWidth)поставить()
    else убрать(подсказка.contains(document.activeElement))
    кнопкаДействия()
  })
  addEventListener('blur',()=>убрать())
  // На карту уходит только звезда. Для возврата храним выбор и последовательность
  // подтверждённых действий, а все значения заново считаем из правил модели.
  function запомнить(наКарту=false){
    if(!наКарту&&!history.state?.equipment)return
    const карточка=источник&&!подсказка.hidden&&подсказка.querySelector('[data-set-name][aria-expanded=true]')
      ?{блок:источник.closest('#wear,#grid,#comparison')?.id,ид:источник.dataset.item,позиция:подсказка.scrollTop}:null
    const equipment={путь:мир.путь(),ид:выбор?.вещь.id,слот:выбор?.слот,фильтр,итог:!!итог,
      совместимость:$('#allowed').checked,панель:$('main').dataset.pane,позиция:$('#grid').scrollTop,карточка}
    const запись={...history.state,equipment}
    if(!наКарту)delete запись.setCard
    history.replaceState(запись,'')
  }
  addEventListener('click',e=>{
    if(e.target.closest('#setMap'))запомнить(true)
  },true)
  // После возврата выбор может измениться до следующего «Вперёд».
  document.addEventListener('click',e=>{
    if(e.target.closest('#put,#undo,#review,#reset,#finger,#switch,#wear,#grid'))запомнить()
  })
  $('#allowed').addEventListener('change',()=>запомнить())
  function вернутьКарточку(){
    const x=history.state?.equipment?.карточка
    if(!history.state?.setCard?.itemTip||!x)return
    const b=все('button[data-item]').filter(b=>b.dataset.item===x.ид&&b.offsetWidth)
    const узел=b.find(b=>b.closest('#wear,#grid,#comparison')?.id===x.блок)??b[0]
    if(!узел)return
    показать(узел,true)
    подсказка.scrollTop=x.позиция
  }
  addEventListener('pageshow',e=>{if(e.persisted)вернутьКарточку()})
  function начало(){
    const x=history.state?.equipment
    let последний=null
    if(Array.isArray(x?.путь)){
      for(const [id,k] of x.путь){
        const п=мир.сравнить(id,k)
        if(!мир.надеть(п))break
        последний=п
      }
      фильтр=x.фильтр??null
      $('#allowed').checked=x.совместимость
      if(x.итог)итог=последний
    }
    const выбран=x?.ид??параметры.get('item')
    if(итог)выбор=null
    else if(выбран)выбор=мир.сравнить(выбран,x?.слот)??мир.сравнить(мир.снимок().сумка[0].id)
    обновить()
    панель(x?.панель==='bag'?'bag':'compare')
    if(x?.позиция)$('#grid').scrollTop=x.позиция
    вернутьКарточку()
  }
  начало()
})(Equipment,Attributes)
