'use strict'

;((А)=>{
  const $=s=>document.querySelector(s), все=s=>[...document.querySelectorAll(s)]
  const поле=(s,x)=>{$(s).textContent=x}
  const заглавная=s=>s[0].toUpperCase()+s.slice(1)
  const цвета=['Обычное','Добротное','Редкое','Эпическое','Легендарное']
  const оба=k=>k===13?12:k
  const имена=['Сила','Здоровье',...Object.keys(А.свойства)]
  const описание={Сила:'Повышает силу удара и лечения.',Здоровье:'Запас здоровья в начале боя.',...А.свойства}
  const жетон=(id,поворот=0)=>'<svg class="icon" aria-hidden="true" viewBox="-38 -38 76 76"><use href="#'+id+'" transform="rotate('+поворот+')"/></svg>'
  const знаки={булава:'mace',топор:'hatchet',кинжал:'blade',жезл:'wand',посох:'staff',лук:'arch',колчан:'quiver','парирующий клинок':'blade'}
  function рисунок(x){
    const арт=знаки[x.вид]?жетон(знаки[x.вид],36):
      illustration(x.вид==='фокус'?15:x.слот,x.набор==='Киль'?0:x.набор?1:null,x.качество)
    return '<span class="glyph q'+x.качество+'">'+арт+'</span>'
  }
  // Это одна сумка. Для каждого класса храним примерку и историю ссылок
  // на те же экземпляры, без повторного получения вещей.
  const сумка=А.примеры('Рыцарь')
  const состояния=new Map(А.классы.map(k=>[k,{надето:А.подбор(сумка,k),история:[]}]))
  let класс='Рыцарь', слот=0, вещь=сумка.find(x=>x.вид==='булава'), результат=null
  const герой=()=>состояния.get(класс)
  const пример=()=>{
    const надето=герой().надето
    const было=А.итог(надето,класс)
    const запрос=А.примерить(надето,вещь,класс,слот)
    if(!запрос.можно)return {...запрос,до:было,после:было}
    const откуда=надето.indexOf(вещь)
    if(откуда===слот)return {...запрос,сейчас:true}
    if(откуда===-1)return запрос
    // Обмен колец — обе примерки до одного применения и одной отмены.
    const обмен=А.примерить(запрос.надето,надето[слот],класс,откуда)
    return {...обмен,до:было,обмен:true}
  }
  const ярлык=k=>k===10?'Плечи':k===8?'Лев. рука':А.места[k]
  const где=x=>{
    const k=герой().надето.indexOf(x)
    return k<0?'В сумке':оба(k)===12?'Надето · '+А.места[k]:'Надето'
  }
  const имя=x=>x.вид==='кольцо'?x.имя+' · '+x.набор:x.имя
  const знак=n=>n>0?'+'+n:n<0?'−'+(-n):'0'
  const цветСдвига=n=>n>0?'gain':n<0?'loss':''
  const кому={Рыцарь:'Рыцарю',Воин:'Воину',Мечница:'Мечнице',Следопыт:'Следопыту',Целитель:'Целителю'}
  const перечень=new Intl.ListFormat('ru')
  function допуск(x){
    const классы=А.классы.filter(k=>А.проверить(x,k).можно)
    if(классы.length===А.классы.length)return 'Подходит любому классу.'
    const вид=x.материал||x.вид
    const ответ=заглавная(вид)+(вид==='латы'?' подходят ':' подходит ')+перечень.format(классы.map(k=>кому[k]??k))+'.'
    if(классы.includes(класс))return ответ
    const доступно=А.варианты(x.слот,класс).map(v=>({кожа:'кожу',булава:'булаву'})[v]??v)
    return ответ+' '+класс+' использует '+доступно.join(' или ')+'.'
  }
  const пояснить=x=>{
    const доп=x.доп.map(d=>d.имя+' +'+d.значение)
    const ответ=А.проверить(x,класс)
    const статус=ответ.можно?где(x):допуск(x)
    return '<strong>'+имя(x)+'</strong><p>'+[x.основа.имя+' +'+x.основа.значение,...доп].join(' · ')+'</p><small>'+статус+'</small>'
  }
  const тексты=new WeakMap()
  function связать(э,html,смысл) {
    if(смысл)э.dataset.hint=смысл
    тексты.set(э,html)
    э.setAttribute('aria-controls','tip')
    э.setAttribute('aria-expanded','false')
  }
  function классы(){
    $('#classes').innerHTML=А.классы.map(k=>'<button data-class="'+k+'" aria-pressed="'+(k===класс)+'">'+k+'</button>').join('')
    const р=А.правила[класс]
    $('#rules').innerHTML=[['Броня',р.материалы],['Оружие',р.оружие],['Левая рука',р.левая]].map(([k,v])=>'<div><small>'+k+'</small><b>'+заглавная(v.join(', '))+'</b></div>').join('')
  }
  function места(){
    const ряды=[[4,10,1,6,9,2,5,3],[7,11,0,8,12,13,14,15]]
    for(const [i,s] of ['#left','#right'].entries()){
      $(s).innerHTML=ряды[i].map(k=>{
        const x=герой().надето[k]
        return '<button class="slot" data-slot="'+k+'" aria-pressed="'+(k===слот)+'" aria-label="'+(x.слот===0||x.слот===8||оба(k)===12?А.места[k]+' · ':'')+имя(x)+'">'+рисунок(x)+'<span>'+ярлык(k)+'</span></button>'
      }).join('')
    }
    for(const к of все('[data-slot]'))связать(к,пояснить(герой().надето[к.dataset.slot]))
  }
  function витрина(){
    поле('#slotName',А.места[слот])
    const сейчас=герой().надето[слот]
    const варианты=сумка.filter(x=>оба(x.слот)===оба(слот))
    const подпись=x=>x.качество===0?слот===0?'Меч · старт':'Латы · I–10':
      x.вид==='кольцо'?x.набор:x.материал?заглавная(x.материал):x.имя
    поле('#current','Надето · '+подпись(сейчас))
    const штук=варианты.length
    $('#options').style.setProperty('--count',Math.min(слот===8?2:4,штук))
    $('#options').innerHTML=варианты.map(x=>{
      const подходит=А.проверить(x,класс,слот).можно
      const надето=сейчас===x
      const метка=подпись(x)
      return '<button data-item="'+сумка.indexOf(x)+'" class="pick'+(подходит?'':' locked')+'" aria-pressed="'+(x===вещь)+'" aria-label="'+имя(x)+' · '+цвета[x.качество]+' · '+где(x)+(подходит?'':' · не подходит')+'">'+
        '<span class="marker" aria-hidden="true">'+(надето?'✓':подходит?'':'×')+'</span>'+метка+'</button>'
    }).join('')
    for(const к of все('[data-item]'))связать(к,пояснить(сумка[к.dataset.item]))
  }
  function карточка(план){
    const x=вещь
    $('#selected').innerHTML=рисунок(x)+'<div><small>'+где(x)+' · '+цвета[x.качество]+' качество</small>'+
      '<h2>'+x.имя+'</h2><p>'+(x.набор?'Комплект «'+x.набор+'»':x.источник)+'</p></div>'
    const строка=d=>'<button class="trait" data-trait="'+d.имя+'"><span>'+d.имя+'</span><b>+'+d.значение+'</b></button>'
    $('#traits').innerHTML='<h3>Основное · по месту</h3>'+строка(x.основа)+
      (x.доп.length?'<h3>Случайные · при получении</h3>'+x.доп.map(строка).join(''):'<p class="plain">У этой вещи нет случайных свойств.</p>')
    for(const к of все('[data-trait]')){
      const d=[x.основа,...x.доп].find(d=>d.имя===к.dataset.trait)
      связать(к,'<strong>'+d.имя+' +'+d.значение+'</strong><p>'+d.подсказка+'</p><small>'+
        (d===x.основа?'Тип основного свойства задан местом и видом вещи. Число зависит от качества и заточки.':'Эта строка выпала при получении. При смене класса или вещи она не меняется.')+'</small>',d.подсказка)
    }
    поле('#affinity',x.набор?'В комплекте «'+x.набор+'» чуть чаще выпадает «'+А.предпочтение[x.набор]+'». Свойства закреплены.':x.гарантия?'Получено для Рыцаря. Класс не меняет свойства вещи.':'Свойства уже закреплены.')
    const состояние=результат?'Надето. Можно отменить замену.':!план.можно?допуск(x):план.обмен?'Кольца поменяются местами. Свойства сохранятся.':план.сейчас?'Уже на Арине.': допуск(x)
    поле('#context',имя(x)+' · '+(!план.можно?'Не подходит':план.сейчас?'Надето':план.обмен?'Обмен колец':'Примерка'))
    $('#reason').classList.toggle('blocked',!план.можно)
    поле('#reason',состояние)
    поле('#apply',результат?'Надето':!план.можно?'Не подходит':план.обмен?'Поменять':план.сейчас?'Уже надето':'Надеть')
    $('#apply').disabled=!план.можно||!!план.сейчас
    $('#undo').disabled=!герой().история.length
  }
  function сводка(план){
    const {до,после}=результат??план
    const сдвиг=k=>(после.сумма[k]||0)-(до.сумма[k]||0)
    const есть=имена.some(сдвиг)
    поле('#phase',результат?'Было → Стало':есть?'Сейчас → В примерке':'Сейчас')
    const строки=имена.map((k,i)=>{
      const a=до.сумма[k]||0,b=после.сумма[k]||0,d=сдвиг(k)
      return '<button class="val '+(i<2?'prime ':'')+цветСдвига(d)+'" data-stat="'+k+'"><span>'+k+'</span>'+
        (d?'<span class="shift">'+a+' → <b>'+b+'</b></span><em>'+знак(d)+'</em>':'<b>'+b+'</b>')+'</button>'
    })
    $('#values').innerHTML=строки.join('')
    for(const к of все('[data-stat]')){
      const k=к.dataset.stat, v=после.сумма[k]||0, база=после.база[k]||0
      const вклад=(результат||!есть?'Сейчас':'В примерке')+' · '+(база?база+' от класса и ':'')+(v-база)+' от вещей.'
      связать(к,'<strong>'+k+' · '+v+'</strong><p>'+описание[k]+'</p><small>'+вклад+'</small>',описание[k])
    }
    $('#suits').innerHTML=Object.entries(после.наборы).map(([k,n])=>{
      const было=до.наборы[k], d=n-было
      return '<span tabindex="0" data-hint="Число разных надетых частей комплекта. Два одинаковых кольца считаются одной частью." class="'+(d?'difference '+цветСдвига(d):'')+'">'+k+
        ' <b>'+(d?было+' → ':'')+n+'/8'+(d?' ('+знак(d)+')':'')+'</b></span>'
    }).join('')
    const суть=имена.filter(сдвиг)
    if(суть.length===1)$('#values :is(.gain,.loss)').classList.add('only')
    $('#workspace').classList.toggle('changed',есть)
    поле('#announce',суть.length?суть.map(k=>k+' '+знак(сдвиг(k))).join(', '):'Показатели без изменений')
  }
  function отобразить(фокус=''){
    скрыть()
    const план=пример()
    классы()
    места()
    витрина()
    карточка(план)
    сводка(план)
    if(фокус){
      // После выбора подробности уже видны в карточке. Не возвращаем
      // всплывающую подсказку под прежний указатель при отрисовке.
      безДвижения=true
      возврат=true
      $(фокус)?.focus({preventScroll:true})
      возврат=false
    }
  }
  function детали(показать){
    скрыть()
    $('#workspace').classList.toggle('expanded',показать)
    $(показать?'#back':'#details').focus()
  }

  // Краткая подсказка следует за фокусом. Закреплённая выдерживает
  // перемещение мыши, закрывается крестиком или клавишей Esc.
  const окно=$('#tip'), крест=$('#closeTip')
  let якорь=null, закреплено=false, таймер, возврат=false, безДвижения=false
  const источник=e=>e.target.closest('[aria-controls="tip"]')
  function скрыть(вернуть=false){
    clearTimeout(таймер)
    const к=якорь
    якорь=null
    закреплено=false
    окно.hidden=true
    окно.classList.remove('pinned')
    крест.hidden=true
    к?.removeAttribute('aria-describedby')
    к?.setAttribute('aria-expanded','false')
    if(вернуть&&к?.isConnected){
      возврат=true
      безДвижения=true
      к.focus({preventScroll:true})
      возврат=false
    }
  }
  function привязать(){
    if(!якорь)return
    if(!якорь.offsetWidth){скрыть();return}
    const r=якорь.getBoundingClientRect(), поле=$('#workspace').getBoundingClientRect()
    const граница=якорь.matches('.pick')?$('#options').getBoundingClientRect():r
    const левее=граница.left>innerWidth-граница.right
    const ширина=Math.min(326,(левее?граница.left:innerWidth-граница.right)-14)
    const верх=Math.max(5,поле.top+5),низ=Math.min(innerHeight-5,поле.bottom-5)
    окно.style.width=ширина+'px'
    окно.style.left=(левее?граница.left-ширина-8:граница.right+8)+'px'
    окно.style.maxHeight=(низ-верх)+'px'
    окно.style.top=Math.max(верх,Math.min(низ-окно.offsetHeight,(r.top+r.bottom-окно.offsetHeight)/2))+'px'
  }
  function открыть(к,прикрепить=false){
    if(возврат||!к?.isConnected||!тексты.has(к)||закреплено&&!прикрепить)return
    GuildHints.clear()
    clearTimeout(таймер)
    if(якорь!==к)скрыть()
    якорь=к
    закреплено=прикрепить
    if(окно.hidden)$('#tipBody').innerHTML=тексты.get(к)
    окно.setAttribute('role',прикрепить?'region':'tooltip')
    окно.classList.toggle('pinned',прикрепить)
    крест.hidden=!прикрепить
    окно.hidden=false
    к.setAttribute('aria-describedby','tipBody')
    к.setAttribute('aria-expanded','true')
    привязать()
  }
  function уход(){
    clearTimeout(таймер)
    if(!закреплено)таймер=setTimeout(()=>скрыть(),200)
  }
  function навести(к){
    clearTimeout(таймер)
    if(якорь&&якорь!==к)скрыть()
    таймер=setTimeout(()=>открыть(к),GuildHints.delay)
  }
  document.addEventListener('pointerover',e=>{
    const к=источник(e)
    // Прокрутка при Tab может подвести ячейку под неподвижный указатель.
    // Сохраняем пояснение комплекта до настоящего движения мыши.
    if(безДвижения&&document.activeElement.matches('#suits [data-hint]:focus-visible'))return
    // У интерактивной карточки та же подсказка, а ещё вклад и закрепление.
    // Оставляем только её, чтобы обычная подсказка не накрыла карточку.
    if(к||закреплено)GuildHints.clear()
    if(к&&!к.contains(e.relatedTarget)&&!безДвижения&&!закреплено&&e.pointerType!=='touch')навести(к)
  })
  document.addEventListener('pointerout',e=>{
    const к=источник(e)
    if(к&&!к.contains(e.relatedTarget))уход()
  })
  document.addEventListener('pointermove',e=>{
    if(!безДвижения||!e.movementX&&!e.movementY)return
    безДвижения=false
    if(источник(e)&&!закреплено){
      GuildHints.clear()
      навести(источник(e))
    }
  })
  document.addEventListener('pointerdown',()=>{безДвижения=false;clearTimeout(таймер)},true)
  document.addEventListener('pointercancel',уход)
  document.addEventListener('focusin',e=>{
    const к=источник(e)
    if(к)GuildHints.clear()
    if(возврат||окно.contains(e.target))return
    if(к!==якорь)скрыть()
    if(к&&к.matches(':focus-visible')&&!закреплено)навести(к)
  })
  document.addEventListener('focusout',e=>{if(источник(e))уход()})
  окно.addEventListener('pointerenter',()=>clearTimeout(таймер))
  окно.addEventListener('pointerleave',уход)
  окно.addEventListener('click',e=>{
    e.stopPropagation()
    if(крест.contains(e.target))скрыть(true)
    else if(якорь)открыть(якорь,true)
  })
  window.addEventListener('resize',привязать)
  window.addEventListener('blur',()=>скрыть())
  document.addEventListener('visibilitychange',()=>скрыть())
  window.addEventListener('scroll',привязать,true)
  document.addEventListener('click',e=>{
    const к=e.target.closest('button')
    if(!к){скрыть();return}
    if(к.disabled||e.detail>1)return
    const d=к.dataset
    if(d.trait||d.stat){
      открыть(к,true)
      if(!e.detail)крест.focus({preventScroll:true})
      return
    }
    if(к.id==='details'||к.id==='back'){детали(к.id==='details');return}
    $('#workspace').classList.remove('expanded')
    результат=null
    if(d.class){
      класс=d.class
      отобразить('[data-class="'+класс+'"]')
    }else if(d.slot!==undefined){
      слот=Number(d.slot)
      вещь=герой().надето[слот]
      отобразить('[data-slot="'+слот+'"]')
    }else if(d.item!==undefined){
      вещь=сумка[Number(d.item)]
      отобразить('[data-item="'+d.item+'"]')
    }else if(к.id==='apply'){
      const план=пример()
      if(!план.можно||план.сейчас)return
      герой().история.push({надето:герой().надето,слот,вещь})
      герой().надето=план.надето
      результат=план
      отобразить('#undo')
    }else if(к.id==='undo'){
      const было=герой().история.pop()
      if(!было)return
      герой().надето=было.надето
      слот=было.слот
      вещь=было.вещь
      отобразить('#apply')
    }
  })
  document.addEventListener('keydown',e=>{
    безДвижения=true
    clearTimeout(таймер)
    if(e.key==='Escape'){
      if(якорь)скрыть(true)
      else if($('#workspace').classList.contains('expanded'))детали(false)
      return
    }
    if(e.key==='Tab'&&document.activeElement===крест)скрыть(true)
    if(e.repeat&&['Enter',' '].includes(e.key))e.preventDefault()
    if(e.altKey||e.ctrlKey||e.metaKey||!['ArrowLeft','ArrowRight','ArrowUp','ArrowDown','Home','End'].includes(e.key))return
    const g=['class','slot','item','trait','stat'].find(k=>e.target.hasAttribute('data-'+k))
    if(!g)return
    const группа=все('[data-'+g+']').filter(x=>x.offsetWidth),i=группа.indexOf(e.target)
    const шаг=g==='item'?Number($('#options').style.getPropertyValue('--count')):1
    const бок=g==='slot'?8:1
    const j={ArrowUp:i-шаг,ArrowDown:i+шаг,ArrowLeft:i-бок,ArrowRight:i+бок,Home:0,End:группа.length-1}[e.key]
    e.preventDefault()
    группа[j]?.focus({preventScroll:true})
  })
  отобразить()
})(Attributes)
