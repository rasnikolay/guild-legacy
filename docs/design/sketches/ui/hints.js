'use strict'

// Неблокирующие пояснения. Карточка предмета с действиями использует ту же
// задержку, но сама отвечает за переход мышью на карточку и закрепление.
;(() => {
  const delay=700
  let owner=null, timer=0, previous=null, fromFocus=false, anchor=null, pointer=null
  const tip=document.createElement('div')
  tip.id='guildHint'
  tip.setAttribute('role','tooltip')
  tip.setAttribute('lang','ru')
  tip.style.cssText='position:fixed;z-index:2147483640;padding:10px 14px;box-sizing:border-box;width:max-content;max-width:min(322px,calc(100vw - 16px));pointer-events:none;overflow-wrap:anywhere;white-space:pre-line;background:linear-gradient(125deg,#2c231c,#141415 76%);color:#fff3dc;border:1px solid #d5a763;border-radius:6px;box-shadow:0 6px 24px #000b;font:500 clamp(13px,1vw,16px)/1.4 system-ui,sans-serif;text-align:left;letter-spacing:normal'
  const watch=new MutationObserver(()=>{
    if(owner&&(!owner.isConnected||!owner.getClientRects().length||tip.textContent!==owner.dataset.hint))clear()
  })
  function clear(){
    clearTimeout(timer)
    watch.disconnect()
    if(tip.isConnected || previous!==null){
      if(previous===null)owner?.removeAttribute('aria-describedby')
      else owner?.setAttribute('aria-describedby',previous)
    }
    tip.remove()
    owner=null
    previous=null
  }
  function show(){
    if(!owner?.isConnected || !owner.dataset.hint || !owner.getClientRects().length || document.hidden)return clear()
    const c=owner.getBoundingClientRect()
    anchor=c
    if(c.bottom<=0 || c.top>=innerHeight || c.right<=0 || c.left>=innerWidth)return clear()
    tip.textContent=owner.dataset.hint
    tip.style.left='0px'
    tip.style.top='0px'
    ;(owner.closest('dialog[open]')||document.body).append(tip)
    const w=tip.offsetWidth,h=tip.offsetHeight
    const above=c.top-h-8, below=c.bottom+8
    const x=Math.max(8,Math.min(innerWidth-w-8,c.left+(c.width-w)/2))
    const y=above>=8?above:below+h+8<=innerHeight?below:Math.max(8,Math.min(innerHeight-h-8,above))
    tip.style.left=x+'px'
    tip.style.top=y+'px'
    previous=owner.getAttribute('aria-describedby')
    owner.setAttribute('aria-describedby',[previous,tip.id].filter(Boolean).join(' '))
    watch.observe(document.body,{subtree:true,childList:true,attributes:true,attributeFilter:['hidden','open','data-hint']})
  }
  function enter(e){
    if(e.pointerType==='touch'||(e.type==='pointerover'&&fromFocus&&owner?.contains(document.activeElement)))return
    const next=e.target.closest?.('[data-hint]')
    if(!next || next===owner || next.contains(e.relatedTarget))return
    if(e.type==='focusin'&&!e.target.matches(':focus-visible'))return
    clear()
    owner=next
    fromFocus=e.type==='focusin'
    timer=setTimeout(show,delay)
  }
  function leave(e){
    if(e.type==='pointerout'&&fromFocus&&owner?.contains(document.activeElement))return
    if(owner?.contains(e.target)&&!owner.contains(e.relatedTarget))clear()
  }
  document.addEventListener('pointermove',e=>{
    if(owner&&fromFocus&&e.pointerType!=='touch'&&(!pointer||pointer.x!==e.clientX||pointer.y!==e.clientY)){
      if(!owner.contains(e.target)){
        clear()
        enter(e)
      }else fromFocus=false
    }
    pointer={x:e.clientX,y:e.clientY}
  },true)
  for(const name of ['pointerover','focusin'])document.addEventListener(name,enter,true)
  for(const name of ['pointerout','focusout'])document.addEventListener(name,leave,true)
  for(const name of ['pointerdown','pointercancel','wheel','visibilitychange'])document.addEventListener(name,clear,true)
  document.addEventListener('keydown',e=>{
    if(e.key==='Escape'&&tip.isConnected){
      e.preventDefault()
      e.stopImmediatePropagation()
    }
    clear()
  },true)
  document.addEventListener('close',e=>{
    if(owner&&!e.target.open&&e.target.contains(owner))clear()
  },true)
  // При Tab браузер сам докручивает строку до видимой части списка.
  document.addEventListener('scroll',()=>{
    if(fromFocus&&owner?.contains(document.activeElement)){
      if(!tip.isConnected)return
      const now=owner.getBoundingClientRect()
      if(anchor&&anchor.x===now.x&&anchor.y===now.y)return
    }
    clear()
  },true)
  for(const name of ['blur','resize','pagehide'])window.addEventListener(name,clear)
  window.GuildHints=Object.freeze({delay,clear})
})()
