'use strict'

;(()=>{
  // В спрайте также есть неиспользуемый здесь рисунок blade. Оставляем
  // исходный ID кнопки для навигации и убираем совпадение в дереве страницы.
  document.querySelector('svg.defs g#blade')?.setAttribute('id','bladeGlyph')
  const K=коллекции(GearPath,Smithing)
  const $=s=>document.querySelector(s), все=s=>[...document.querySelectorAll(s)]
  const поле=(s,x)=>{$(s).textContent=x}
  const значок=id=>'<svg aria-hidden="true"><use href="#'+id+'"/></svg>'
  const знак=n=>n<0?'−'+(-n):'+'+n
  const дельта=n=>n?'<b class="'+(n>0?'plus':'minus')+'">'+знак(n)+'</b>':''
  const части=n=>n===1?'часть':n>=2&&n<=4?'части':'частей'
  const названия=['Группа','Босс','Защита']
  const прибавки=(вектор,разделитель=' · ')=>вектор.flatMap((v,k)=>v?[названия[k]+'\u00a0+'+v]:[]).join(разделитель)
  const стадии={4:K.примерка(4),5:K.примерка(5)}
  const выбор={4:{i:2},5:{меч:5}}
  const замены={4:[],5:[]}
  let глава=4, план, итог=null
  // В истории храним только подтверждённые решения. Собираем по ним
  // исходную примерку каждой главы вместе с возможностью отмены.
  const запись=history.state?.sets
  if([4,5].includes(запись?.глава)){
    глава=запись.глава
    for(const g of [4,5]){
      for(const запрос of запись.замены[g]){
        const шаг=стадии[g].план(запрос)
        if(!стадии[g].применить(шаг)) break
        замены[g].push(шаг.запрос)
        if(глава===g&&запись.итог) итог=шаг
      }
      if(стадии[g].план(запись.выбор[g])) выбор[g]=запись.выбор[g]
    }
  }
  const название=(имя,n,x)=>'<button type="button" data-set-name="'+имя+'" data-set-count="'+n+
    '" data-set-limit="'+K.предел(глава)+'"'+(x?' data-set-source="'+x.n+'" data-set-slot="'+x.k+'"':'')+'>'+имя+'</button>'
  const семья=()=>выбор[глава].i
  const иконки=[
    'M18 1C5 15 21 15 7 28L4 17C-1 35 9 40 17 42Q11 36 20 24Q30 34 22 42C41 36 41 22 30 12L29 23Q23 19 18 1Z',
    'M0 33 12 11 17 19 23 5 41 33 26 28 21 33 12 28ZM18 24 24 20 30 24 23 12Z',
    'M2 32Q8 5 33 9Q22 12 24 22Q29 28 39 22Q32 37 19 30Q13 26 2 32ZM4 37Q12 30 19 35Q29 39 38 31Q32 43 19 39Q13 35 4 37Z',
    'M3 32A17 17 0 0 1 37 32ZM20 0 23 12H17ZM3 8 14 14 10 18ZM36 8 30 18 26 14ZM3 36H37V39H3Z',
    'M21 2H36L23 18H34L9 42 17 24H6Z',
    'M28 1A20 20 0 1 0 39 31A18 18 0 0 1 28 1ZM30 6 32 13 39 15 32 17 30 24 28 17 21 15 28 13Z'
  ]
  function герб(i) {
    return '<svg class="badge" viewBox="0 0 42 44" aria-hidden="true"><path fill="currentColor" fill-rule="evenodd" d="'+иконки[i]+'"/></svg>'
  }
  function рисунок(x,надето=false) {
    const цвет=x.цвет
    const арт=x.i===null?'<span class="ember"></span>':illustration(x.k,x.i%2,2)
    const отметка=надето?'<span class="worn" aria-hidden="true">✓</span>':''
    return '<span class="glyph" style="--tint:'+цвет+'">'+арт+(x.i===null?'<i>✦</i>':герб(x.i))+отметка+'</span>'
  }
  const ярлык=k=>['Лев. рука','Плечи'][[8,10].indexOf(k)]||K.места[k]
  function выбрать(x) {
    выбор[глава]=x
    итог=null
    показать()
  }
  function наполнение(с) {
    const индексы=[[4,10,1,6,9,2,5,3],[7,11,0,8,12,13,14,15]]
    for(const [j,id] of ['#left','#right'].entries()){
      $(id).innerHTML=индексы[j].map(k=>{
        const x=с.вещи[k], замена=план.замены.find(v=>v.место===k)
        const описание=v=>v.имя+(v.заточка?' +'+v.заточка:'')
        const подпись=K.места[k]+' · '+описание(x)+(замена?' → '+описание(замена.после):'')
        return '<button class="slot'+(замена?' change':'')+'" style="--tint:'+x.цвет+'" aria-pressed="'+(x.i===семья()&&x.j===выбор[глава].j||x.i===null&&выбор[глава].меч!==undefined)+'" id="slot'+k+'" data-slot="'+k+'" aria-label="'+подпись+'">'+рисунок(x)+'<span>'+ярлык(k)+'</span></button>'
      }).join('')
    }
  }
  function список(с) {
    const вещи=K.варианты(глава)
    поле('#size',вещи.flat().length+' '+части(вещи.flat().length))
    const состав=с.счёт.filter(Boolean)
    if(с.вещи[0].i===null)состав.push('✦')
    поле('#mix',состав.join(состав.length>4?'+':' + '))
    поле('#wardHint',глава===4?'Выберите комплект или одну его часть.':'Найдены все части. Надеть можно 16.')
    $('#families').innerHTML=вещи.map((в,i)=>{
      const x=K.список[i], собран=с.счёт[i], ступени=Math.floor(собран/2)
      const эффект=прибавки(с.бонусы[i])||'Нет бонусов'
      const линия=в.map((_,n)=>'<i class="'+(n<собран?'lit':'')+'"></i>').join('')
      return '<button id="suit'+i+'" class="suit" data-suit="'+i+'" style="--tint:'+x.цвет+'" aria-pressed="'+(i===семья())+'" data-hint="'+x.имя+' · надето '+собран+' из '+в.length+' · '+эффект+'">'+
        '<span class="seal">'+герб(i)+'</span><span class="entry" data-set-label="'+x.имя+'">'+x.имя+'<small>'+(ступени?'Бонусов · '+ступени:'Нет бонусов')+'</small></span><b>'+собран+'/'+в.length+'</b><span class="meter" aria-hidden="true">'+линия+'</span></button>'
    }).join('')
    $('#blade').hidden=глава===4
    $('#blade').setAttribute('aria-pressed',String(выбор[глава].меч!==undefined))
  }
  function комплект(с) {
    const {i,j}=выбор[глава]
    const x=K.список[i], в=K.варианты(глава)[i]
    поле('#family',x.имя)
    Object.assign($('#family').dataset,{setName:x.имя,setCount:с.счёт[i],setLimit:в.length,setSource:в[j]?.n??'',setSlot:в[j]?.k??''})
    $('#parts').style.setProperty('--tint',x.цвет)
    $('#family').style.color=x.цвет
    $('#whole').disabled=j===undefined
    $('#pieces').innerHTML=x.места.map((k,n)=>{
      const стоит=в[n]&&с.вещи[k].id===в[n].id
      const где=в[n]?Smithing.метка(в[n].n):'Глава V'
      const подпись=K.места[k]+' · '+где+(стоит?' · надето':в[n]?' · в сумке':' · закрыто')
      if(!в[n])return '<button class="piece locked" disabled data-hint="'+подпись+'">'+значок('lockIcon')+'<span>В V главе</span></button>'
      return '<button class="piece" id="part'+n+'" data-part="'+n+'" aria-pressed="'+(n===j)+'" aria-label="'+подпись+'">'+
        рисунок(в[n],стоит)+'<span>'+ярлык(k)+'</span></button>'
    }).join('')
    const недостаёт=в.filter(x=>с.вещи[x.k].id!==x.id)
    const часть=в[j]??недостаёт[0]
    if(j===undefined&&недостаёт.length>1){
      const однаПара=недостаёт.length===2&&недостаёт[0].n===недостаёт[1].n
      поле('#source','В сумке · '+(однаПара?недостаёт.map(v=>K.места[v.k]).join(', ')+' · '+Smithing.метка(часть.n):недостаёт.length+' '+части(недостаёт.length)))
    }else поле('#source',часть?(с.вещи[часть.k].id===часть.id?'Надето':'В сумке')+' · '+K.места[часть.k]+' · '+Smithing.метка(часть.n):'Все доступные части надеты')
    $('#levels').innerHTML=K.пороги.map((n,t)=>{
      const порог=n>в.length?'future':с.счёт[i]>=n?'on':план.после.счёт[i]>=n?'gain':''
      const статус=порог==='on'?'Действует':порог==='gain'?'После замены':порог==='future'?'В V главе':'Ещё '+(n-с.счёт[i])
      const эффект=K.эффекты[x.имя][t]
      return '<span class="'+порог+'" data-hint="'+n+' '+части(n)+' · '+прибавки(эффект)+' · '+статус+'">'+
        '<span>'+n+' '+части(n)+'</span><b>'+прибавки(эффект,'<br>')+'</b><small>'+статус+'</small></span>'
    }).join('')
  }
  let оружие=[]
  function клинок(с) {
    const меч=выбор[глава].меч
    for(const к of все('[data-sharp]'))к.setAttribute('aria-pressed',String(Number(к.dataset.sharp)===меч))
    const до=итог?.замены[0]?.до??с.вещи[0],после=итог?.замены[0]?.после??план.замены[0]?.после??до
    оружие=[до,после]
    $('#compare').innerHTML=оружие.map((x,i)=>
      '<div class="weapon"><small>'+(итог?(i?'Надето':'Было'):(i?'Примерка':'Надето'))+'</small>'+
      '<button class="weaponIcon" id="weapon'+i+'" data-weapon="'+i+'" aria-label="'+x.имя+' +'+(x.заточка??5)+' · свойства">'+рисунок(x)+'</button>'+
      '<b style="color:'+x.цвет+'">'+(x.i===null?x.имя:'Клинок · '+название(x.имя,с.счёт[x.i],x))+' +'+(x.заточка??5)+'</b>'+
      '<span>Удар <strong>'+x.удар+'</strong></span></div>').join('')
    поле('#effect','V–30 · Эпический. По силе как легендарный.')
  }
  function сводка() {
    const {до,после,замены}=итог??план
    const разница=(а,б)=>б.map((v,k)=>v-а[k])
    const строка=(имя,значения)=>'<div>'+имя+значения.map(v=>дельта(v)||'<span class="same">—</span>').join('')+'</div>'
    const строки=[], безПрибавки=[]
    до.счёт.forEach((v,i)=>{
      const n=после.счёт[i], x=K.список[i]
      if(замены.length?v===n:n<2)return
      const состав=замены.length?v+' → '+n:n+' '+части(n)
      const имя='<span class="fam" style="--tint:'+x.цвет+'">'+название(x.имя,итог?n:v)+' <em>'+состав+'</em></span>'
      const эффект=замены.length?разница(до.бонусы[i],после.бонусы[i]):после.бонусы[i]
      const раздел=эффект.some(Boolean)?строки:безПрибавки
      раздел.push(строка(имя,эффект))
    })
    строки.push(...безПрибавки)
    const предметы=разница(до.предметы,после.предметы)
    if(предметы.some(Boolean))строки.unshift(строка('<span>Удар клинка</span>',предметы))
    const заголовок=итог?'Надето':замены.length?'После замены':'Бонусы сейчас'
    $('#forecast').classList.toggle('many',строки.length>3)
    $('#forecast').innerHTML='<div class="columns"><h3>'+заголовок+'</h3>'+названия.map(v=>'<span>'+v+'</span>').join('')+'</div>'+строки.join('')
    $('#forecast').scrollTop=0
    $('#results').innerHTML=K.показатели.map((имя,i)=>{
      const д=после.сумма[i]-до.сумма[i]
      return '<div><span>'+имя+'</span><strong>'+(д?до.сумма[i]+' <i>→</i> ':'')+после.сумма[i]+' '+дельта(д)+'</strong></div>'
    }).join('')
    поле('#trialMsg',итог?'Вещи заменены':замены.length?'К замене · '+замены.length+' '+части(замены.length):'Без изменений')
    const n=план.замены.length
    поле('#apply',итог?'Готово':!n?'Уже надето':выбор[глава].меч?'Надеть клинок':n===1?'Надеть вещь':'Надеть '+n+' '+части(n))
    $('#apply').disabled=!n
  }
  function подсказкиКомплектов() {
    const блок=$('#gearTip'), тело=$('#tipBody'), крест=$('#tipClose')
    const данные=new WeakMap()
    let источник=null, удержание=false, ожидание, возврат=false, ждатьДвижения=false

    function содержание({x,с,метка}) {
      const {i,k}=x, меч=i===null
      const имя=меч?x.имя+' +'+x.заточка:k===0?'Клинок +5':k===14?'Печать «'+x.имя+'»':K.места[k]
      const числа=k===0?[['Удар',x.удар]]:K.свойства(x).map((v,n)=>[K.показатели[n],v])
      const шапка='<div class="tipTop">'+рисунок(x)+'<div><b id="itemName">'+имя+'</b><small>'+метка+' · '+Smithing.метка(x.n)+'</small></div></div>'+
        '<div class="tipStats">'+числа.map(([название,v])=>'<span>'+название+' <strong>+'+v+'</strong></span>').join('')+'</div>'
      if(меч)return шапка+'<p class="special">✦ Уникальный · без комплекта</p>'+
        '<p class="tipNote">Эпический клинок с силой легендарного. Не даёт части комплекта.</p>'
      const семья=K.список[i], надето=с.счёт[i], доступно=K.предел(глава)
      const строки=K.пороги.map((n,t)=>{
        const активно=n<=надето
        const статус=активно?'Действует':n>доступно?'Глава V':'Ещё '+(n-надето)
        const эффект=прибавки(K.эффекты[семья.имя][t],'<br><i aria-hidden="true"> · </i>')
        return '<div class="tier'+(активно?' active':'')+'" data-step="'+n+'"><span>'+n+' '+части(n)+'</span><b>'+эффект+'</b><span>'+статус+'</span></div>'
      }).join('')
      return шапка+'<div class="tipSet">'+герб(i)+'<b>'+название(семья.имя,надето,x)+'</b><span>Надето '+надето+' из '+доступно+'</span></div>'+
        '<p class="tipNote">Бонусы за части складываются</p>'+строки+
        '<div class="prize"><span>Сейчас</span><b>'+(прибавки(с.бонусы[i],'<i> · </i>')||'Нет бонусов')+'</b></div>'
    }
    function разместить() {
      if(!источник||блок.hidden)return
      if(удержание&&getComputedStyle(блок).position!=='fixed'){
        блок.style.width=блок.style.maxHeight=блок.style.left=блок.style.top=''
        return
      }
      // Примерку обеих сторон оставляем доступной для следующего наведения.
      const ряд=источник.closest('#compare,#pieces')
      const a=источник.getBoundingClientRect(), область=$('#frame').getBoundingClientRect()
      const начало=ряд?ряд.getBoundingClientRect().left:a.left
      const слева=начало-15, справа=innerWidth-a.right-15
      // Со стороны сравнения оставляем открытым выбор заточки и всего
      // комплекта. В узком окне для первой части хватает места над героиней.
      const влево=слева>=286||слева>=справа||источник.closest('.inspect')&&слева>=210
      const действия=$($('#parts').hidden?'.temper':'#whole').getBoundingClientRect()
      const клинок=$('#blade').getBoundingClientRect()
      const снизу=клинок.width&&клинок.top>область.top+область.height/2
      const край=(снизу?Math.min(действия.left,клинок.left):действия.left)-a.right-16
      const ширина=Math.min(338,влево?слева:край>=210?край:справа)
      const ниже=!влево&&!снизу&&клинок.width&&a.right+ширина+12>клинок.left
      const верх=Math.max(6,область.top+5,ниже?клинок.bottom+4:0)
      const низ=Math.min(innerHeight-6,область.bottom-5)
      блок.style.width=ширина+'px'
      блок.style.maxHeight=(низ-верх)+'px'
      блок.style.left=(влево?начало-ширина-8:a.right+8)+'px'
      блок.style.top=Math.max(верх,Math.min(низ-блок.offsetHeight,(a.top+a.bottom-блок.offsetHeight)/2))+'px'
    }
    function убрать(вернуть=false) {
      clearTimeout(ожидание)
      const кнопка=источник
      источник=null
      удержание=false
      блок.hidden=true
      крест.hidden=true
      блок.classList.remove('pinned')
      кнопка?.setAttribute('aria-expanded','false')
      кнопка?.removeAttribute('aria-describedby')
      if(кнопка&&history.state?.setCard?.gear===кнопка.id){
        history.replaceState({...history.state,setCard:null},'')
      }
      if(вернуть&&кнопка?.isConnected){
        ждатьДвижения=true
        возврат=true
        кнопка.focus({preventScroll:true})
        возврат=false
      }
    }
    function открыть(кнопка,фиксировать=false) {
      if(возврат||!кнопка.isConnected||!данные.has(кнопка)||удержание&&!фиксировать)return
      clearTimeout(ожидание)
      if(источник!==кнопка)убрать()
      источник=кнопка
      удержание=фиксировать
      const д=данные.get(кнопка)
      блок.style.setProperty('--edge',д.x.цвет)
      if(блок.hidden)тело.innerHTML=содержание(д)
      блок.classList.toggle('pinned',удержание)
      блок.setAttribute('role',удержание?'region':'tooltip')
      крест.hidden=!удержание
      поле('#tipAction',удержание?'Карточка закреплена · Esc':'Нажмите, чтобы закрепить')
      блок.hidden=false
      блок.scrollTop=0
      кнопка.setAttribute('aria-expanded','true')
      кнопка.setAttribute('aria-describedby','tipBody')
      разместить()
    }
    function закрепить(кнопка,клавиатура) {
      открыть(кнопка,true)
      if(клавиатура)крест.focus({preventScroll:true})
    }
    function уход() {
      clearTimeout(ожидание)
      if(!удержание)ожидание=setTimeout(()=>{
        if(!блок.querySelector('[data-set-name][aria-expanded=true]')) убрать()
      },220)
    }
    function наполнить(с,меч) {
      const привязать=(к,x,метка)=>{
        данные.set(к,{x,с,метка})
        к.removeAttribute('title')
        к.setAttribute('aria-controls','gearTip')
        к.setAttribute('aria-expanded','false')
        к.addEventListener('pointerenter',e=>{
          if(e.pointerType==='touch'||удержание||ждатьДвижения)return
          навести(к)
        })
        к.addEventListener('pointerleave',()=>{if(!ждатьДвижения)уход()})
        к.addEventListener('focus',()=>{
          // При нажатии мышью не сдвигаем колонки между нажатием и отпусканием.
          if(удержание&&!ждатьДвижения)return
          if(удержание&&источник!==к)убрать()
          if(!возврат)навести(к)
        })
        к.addEventListener('blur',уход)
      }
      for(const к of все('[data-slot]'))привязать(к,с.вещи[к.dataset.slot],'Надето')
      if(меч){
        for(const [j,к] of все('[data-weapon]').entries()){
          const x=оружие[j], сейчас=с.вещи[0]
          const надето=сейчас.id===x.id&&сейчас.заточка===x.заточка
          привязать(к,x,надето?'Надето':итог?'Было':'Примерка')
        }
      }else{
        const вещи=K.варианты(глава)[семья()]
        for(const к of все('[data-part]')){
          const x=вещи[к.dataset.part]
          привязать(к,x,с.вещи[x.k].id===x.id?'Надето':'В сумке')
        }
      }
    }
    function навести(к) {
      clearTimeout(ожидание)
      ожидание=setTimeout(()=>открыть(к),700)
    }
    // Закрытие карточки иногда возвращает под неподвижный указатель
    // другую вещь. До движения мыши карточкой управляет клавиатура.
    document.addEventListener('pointermove',e=>{
      if(!ждатьДвижения||e.pointerType==='touch'||(!e.movementX&&!e.movementY))return
      ждатьДвижения=false
      const к=e.target.closest('[aria-controls="gearTip"]')
      if(к&&!удержание)навести(к)
    })
    document.addEventListener('pointerdown',e=>{ждатьДвижения=!!e.target.closest('#setCard')},true)
    блок.addEventListener('pointerenter',()=>clearTimeout(ожидание))
    блок.addEventListener('pointerleave',уход)
    блок.addEventListener('click',e=>{
      e.stopPropagation()
      if(источник&&!удержание&&!e.target.closest('button'))закрепить(источник,false)
    })
    крест.addEventListener('click',()=>убрать(true))
    document.addEventListener('click',e=>{
      if(источник&&!блок.contains(e.target)&&!e.target.closest('[aria-controls="gearTip"]'))убрать()
    })
    document.addEventListener('focusin',e=>{
      if(e.target.closest('#setCard'))return
      if(источник&&(!удержание||ждатьДвижения)&&e.target!==источник&&!блок.contains(e.target))убрать()
    },true)
    document.addEventListener('keydown',e=>{
      ждатьДвижения=true
      clearTimeout(ожидание)
      if(e.key==='Escape'&&источник){
        e.stopImmediatePropagation()
        e.preventDefault()
        убрать(true)
      }else if(e.key==='Tab'&&document.activeElement===крест&&(e.shiftKey||!блок.querySelector('[data-set-name]'))){
        убрать(true)
      }
    },true)
    window.addEventListener('resize',разместить)
    window.addEventListener('scroll',разместить,true)
    return {наполнить,убрать,закрепить}
  }
  const карты=подсказкиКомплектов()
  function показать() {
    const фокус=document.activeElement.id
    карты.убрать()
    const пример=стадии[глава], с=пример.снимок(), меч=выбор[глава].меч
    план=пример.план(выбор[глава])
    for(const к of все('[data-chapter]'))к.setAttribute('aria-pressed',String(Number(к.dataset.chapter)===глава))
    $('#undo').disabled=!с.отмена
    $('#parts').hidden=!!меч
    $('#unique').hidden=!меч
    наполнение(с)
    список(с)
    if(меч)клинок(с)
    else комплект(с)
    сводка()
    карты.наполнить(с,меч)
    history.replaceState({...history.state,sets:{глава,выбор,замены,итог:!!итог}},'')
    if(фокус && document.activeElement===document.body)document.getElementById(фокус)?.focus({preventScroll:true})
  }
  $('main').addEventListener('click',e=>{
    const к=e.target.closest('button')
    if(!к||к.disabled||e.detail>1)return
    const d=к.dataset
    if(d.chapter){глава=Number(d.chapter);выбрать(выбор[глава])}
    if(d.suit)выбрать({i:Number(d.suit)})
    if(d.part)выбрать({i:семья(),j:Number(d.part)})
    if(d.sharp)выбрать({меч:Number(d.sharp)})
    if(d.slot){
      const x=стадии[глава].снимок().вещи[Number(d.slot)]
      выбрать(x.i===null?{меч:x.заточка}:{i:x.i,j:x.j})
    }
    if(d.slot!==undefined||d.part!==undefined||d.weapon!==undefined){
      карты.закрепить(document.getElementById(к.id),e.detail===0)
    }
    if(к.id==='whole'){
      выбрать({i:семья()})
      $('#suit'+семья()).focus({preventScroll:true})
    }
    if(к.id==='blade')выбрать({меч:стадии[глава].снимок().вещи[0].заточка??5})
    if(к.id==='apply'&&стадии[глава].применить(план)){
      замены[глава].push(план.запрос)
      итог=план
      показать()
      $('#undo').focus({preventScroll:true})
    }
    if(к.id==='undo'&&стадии[глава].отменить()){
      замены[глава].pop()
      итог=null
      показать()
      const цель=!$('#apply').disabled?'#apply':выбор[глава].меч?'[data-sharp][aria-pressed=true]':выбор[глава].j!==undefined?'#part'+выбор[глава].j:'#suit'+семья()
      $(цель).focus({preventScroll:true})
    }
  })
  // Стрелки перемещают фокус в пределах текущей группы, не меняя примерку.
  document.addEventListener('keydown',e=>{
    if(e.repeat&&['Enter',' '].includes(e.key))e.preventDefault()
    if(e.ctrlKey||e.altKey||e.metaKey||e.shiftKey)return
    if(!['ArrowLeft','ArrowRight','ArrowUp','ArrowDown','Home','End'].includes(e.key))return
    const группа=['[data-chapter]','[data-slot]','[data-suit]','[data-part]','[data-sharp]'].find(s=>e.target.matches(s))
    if(!группа)return
    const кнопки=все(группа)
    const n=кнопки.indexOf(e.target)
    const сетка=группа==='[data-suit]'?getComputedStyle($('#families')).gridTemplateColumns.split(' ').length:1
    const шаг=группа==='[data-part]'?4:сетка
    const вбок=группа==='[data-slot]'?8:1
    const вверх=группа==='[data-slot]'?1:шаг
    const цели={ArrowLeft:n-вбок, ArrowRight:n+вбок, ArrowUp:n-вверх, ArrowDown:n+вверх, Home:0, End:кнопки.length-1}
    e.preventDefault()
    кнопки[цели[e.key]]?.focus({preventScroll:true})
  })
  показать()
  const предмет=document.getElementById(history.state?.setCard?.gear)
  if(предмет?.offsetWidth)карты.закрепить(предмет,false)
})()
