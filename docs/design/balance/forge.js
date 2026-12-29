'use strict'

;(() => {
  const S=Smithing, $=q=>document.querySelector(q), all=q=>[...document.querySelectorAll(q)]
  const поле=(q,v)=>{ $(q).textContent=v }
  const значок=id=>'<svg aria-hidden="true"><use href="#'+id+'"/></svg>'
  const цвет=(качество,имя)=>'<span style="color:'+S.цветаТекста[качество]+'">'+имя+'</span>'
  const сила=['обычного','добротного','редкого','эпического','легендарного']
  const диалог=$('#ask'), начать=$('#go'), таймер=$('#timer')
  let кузня=S.кузница(), выбран=1, режим='точить', запрос=null, итог=null
  const кнопки=S.каталог.map((x,i)=>{
    const к=document.createElement('button')
    к.append($('#weapon-template').content.cloneNode(true))
    к.style.setProperty('--x',-i*100+'%')
    к.addEventListener('click',()=>выбрать(i))
    $('.rack').append(к)
    return к
  })
  for(let i=0;i<24;i++){
    const частица=document.createElement('i'), угол=i*2.4
    частица.style.cssText='--delay:'+(-i*.143)+'s;--u:'+Math.round(Math.cos(угол)*170)+'px;--v:'+Math.round(-44+Math.sin(угол)*144)+'px;--angle:'+Math.round(угол*57)+'deg'
    $('#sparks').append(частица)
  }

  function выбрать(i) {
    выбран=i
    режим=кузня.предложение(i,'точить')?'точить':кузня.предложение(i,'редкость')?'редкость':'точить'
    итог=null
    показать()
  }
  const смысл={
    Удар:'Усиливает удары героя по противникам.',
    Заточка:'Усиливает основное свойство вещи. Качество сохраняется.',
    Редкость:'Определяет базовую силу вещи до заточки.'
  }
  function сравнение(до,после,вид=String) {
    if(после==null||до===после)return вид(до)
    const d=после-до
    return вид(до)+'<i>→</i><b class="'+(d>0?'gain':'loss')+'">'+вид(после)+' ('+(d>0?'+':'−')+Math.abs(d)+')</b>'
  }
  function строка(имя,до,после,вид) {
    return '<div class="change" tabindex="0" data-hint="'+смысл[имя]+'"><span>'+имя+'</span><strong>'+сравнение(до,после,вид)+'</strong></div>'
  }
  function цена([з,м]) {
    return '<div class="amount"><span aria-label="'+з+' золота">'+значок('coin')+з+'</span><span aria-label="'+м+' металла">'+значок('ingot')+м+'</span></div>'
  }
  function отсчёт(заказ) {
    const с=Math.max(0,Math.ceil((заказ.конец-Date.now())/1000))
    поле('#seconds',с+' с')
    if($('#clock')) поле('#clock',с+' с')
  }
  function показать() {
    const {золото,металл,заказ}=кузня.снимок(), x=кузня.получить(выбран)
    const свой=заказ?.i===выбран, сделано=итог?.i===выбран, текущий=свой?заказ.действие:режим
    const п=кузня.предложение(выбран,текущий), редкость=текущий==='редкость'
    поле('#money',золото)
    поле('#metal',металл)
    кнопки.forEach((к,i)=>{
      const клинок=кузня.получить(i)
      к.setAttribute('aria-pressed',String(i===выбран))
      к.querySelector('.caption').innerHTML=цвет(клинок.качество,клинок.имя)+'<small>'+(заказ?.i===i?'В работе':'+'+клинок.заточка)+'</small>'
    })
    $('#shop').style.setProperty('--color',S.цветаТекста[x.качество])
    $('#large').style.setProperty('--x',-выбран*100+'%')
    $('#large img').alt=x.имя
    $('#bench').classList.toggle('firing',свой)
    таймер.hidden=!свой
    $('#kind').innerHTML=x.шанс?значок('crest')+'Уникальный':'Комплект «'+x.набор+'»'
    поле('#source','Рубеж '+x.источник)
    поле('#name',x.имя+' +'+x.заточка)
    поле('#nature',S.цвета[x.качество]+' клинок'+(x.шанс?' · сила '+сила[S.ступень(x)]:''))
    const выбор=!x.шанс && !свой && !сделано && (кузня.предложение(выбран,'редкость') || кузня.предложение(выбран,'точить'))
    $('#actions').hidden=!выбор
    for(const к of all('#actions button')){
      к.disabled=!кузня.предложение(выбран,к.dataset.op)
      к.setAttribute('aria-pressed',String(к.dataset.op===текущий))
    }
    $('#mode').hidden=!!выбор
    поле('#mode',сделано?'Работа завершена':редкость?'Повышение редкости':'После заточки')
    const до=сделано?итог.до:x, после=сделано?x:п?.после
    const уровень=редкость?строка('Редкость',до.качество,после?.качество,v=>цвет(v,S.цвета[v])):строка('Заточка',до.заточка,после?.заточка,v=>'+'+v)
    $('#changes').innerHTML=уровень+строка('Удар',S.сила(до),после&&S.сила(после))
    поле('#limit',редкость?'Сохранятся заточка +'+x.заточка+' и комплект «'+x.набор+'».':'Предел заточки +'+S.предел(x)+(x.шанс?' · цвет сохранится':''))
    поле('#chance',x.шанс?'Повторная находка на '+x.источник+' · '+(x.шанс/100).toLocaleString('ru-RU')+'%':'')
    const счёт=$('#bill')
    const готово=кузня.предложение(выбран,'точить') || кузня.предложение(выбран,'редкость')
    начать.hidden=false
    начать.disabled=false
    начать.classList.add('primary')
    поле('#feedback','')
    if (сделано) {
      счёт.innerHTML='<span class="complete" tabindex="0" data-hint="'+смысл.Удар+'">Удар +'+(S.сила(x)-S.сила(до))+'</span>'
      начать.textContent=готово?'Продолжить':'Готово'
    } else if (заказ) {
      счёт.innerHTML=свой?'<span class="complete">Работа оплачена</span>':'<span>'+кузня.получить(заказ.i).имя+' · в работе</span><strong id="clock"></strong>'
      отсчёт(заказ)
      начать.classList.remove('primary')
      начать.hidden=свой
      начать.textContent='К работе кузнеца'
    } else if (!п) {
      счёт.innerHTML='<span class="complete">Предел достигнут</span>'
      начать.hidden=true
    } else {
      счёт.innerHTML='<span>Стоимость</span>'+цена(п.цена)
      начать.textContent=(редкость?'Повысить редкость':'Заточить до +'+п.после.заточка)+' · '+п.сек+' с'
      начать.disabled=!п.можно
      if(!п.доступно) поле('#feedback','Откроется после '+S.метка(п.нужен))
      else if(!п.можно) поле('#feedback','Не хватает '+[п.цена[0]>золото&&(п.цена[0]-золото)+' золота',п.цена[1]>металл&&(п.цена[1]-металл)+' металла'].filter(Boolean).join(' и '))
    }
  }

  function спросить(п) {
    запрос=п
    $('#cost').hidden=!п
    if(п) {
      const x=кузня.получить(п.i)
      поле('#question',п.действие==='точить'?'Заточить до +'+п.после.заточка+'?':'Повысить редкость?')
      $('#reason').innerHTML=x.имя+' · '+S.цвета[п.после.качество].toLowerCase()+' клинок +'+п.после.заточка+
        '. <span tabindex="0" data-hint="'+смысл.Удар+'">Удар '+сравнение(S.сила(x),S.сила(п.после))+'</span>.'
      поле('#cost',п.цена[0]+' золота и '+п.цена[1]+' металла · '+п.сек+' с')
      поле('#accept','Начать')
    } else {
      поле('#question','Начать заново?')
      поле('#reason','Клинки и запасы вернутся к исходному состоянию. Текущая работа прервётся.')
      поле('#accept','Заново')
    }
    диалог.showModal()
    $('#cancel').focus()
  }

  for(const к of all('#actions button')) к.addEventListener('click',()=>{режим=к.dataset.op; показать()})
  начать.addEventListener('click',e=>{
    if(e.detail>1) return
    if(итог) {выбрать(выбран); (начать.hidden?кнопки[выбран]:начать).focus(); return}
    const {заказ}=кузня.снимок()
    if(заказ){выбрать(заказ.i); таймер.focus(); return}
    const п=кузня.предложение(выбран,режим)
    if(п?.можно) спросить(п)
  })
  $('#restart').addEventListener('click',()=>спросить(null))
  for(const к of all('#cancel,.dismiss')) к.addEventListener('click',()=>диалог.close())
  // Между крестиком и кнопками может быть пояснение удара. Встроенный
  // просмотр иначе отдаёт фокус внешней странице после последней кнопки.
  диалог.addEventListener('keydown',e=>{
    if(e.key!=='Tab'||e.altKey||e.ctrlKey||e.metaKey)return
    const край=e.shiftKey?$('.dismiss'):$('#accept')
    if(document.activeElement!==край)return
    e.preventDefault()
    $(e.shiftKey?'#accept':'.dismiss').focus()
  })
  let фон=false
  диалог.addEventListener('pointerdown',e=>{фон=e.target===диалог && мимо(e) && e.button===0})
  function мимо(e) {
    const b=диалог.getBoundingClientRect()
    return e.clientX<b.left||e.clientY<b.top||e.clientX>b.right||e.clientY>b.bottom
  }
  диалог.addEventListener('pointercancel',()=>{фон=false})
  диалог.addEventListener('click',e=>{if(фон && e.target===диалог && мимо(e)) диалог.close(); фон=false})
  $('#accept').addEventListener('click',e=>{
    if(!диалог.open || e.detail>1) return
    диалог.close()
    if(!запрос){кузня=S.кузница(); выбрать(1);кнопки[1].focus();return}
    const п=запрос
    запрос=null
    if(кузня.начать(п,Date.now())){показать(); таймер.focus()}
  })
  function обновить(помощь=false) {
    const {заказ}=кузня.снимок()
    if(!заказ) return
    const до=кузня.получить(заказ.i)
    if(!кузня.обновить(Date.now(),помощь)){отсчёт(кузня.снимок().заказ);return}
    const фокус=document.activeElement===таймер || document.activeElement===начать
    if(выбран===заказ.i) {итог={i:заказ.i,до}; режим=заказ.действие}
    показать()
    if(выбран!==заказ.i) $('#feedback').innerHTML='<span style="color:var(--aqua)">'+до.имя+' · работа завершена</span>'
    if(фокус && !диалог.open) (начать.hidden?кнопки[выбран]:начать).focus()
  }
  document.addEventListener('keydown',e=>{if(e.repeat && (e.key==='Enter'||e.key===' '))e.preventDefault()})
  таймер.addEventListener('click',()=>{
    if(таймер.hidden || диалог.open) return
    обновить(true)
    if (!matchMedia('(prefers-reduced-motion: reduce)').matches) {
      $('#sparks').animate([{opacity:1,transform:'scale(1.3)'},{opacity:.6,transform:'scale(1)'}],240)
      $('#seconds').animate([{color:'#fff',transform:'scale(1.12)'},{transform:'scale(1)'}],170)
    }
  })
  document.addEventListener('visibilitychange',()=>обновить())
  setInterval(()=>обновить(),200)
  выбрать(1)
})()
