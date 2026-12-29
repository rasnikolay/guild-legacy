'use strict'

// Имена в сравнении меняются вместе с вещами, поэтому слушаем и кнопки,
// которые появятся после замены. Клик по имени только закрепляет карточку.
;(()=>{
  const селектор='button[data-set-name]'
  const кнопки=()=>Array.from(document.querySelectorAll(селектор))
  const видна=b=>b?.isConnected && b.getClientRects().length>0
  const панель=document.createElement('aside')
  панель.id='setCard'
  панель.hidden=true
  панель.setAttribute('role','dialog')
  панель.setAttribute('aria-labelledby','setCardTitle')
  панель.innerHTML=
    '<div class="sc-top"><div><strong id="setCardTitle"></strong><small id="setCount"></small></div>'+
    '<button type="button" id="setClose" aria-label="Закрыть карточку комплекта">×</button></div>'+
    '<table aria-label="Бонусы за разные части"><thead><tr><th>Части</th><th>Группа</th><th>Босс</th><th>Защита</th></tr></thead>'+
    '<tbody></tbody><tfoot></tfoot></table>'+
    '<div id="setSource"><button type="button" aria-label="Предыдущая часть">‹</button>'+
    '<div aria-live="polite"><small></small><b></b></div><button type="button" aria-label="Следующая часть">›</button></div>'+
    '<div class="sc-actions"><button type="button" id="setFavorite" aria-pressed="false"></button>'+
    '<button type="button" id="setMap">На карте</button></div>'
  document.body.append(панель)
  const $=s=>панель.querySelector(s)
  const звезда=$('#setFavorite'), карта=$('#setMap'), крест=$('#setClose')
  let кнопка=null, ожидание, уход, закреплена=false, возврат=false, имя='', список=[], номер=0
  let сКарты=null

  function отметить() {
    const любимый=Favorite.текущий()
    for(const b of кнопки()){
      b.setAttribute('aria-haspopup','dialog')
      b.setAttribute('aria-controls',панель.id)
      b.setAttribute('aria-expanded',String(b===кнопка&&!панель.hidden))
      const активен=b.dataset.setName===любимый
      b.toggleAttribute('data-favorite',активен)
      b.setAttribute('aria-label',b.dataset.setName+(активен?' · избранный комплект':' · бонусы комплекта'))
    }
    for(const знак of document.querySelectorAll('[data-set-label]')){
      знак.toggleAttribute('data-favorite',знак.dataset.setLabel===любимый)
    }
    if(панель.hidden) return
    const выбран=любимый===имя
    звезда.setAttribute('aria-pressed',String(выбран))
    звезда.textContent=выбран?'Убрать из избранного':любимый?'Заменить «'+любимый+'»':'В избранное'
    звезда.setAttribute('aria-label',выбран?'Убрать «'+имя+'» из избранного':
      'Сделать «'+имя+'» избранным'+(любимый?' вместо «'+любимый+'»':''))
    карта.disabled=!выбран
    карта.setAttribute('aria-label',выбран?'На карте':'На карте · сначала добавьте в избранное')
  }
  function разместить() {
    if(панель.hidden) return
    if(!видна(кнопка)) return закрыть()
    const a=кнопка.getBoundingClientRect()
    const место=Math.floor(Math.max(a.left,innerWidth-a.right)-14)
    панель.style.width=Math.min(346,место>=240?место:innerWidth-16)+'px'
    const w=панель.offsetWidth, h=панель.offsetHeight
    let x=a.left>=w+14?a.left-w-6:a.right+6, y=a.top+(a.height-h)/2
    if(место<w){
      x=a.left+(a.width-w)/2
      y=a.top>innerHeight-a.bottom?a.top-h-6:a.bottom+6
    }
    панель.style.left=Math.max(8,Math.min(x,innerWidth-w-8))+'px'
    панель.style.top=Math.max(8,Math.min(y,innerHeight-h-8))+'px'
  }
  function источник(i,выбран=false) {
    номер=(i+список.length)%список.length
    const x=список[номер]
    if(выбран&&кнопка===сКарты&&history.state?.setCard){
      const setCard={...history.state.setCard,слот:x.слот}
      history.replaceState({...history.state,setCard},'')
    }
    const качество=имя==='Киль'||имя==='Буревестник'
    $('#setSource small').textContent=(качество?'Легендарное качество':'Источник части')+' · '+(номер+1)+' / '+список.length
    $('#setSource b').textContent=(качество?'С ':'')+Smithing.метка(x.n)+' · '+x.имя
  }
  function фокус(b) {
    возврат=true
    b.focus({preventScroll:true})
    возврат=false
  }
  function закрыть(вернуть=false) {
    clearTimeout(ожидание)
    clearTimeout(уход)
    const b=кнопка
    кнопка=null
    панель.hidden=true
    закреплена=false
    b?.setAttribute('aria-expanded','false')
    if(вернуть&&видна(b)) фокус(b)
  }
  function открыть(b,сразу=false) {
    if(!видна(b)||b.disabled||document.hidden) return закрыть()
    clearTimeout(ожидание)
    clearTimeout(уход)
    const набор=b.dataset.setName
    if(!Favorite.источники(набор).length) return закрыть()
    if(кнопка!==b) закрыть()
    кнопка=b
    закреплена=сразу
    if(панель.hidden){
      имя=набор
      список=Favorite.источники(имя)
      const число=Math.min(8,Math.max(0,Number(b.dataset.setCount)||0))
      const сумма=[0,0,0]
      const ячейки=ряд=>ряд.map(v=>'<td>'+(v?'+'+v:'—')+'</td>').join('')
      $('#setCardTitle').textContent=имя
      const предел=Number(b.dataset.setLimit)||8
      $('#setCount').textContent='Надето '+число+' из '+предел+' · '+(предел<8?'8 частей с главы V':'бонусы складываются')
      $('tbody').innerHTML=SetEffects[имя].map((ряд,i)=>{
        const порог=2*(i+1), действует=число>=порог
        if(действует) ряд.forEach((v,k)=>сумма[k]+=v)
        return '<tr class="'+(действует?'sc-on':'')+'"><th scope="row">'+(действует?'✓ ':'')+порог+'</th>'+ячейки(ряд)+'</tr>'
      }).join('')
      $('tfoot').innerHTML='<tr><th scope="row">Сейчас</th>'+ячейки(сумма)+'</tr>'
      const слот=Number(b.dataset.setSlot||NaN)
      const этап=Number(b.dataset.setSource)
      const часть=список.findIndex(x=>x.слот===слот&&(!этап||x.n===этап))
      const точка=b===сКарты?history.state?.setCard:null
      const назад=точка?.имя===имя?список.findIndex(x=>x.слот===точка.слот):-1
      источник(назад>=0?назад:часть>=0?часть:Math.max(0,список.findIndex(x=>x.n===этап)))
      const родитель=b.closest('dialog[open]')||document.body
      if(панель.parentElement!==родитель) родитель.append(панель)
      панель.hidden=false
      панель.scrollTop=0
      отметить()
      разместить()
    }
    if(сразу) крест.focus({preventScroll:true})
  }
  function позже(b) {
    if(возврат||закреплена||кнопка===b||b.disabled) return
    закрыть()
    кнопка=b
    ожидание=setTimeout(()=>открыть(b),700)
  }
  function покинуть(e) {
    if(!кнопка||закреплена||!(кнопка.contains(e.target)||панель.contains(e.target))) return
    if(кнопка.contains(e.relatedTarget)||панель.contains(e.relatedTarget)) return
    if(панель.hidden) return закрыть()
    clearTimeout(уход)
    уход=setTimeout(()=>закрыть(),220)
  }
  document.addEventListener('pointerover',e=>{
    if(e.pointerType==='touch') return
    const b=e.target.closest(селектор)
    if(панель.contains(e.target)||b===кнопка) clearTimeout(уход)
    if(b) позже(b)
  })
  document.addEventListener('pointerout',покинуть)
  document.addEventListener('focusin',e=>{
    const b=e.target.closest(селектор)
    if(панель.contains(e.target)) return clearTimeout(уход)
    if(b!==кнопка && !возврат) закрыть()
    if(b) позже(b)
  })
  document.addEventListener('focusout',покинуть)
  window.addEventListener('click',e=>{
    const b=e.target.closest(селектор)
    if(сКарты&&b!==сКарты&&!панель.contains(e.target)&&e.target.closest('button')){
      сКарты=null
      if(history.state?.setCard) history.replaceState({...history.state,setCard:null},'')
    }
    if(b){
      e.preventDefault()
      e.stopPropagation()
      открыть(b,true)
    }else if(!панель.contains(e.target)) закрыть()
  },true)
  панель.addEventListener('click',e=>{
    e.stopPropagation()
    if(!панель.hidden) закреплена=true
  })
  крест.addEventListener('click',()=>закрыть(true))
  звезда.addEventListener('click',e=>{
    if(e.detail<2) Favorite.выбрать(Favorite.текущий()===имя?'':имя)
  })
  $('#setSource button:first-child').addEventListener('click',()=>источник(номер-1,true))
  $('#setSource button:last-child').addEventListener('click',()=>источник(номер+1,true))
  карта.addEventListener('click',()=>{
    if(Favorite.текущий()!==имя) return
    const рядом=кнопки().filter(b=>видна(b)&&b.dataset.setName===имя)
    const вещь=кнопка.closest('#gearTip')||document.querySelector('#gearTip.pinned')
    const gear=вещь?document.querySelector('[aria-controls="gearTip"][aria-expanded="true"]')?.id:null
    const itemTip=!!кнопка.closest('#itemTip')
    const setCard={имя,id:кнопка.id,индекс:рядом.indexOf(кнопка),gear,itemTip,слот:список[номер].слот}
    history.replaceState({...history.state,setCard},'')
    Favorite.наКарту(список[номер].n)
  })
  window.addEventListener('keydown',e=>{
    if(!кнопка) return
    if(e.key==='Escape'){
      if(панель.hidden) return закрыть()
      e.preventDefault()
      e.stopImmediatePropagation()
      закрыть(true)
    }else if(e.key==='Tab'&&!панель.hidden){
      if(!e.shiftKey&&e.target===кнопка){
        e.preventDefault()
        открыть(кнопка,true)
      }else if((e.shiftKey&&e.target===крест)||(!e.shiftKey&&e.target===(карта.disabled?звезда:карта))){
        закрыть(true)
      }
    }else if(e.repeat&&(e.key==='Enter'||e.key===' ')) e.preventDefault()
  },true)
  window.addEventListener('favoritechange',()=>{отметить();разместить()})
  window.addEventListener('resize',разместить)
  window.addEventListener('scroll',разместить,true)
  window.addEventListener('pagehide',()=>закрыть())
  window.addEventListener('pageshow',()=>requestAnimationFrame(()=>{
    // Эта запись нужна и при повторном «Вперёд → Назад» без действий в примерке.
    const точка=history.state?.setCard
    if(!точка) return
    const варианты=кнопки().filter(b=>видна(b)&&b.dataset.setName===точка.имя)
    сКарты=точка.itemTip?варианты.find(b=>b.closest('#itemTip')):
      варианты.find(b=>b.id&&b.id===точка.id)??варианты[точка.индекс]??варианты[0]
    if(сКарты) фокус(сКарты)
  }))
  new MutationObserver(записи=>{
    if(записи.every(x=>панель.contains(x.target))) return
    if(кнопка&&(!видна(кнопка)||(!панель.hidden&&кнопка.dataset.setName!==имя))) закрыть()
    отметить()
  }).observe(document.body,{subtree:true,childList:true,attributes:true,attributeFilter:['data-set-name','hidden','open']})
  отметить()
})()
