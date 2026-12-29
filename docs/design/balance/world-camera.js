'use strict'

// Один рисунок, две системы координат. Камера трансформирует пейзаж,
// подписи следуют за ориентирами и сохраняют размер и область нажатия.
function worldCamera(host,{путь,войти,назад,запрет,сохранить,изображение,метки,сцена}) {
  const узел=q=>host.querySelector(q)
  const безДвижения=matchMedia('(prefers-reduced-motion: reduce)')
  const туман=`<svg id="fog" viewBox="0 0 1672 941" preserveAspectRatio="none" aria-hidden="true">
    <defs>
      <linearGradient id="veil" x1="0" x2=".28" y1=".95" y2=".04">
        <stop stop-color="#648093"/><stop offset=".35" stop-color="#385263"/><stop offset=".78" stop-color="#1b3649"/><stop offset="1" stop-color="#112839"/>
      </linearGradient>
      <radialGradient id="cloud"><stop stop-color="#b6cbd3" stop-opacity=".7"/><stop offset="1" stop-color="#94b7cc" stop-opacity="0"/></radialGradient>
      <filter id="smoke" x="-15%" y="-15%" width="130%" height="130%"><feGaussianBlur stdDeviation="18"/></filter>
    </defs>
    <g filter="url(#smoke)">
      <path d="M-50 -40H1740V1040H1290Q1230 861 1130 773T1022 608Q957 567 1017 481Q1064 442 1033 366Q968 280 899 255Q798 212 703 246Q680 227 639 249Q554 210 521 265Q473 216 351 235T146 148Q63 210 -50 128Z" fill="url(#veil)"/>
      <path d="M-60 -40H1760V1040H1440Q1437 870 1300 814Q1102 765 1168 617T1126 442Q1161 300 1023 272Q963 159 790 185Q693 108 557 179Q366 202 306 139T-60 92Z" fill="#192d3d" opacity=".75"/>
    </g>
    <g fill="url(#cloud)">
      <ellipse cx="433" cy="199" rx="305" ry="76"/><ellipse cx="717" cy="186" rx="206" ry="97"/>
      <ellipse cx="991" cy="267" rx="196" ry="85"/><ellipse cx="1080" cy="463" rx="112" ry="168"/>
      <ellipse cx="1127" cy="628" rx="144" ry="124"/><ellipse cx="1391" cy="766" rx="274" ry="117"/>
      <ellipse cx="1476" cy="424" rx="420" ry="142" opacity=".55"/><ellipse cx="1003" cy="45" rx="442" ry="120" opacity=".58"/>
      <ellipse cx="1439" cy="139" rx="223" ry="92" opacity=".46"/>
    </g>
  </svg>`
  host.classList.add('world-view')
  host.innerHTML=`<div id="surface" aria-hidden="true">
    <img id="panorama" alt="" draggable="false">
    <svg id="discovery" viewBox="0 0 1672 941" preserveAspectRatio="none">
      <path id="scoutPath" fill="none" pathLength="1" d="M860 466 C961 482 1050 512 1014 552 Q983 611 1090 601 T1158 577"/>
    </svg>
    ${туман}
  </div>
  <div id="lands" role="group" aria-label="Главы"></div>
  <nav class="zoom" aria-label="Масштаб карты">
    <button id="zoomIn" aria-label="Приблизить" data-hint="Приблизить к выбранной главе (+)">+</button>
    <button id="overviewZoom" aria-label="Вся карта" data-hint="Вся карта (0)"><svg viewBox="0 0 32 32" width="24" height="24" aria-hidden="true">
      <circle cx="16" cy="16" r="11.5" stroke="currentColor" fill="none" stroke-width="1.5"/>
      <path d="M16 0 18.5 13.5 30 16 18.5 18.5 16 32 13.5 18.5 2 16 13.5 13.5Z" fill="currentColor"/>
      <circle cx="16" cy="16" r="2" fill="#183449"/></svg></button>
    <button id="zoomOut" aria-label="Отдалить" data-hint="Отдалить (−) или выйти из главы">−</button>
  </nav>`
  узел('#panorama').src=изображение
  const мир=узел('#surface'), земли=узел('#lands'), тень=узел('#fog')
  const заЗамком='<svg class="padlock" viewBox="0 0 22 24" aria-hidden="true"><path d="M5 10V7a6 6 0 0 1 12 0v3" fill="none" stroke="currentColor" stroke-width="2.7"/><rect x="2" y="9" width="18" height="13" rx="2" fill="currentColor"/><path d="M11 13v5" stroke="#1b303a" stroke-width="2.5"/></svg>'
  const маркеры=World.главы.map(г=>{
    const b=document.createElement('button')
    b.className='land'
    b.type='button'
    b.dataset.chapter=г.г
    b.id='pin-'+г.key
    b.innerHTML='<span class="beacon" aria-hidden="true"></span><span class="sign">'+заЗамком+
      '<b>'+г.рим+'</b><span class="land-name">'+г.имя+'</span><span class="fav" aria-hidden="true" hidden>★</span></span>'
    b.onclick=e=>{if(e.detail<=1)открыть(г)}
    b.onfocus=()=>{
      if(внутри||открытие||b.hidden||!b.matches(':focus-visible'))return
      цель=г
      if(b.classList.contains('far'))лететь({...г,z:вид.z},350)
    }
    b.onkeydown=e=>{
      const направления={ArrowLeft:[-1,0],ArrowRight:[1,0],ArrowUp:[0,-1],ArrowDown:[0,1]}
      if(!направления[e.key])return
      e.preventDefault()
      const [x,y]=направления[e.key]
      const расстояние=t=>{
        const a=(t.x-г.x)*1672,b=(t.y-г.y)*941
        const вдоль=a*x+b*y,поперёк=Math.abs(a*y-b*x)
        return вдоль>32?вдоль+поперёк*2.7:Infinity
      }
      const сосед=World.главы.filter(t=>путь.видно(t.г)&&isFinite(расстояние(t))).sort((a,b)=>расстояние(a)-расстояние(b))[0]
      if(сосед)маркеры[сосед.г-1].focus({preventScroll:true})
    }
    земли.append(b)
    return b
  })
  let вид=сцена??(путь.видно(6)?World.общий:World.начало), цель=путь.цель(),внутри=null,снаружи=вид
  let кадр=null,анимация=0,открытие=0,ждать=0,ширина=0,высота=0
  let срокЗамка=0
  const отрезок=к=>({x:к.x,y:к.y,z:к.z})
  function отметить(){
    const видимость=путь.видно(6)
    if(!открытие)тень.toggleAttribute('hidden',видимость)
    for(const [i,b] of маркеры.entries()){
      const г=World.главы[i]
      b.hidden=!путь.видно(г.г)
      if(b.hidden)continue
      const можно=путь.вход(г.г), счёт=путь.счёт(г.г)
      const метка=метки?.(г)??''
      b.querySelector('.fav').hidden=!метка
      b.querySelector('.land-name').hidden=!можно
      b.dataset.status=можно?счёт===40?'done':'next':'locked'
      b.setAttribute('aria-disabled',String(!можно))
      const текст='Глава '+г.рим+' · '+(можно?г.имя+' · '+счёт+' из 40':путь.причина(г.г))
      b.setAttribute('aria-label',текст+(метка?' · '+метка:''))
      b.dataset.hint=b.getAttribute('aria-label')
    }
    узел('#discovery').toggleAttribute('hidden',!открытие)
  }
  function размер(){
    ширина=host.clientWidth
    высота=host.clientHeight
    мир.style.width=ширина+'px'
    мир.style.height=высота+'px'
  }
  function показать(к){
    if(!ширина||!высота)return
    кадр=к
    мир.style.transform='translate3d('+к.лево+'px,'+к.верх+'px,0) scale('+(к.ширина/ширина)+','+(к.высота/высота)+')'
    земли.classList.toggle('near',к.z>1.3)
    if(!внутри)for(const [i,b] of маркеры.entries()){
      if(b.hidden)continue
      const г=World.главы[i]
      const x=к.лево+г.x*к.ширина,y=к.верх+г.y*к.высота
      // За границей нельзя случайно нажать знак соседней земли.
      b.classList.toggle('far',x<0||y<0||x>ширина||y>высота)
      b.style.left=Math.max(24,Math.min(ширина-24,x))+'px'
      b.style.top=Math.max(9,Math.min(высота-55,y))+'px'
      // Сдвигаем только подпись. Ромб остаётся привязан к ориентиру.
      b.style.setProperty('--pin-x',b.style.left)
      b.style.setProperty('--map-width',ширина+'px')
    }
  }
  function лететь(к,мс=0){
    cancelAnimationFrame(анимация)
    размер()
    const был=кадр
    const до=World.кадр(ширина,высота,к)
    вид=отрезок(до)
    const время=performance.now()
    const сразу=!был||!мс||безДвижения.matches
    function шаг(t){
      const f=сразу?1:Math.max(0,Math.min(1,(t-время)/мс))
      const r=f*f*(3-2*f)
      const место={}
      for(const ключ in до)место[ключ]=был&&f<1?был[ключ]+(до[ключ]-был[ключ])*r:до[ключ]
      показать(место)
      if(f<1)анимация=requestAnimationFrame(шаг)
      else {анимация=0;сохранить?.(внутри?снаружи:вид)}
    }
    шаг(время)
  }
  function обновить(){отметить();лететь(вид)}
  function открыть(г){
    if(внутри||открытие||!г||!путь.видно(г.г))return
    if(!путь.вход(г.г)){
      if(performance.now()>срокЗамка)запрет(г)
      срокЗамка=performance.now()+360
      return
    }
    войти(г)
  }
  function глава(г,мгновенно=false){
    if(!путь.вход(г.г))return
    if(!внутри)снаружи=вид
    внутри=цель=г
    земли.inert=true
    ждать=performance.now()+560
    host.classList.add('entered')
    узел('#zoomIn').disabled=true
    узел('#zoomOut').disabled=false
    лететь({x:г.x,y:г.y+.024,z:2.85},мгновенно?0:810)
  }
  function обзор({разведка=false,весь=false,фокус=false}={}){
    const точка=внутри
    внутри=null
    цель=разведка?путь.цель():точка??цель
    host.classList.remove('entered')
    земли.inert=false
    узел('#zoomIn').disabled=false
    clearTimeout(открытие)
    открытие=0
    ждать=performance.now()+450
    if(разведка&&!безДвижения.matches){
      тень.removeAttribute('hidden')
      host.classList.add('revealing')
      открытие=setTimeout(()=>{
        открытие=0
        тень.setAttribute('hidden','')
        host.classList.remove('revealing')
        узел('#discovery').setAttribute('hidden','')
      },2180)
    }else host.classList.remove('revealing')
    отметить()
    лететь(разведка||весь?World.общий:точка?снаружи:вид,разведка?1900:640)
    if(фокус)маркеры[цель.г-1].focus({preventScroll:true})
  }
  function масштаб(коэф,x,y,г=null,быстро=false,центрировать=false){
    if(открытие)return
    if(внутри){
      if(коэф<1&&performance.now()>ждать)назад(false)
      return
    }
    if(!кадр||!ширина||!высота)return
    const старый=World.кадр(ширина,высота,вид)
    const над=г??World.ближайшая(старый,x,y)
    if(коэф>1&&вид.z*коэф>=World.порог-.001&&над&&путь.видно(над.г)){
      if(путь.вход(над.г))return открыть(над)
      открыть(над)
    }
    const к=World.увеличить(ширина,высота,вид,коэф,x,y)
    if(центрировать&&г&&коэф>1){к.x=г.x;к.y=г.y}
    лететь(к,быстро?0:195)
  }
  function приблизить(){масштаб(1.38,ширина/2,высота/2,цель,false,true)}
  function отдалить(){
    if(внутри)назад(false)
    else масштаб(.72,ширина/2,высота/2)
  }
  function общий(){
    if(внутри)назад(true)
    else if(!открытие){цель=путь.цель();лететь(World.общий,570)}
  }
  узел('#zoomIn').onclick=приблизить
  узел('#zoomOut').onclick=отдалить
  узел('#overviewZoom').onclick=общий
  host.addEventListener('wheel',e=>{
    if(!e.deltaY||e.target.closest('.zoom'))return
    e.preventDefault()
    if(внутри&&performance.now()<ждать)return
    const b=host.getBoundingClientRect()
    const dy=e.deltaY*(e.deltaMode===1?18:e.deltaMode===2?высота:1)
    const n=Number(e.target.closest('[data-chapter]')?.dataset.chapter)
    масштаб(Math.exp(-Math.max(-.38,Math.min(.38,dy*(e.ctrlKey ? .012 : .0026)))),e.clientX-b.left,e.clientY-b.top,World.главы[n-1])
  },{passive:false})
  const пальцы=new Map()
  let перетаскивание=false,пропустить=false
  const точка=e=>({x:e.clientX,y:e.clientY})
  const размах=([a,b])=>Math.hypot(a.x-b.x,a.y-b.y)
  host.addEventListener('pointerdown',e=>{
    if(!пальцы.size)пропустить=false
    if(e.button!==0||открытие||e.target.closest('.zoom'))return
    пальцы.set(e.pointerId,точка(e))
    if(пальцы.size>1)пропустить=true
  })
  host.addEventListener('pointermove',e=>{
    const была=пальцы.get(e.pointerId)
    if(!была||открытие)return
    const dx=e.clientX-была.x,dy=e.clientY-была.y
    if(!перетаскивание&&пальцы.size===1&&Math.hypot(dx,dy)<5)return
    перетаскивание=пропустить=true
    if(e.isTrusted&&!host.hasPointerCapture(e.pointerId))host.setPointerCapture(e.pointerId)
    host.classList.add('dragging')
    window.GuildHints?.clear()
    const до=[...пальцы.values()]
    пальцы.set(e.pointerId,точка(e))
    if(пальцы.size===2){
      const после=[...пальцы.values()], r=host.getBoundingClientRect()
      масштаб(размах(после)/Math.max(1,размах(до)),(после[0].x+после[1].x)/2-r.left,(после[0].y+после[1].y)/2-r.top,null,true)
    }else if(!внутри&&кадр){
      лететь({x:кадр.x-dx/кадр.ширина,y:кадр.y-dy/кадр.высота,z:кадр.z})
    }
  })
  function конец(e){
    if(e)пальцы.delete(e.pointerId)
    else пальцы.clear()
    if(!пальцы.size){
      if(!e||e.type==='pointercancel')пропустить=false
      перетаскивание=false
      host.classList.remove('dragging')
    }
  }
  for(const тип of ['pointerup','pointercancel','lostpointercapture'])window.addEventListener(тип,конец)
  window.addEventListener('blur',()=>конец())
  host.addEventListener('click',e=>{
    if(пропустить&&e.detail){e.preventDefault();e.stopImmediatePropagation()}
    пропустить=false
  },true)
  host.addEventListener('click',e=>{
    if(внутри||e.target.closest('button')||e.detail>1)return
    const r=host.getBoundingClientRect()
    const г=World.ближайшая(кадр,e.clientX-r.left,e.clientY-r.top)
    if(г)открыть(г)
  })
  document.addEventListener('keydown',e=>{
    if(e.defaultPrevented||e.metaKey||e.ctrlKey||e.altKey||document.querySelector('dialog[open]'))return
    const действие={'+':приблизить,'=':приблизить,'-':отдалить,'0':общий}[e.key]
    if(действие){e.preventDefault();if(!e.repeat)действие()}
  })
  new ResizeObserver(()=>{
    if(ширина!==host.clientWidth||высота!==host.clientHeight)лететь(вид)
  }).observe(host)
  обновить()
  return {глава,обзор,обновить,отметить,вид:()=>внутри?снаружи:вид}
}
