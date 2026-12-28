// Одинарный select хранит значение. После прямого присваивания value вызови .sync().
// bindGuildChoice(select, {sign: 'filter', icons: {value: 'путь SVG'}, breaks: ['value'], align: 'end'})
const bindGuildChoice = (() => {
  const signs = {
    filter:'M3 5H21L14 13V18L10 21V13Z',
    sort:'M4 5H20M4 12H15M4 19H10M19 11V21M16 18L19 21L22 18',
    goal:'M21 12A9 9 0 1 1 12 3M17 12A5 5 0 1 1 12 7M12 12L20 4M16 8V4L19 1V5H23L20 8Z',
    menu:'M5 6H19M5 12H19M5 18H19'
  };
  const attached = new WeakMap();
  let activeClose, serial = 0;
  const make = (cls, parent, tag='div') => {
    const node = document.createElement(tag);
    node.className = 'gl-choice'+(cls ? '-'+cls : '');
    if (parent) parent.append(node);
    return node;
  };
  function glyph(parent, path, cls='sign') {
    const ns = 'http://www.w3.org/2000/svg';
    const svg = document.createElementNS(ns,'svg'), line = document.createElementNS(ns,'path');
    svg.setAttribute('class','gl-choice-'+cls);
    svg.setAttribute('viewBox','0 0 24 24');
    svg.setAttribute('aria-hidden','true');
    line.setAttribute('d',path);
    svg.append(line); parent.append(svg);
  }
  // Нажатие уже поглощено слоем. Последующий click не должен дойти до вещи под ним.
  function shieldRelease(point) {
    const abort = new AbortController();
    const settings = {capture:true,signal:abort.signal};
    const stop = e => { e.preventDefault(); e.stopImmediatePropagation() };
    document.addEventListener('click', e => { if (e.detail) stop(e) },settings);
    document.addEventListener('pointerover', e => {
      if (e.clientX === point.clientX && e.clientY === point.clientY) e.stopImmediatePropagation();
    },settings);
    document.addEventListener('pointerdown', () => abort.abort(), settings);
    setTimeout(() => abort.abort(), 450);
  }
  return function bindGuildChoice(source, {sign='menu',icons={},breaks=[],align='start'}={}) {
    if (attached.has(source)) return attached.get(source);
    if (source.multiple) throw new TypeError('Нужно поле с одиночным выбором');
    const id = source.id || 'gl-choice-'+(++serial);
    const name = source.getAttribute('aria-label') || source.title || source.name || 'Выбор';
    const mark = signs[sign] || signs.menu;
    const trigger = make('',null,'button');
    trigger.type = 'button';
    trigger.id = id+'-choice';
    trigger.dataset.choice = id;
    trigger.setAttribute('role','combobox');
    trigger.setAttribute('aria-label',name);
    trigger.setAttribute('aria-haspopup','listbox');
    trigger.setAttribute('aria-expanded','false');
    glyph(trigger,mark);
    const label = make('label',trigger,'span');
    glyph(trigger,'M5 9L12 16L19 9','caret');
    const previouslyHidden = source.hidden;
    source.classList.add('gl-choice-source');
    source.hidden = true;
    source.after(trigger);
    let layer, pop, list, head, listeners, rows=[], active=-1, search='', last=0;
    const selected = () => rows.findIndex(r=>r.index===source.selectedIndex);
    const enabled = i => !!rows[i] && !rows[i].option.matches(':disabled');
    const normal = text => text.trim().toLocaleLowerCase().replaceAll('ё','е');
    function compact() {
      if (!trigger.offsetWidth) return;
      trigger.classList.remove('gl-choice-slim','gl-choice-tight');
      if (label.scrollWidth > label.clientWidth) trigger.classList.add('gl-choice-tight');
      if (label.scrollWidth > label.clientWidth) trigger.classList.add('gl-choice-slim');
      if (label.scrollWidth > label.clientWidth) trigger.title = label.textContent;
      else trigger.removeAttribute('title');
    }
    function sync() {
      const current = source.options[source.selectedIndex];
      if (label.textContent !== (current?.label || '')) label.textContent = current?.label || '';
      trigger.disabled = source.disabled;
      compact();
      if (layer && (!trigger.offsetWidth || trigger.disabled)) hide(false);
      if (layer) rows.forEach(r=>r.node.setAttribute('aria-selected',String(r.index===source.selectedIndex)));
    }
    function reveal() {
      if (!rows[active]) return;
      const item = rows[active].node.getBoundingClientRect(), box = list.getBoundingClientRect();
      if (item.top < box.top) list.scrollTop -= Math.ceil(box.top-item.top);
      else if (item.bottom > box.bottom) list.scrollTop += Math.ceil(item.bottom-box.bottom);
    }
    function point(i,scroll=true) {
      if (!enabled(i)) return;
      rows[active]?.node.removeAttribute('data-active');
      active=i;
      rows[i].node.setAttribute('data-active','');
      trigger.setAttribute('aria-activedescendant',rows[i].node.id);
      if (scroll) reveal();
    }
    function place() {
      if (!layer) return;
      let rect=trigger.getBoundingClientRect();
      const vp=window.visualViewport;
      const l=(vp?.offsetLeft || 0)+8, t=(vp?.offsetTop || 0)+8;
      const r=l+(vp?.width || document.documentElement.clientWidth)-16;
      const b=t+(vp?.height || document.documentElement.clientHeight)-16;
      if (!rect.width) return hide(false);
      if (rect.top<t || rect.bottom>b || rect.left<l || rect.right>r) {
        trigger.scrollIntoView({block:'nearest',inline:'nearest',behavior:'instant'});
        rect=trigger.getBoundingClientRect();
      }
      if (rect.bottom<t || rect.top>b || rect.right<l || rect.left>r) return hide(false);
      const width=Math.min(r-l,Math.max(236,rect.width));
      const x=Math.max(l,Math.min(r-width,align==='end'?rect.right-width:rect.left));
      pop.style.width=width+'px';
      pop.style.left=x+'px';
      head.hidden=false;
      pop.style.maxHeight='none';
      const desired=Math.min(pop.offsetHeight,338);
      const below=b-rect.bottom-6, above=rect.top-t-6;
      const upward=desired>below && above>below;
      const room=Math.max(0,upward?above:below);
      head.hidden=room<114;
      pop.dataset.side=upward?'above':'below';
      pop.style.maxHeight=Math.min(desired,room<56?b-t:room)+'px';
      const top=upward?rect.top-6-pop.offsetHeight:rect.bottom+6;
      pop.style.top=Math.max(t,Math.min(b-pop.offsetHeight,top))+'px';
      reveal();
    }
    function hide(restore=true) {
      if (!layer) return;
      listeners.abort();
      layer.remove(); layer=null;
      rows=[]; active=-1; search=''; last=0; activeClose=null;
      trigger.removeAttribute('aria-activedescendant');
      trigger.removeAttribute('aria-controls');
      trigger.setAttribute('aria-expanded','false');
      if (restore && trigger.isConnected) trigger.focus({preventScroll:true});
    }
    function commit(i) {
      if (!enabled(i)) return;
      const opt=rows[i].option;
      const changed = source.selectedIndex!==opt.index;
      hide();
      if (!changed) return;
      source.selectedIndex=opt.index;
      sync();
      source.dispatchEvent(new Event('input',{bubbles:true}));
      source.dispatchEvent(new Event('change',{bubbles:true}));
    }
    function boundary(step) {
      for (let i=step>0?0:rows.length-1;i>=0&&i<rows.length;i+=step) if (enabled(i)) return i;
      return -1;
    }
    function advance(step,count=1) {
      let target=active;
      for(let i=active+step;i>=0&&i<rows.length;i+=step){
        if(!enabled(i))continue;
        target=i;if(--count===0)break;
      }
      point(target);
    }
    function find(key) {
      const now=performance.now(), ch=normal(key);
      if (now-last>800) search='';
      last=now;
      const cycle=search===ch;
      search=cycle?ch:search+ch;
      for (let start=search.length>1?0:1,n=0;n<rows.length;n++){
        const i=(active+start+n+rows.length)%rows.length;
        if (enabled(i)&&normal(rows[i].option.label).startsWith(search)) return point(i);
      }
      if(search.length>1){search='';find(ch)}
    }
    function gestures() {
      let start;
      const on=(root,type,fn,opts={})=>root.addEventListener(type,fn,{...opts,signal:listeners.signal});
      const cancel=()=>{start=null};
      const hit=e=>{
        const el=document.elementFromPoint(e.clientX,e.clientY);
        if (!el || !layer.contains(el)) return -3;
        const row=el.closest('.gl-choice-option');
        return row ? Number(row.dataset.index) : pop.contains(el)?-2:-1;
      };
      const moved=e=>Math.hypot(e.clientX-start.x,e.clientY-start.y)>5;
      on(layer,'pointerdown',e=>{
        if(start || e.button!==0 || !e.isPrimary) return cancel();
        const index=hit(e);
        if(index<-1) return;
        start={id:e.pointerId,x:e.clientX,y:e.clientY,index};
        if (index===-1) e.preventDefault();
        if (e.isTrusted) {
          try {layer.setPointerCapture(e.pointerId)} catch {cancel()}
        }
      });
      on(layer,'pointermove',e=>{
        const i=hit(e);
        if (start && (start.id!==e.pointerId || moved(e) || i!==start.index)) cancel();
        if (e.pointerType!=='touch' && !e.buttons && i>=0) point(i,false);
      });
      on(layer,'pointerup',e=>{
        const i=hit(e);
        const ok=start && start.id===e.pointerId && e.button===0 && e.isPrimary && start.index===i && !moved(e);
        cancel();
        if (!ok) return;
        e.preventDefault();
        shieldRelease(e);
        if(i===-1) hide(); else if(i>=0) commit(i);
      });
      // Для действий средств доступности без физического жеста.
      on(layer,'click',e=>{
        const item=e.target.closest('.gl-choice-option');
        if(!e.detail && item) commit(Number(item.dataset.index));
      });
      on(layer,'mousedown',e=>{if(e.target!==list)e.preventDefault()});
      on(layer,'wheel',e=>{cancel();if(!list.contains(e.target))e.preventDefault()},{passive:false});
      on(layer,'touchmove',e=>{if(!list.contains(e.target))e.preventDefault()},{passive:false});
      for (const type of ['pointercancel','lostpointercapture','contextmenu']) on(layer,type,cancel);
      on(list,'scroll',cancel);
      on(window,'blur',cancel);
      on(document,'visibilitychange',cancel);
      on(document,'focusin',e=>{if(e.target!==trigger && !layer.contains(e.target))hide(false)});
      const relocate=()=>{cancel();place()};
      on(window,'resize',relocate);
      on(window,'scroll',e=>{if (e.target!==list) relocate()},{capture:true});
      if (window.visualViewport) {
        on(window.visualViewport,'resize',relocate);
        on(window.visualViewport,'scroll',relocate);
      }
    }
    function open() {
      if (layer || source.disabled || !trigger.offsetWidth) return;
      activeClose?.(false);
      trigger.focus({preventScroll:true});
      activeClose=hide;
      listeners=new AbortController();
      layer=make('layer',trigger.closest('dialog[open]') || document.body);
      pop=make('pop',layer);
      head=make('head',pop);
      head.setAttribute('aria-hidden','true');
      glyph(head,mark);
      head.append(document.createTextNode(name));
      list=make('list',pop);
      list.id=id+'-list';
      list.setAttribute('role','listbox');
      list.setAttribute('aria-label',name);
      list.tabIndex=-1;
      for (const option of source.options) {
        if(option.hidden) continue;
        const row=make('option',list);
        row.setAttribute('role','option');
        row.id=id+'-option-'+option.index;
        row.dataset.index=rows.length;
        row.dataset.value=option.value;
        row.setAttribute('aria-selected',String(option.selected));
        if(option.matches(':disabled'))row.setAttribute('aria-disabled','true');
        if(breaks.includes(option.value))row.setAttribute('data-break','');
        if(Object.hasOwn(icons,option.value))glyph(row,icons[option.value]);
        const text=make('text',row,'span');
        text.textContent=option.label;
        glyph(row,'M4 12L10 18L20 6','check');
        rows.push({node:row,option,index:option.index});
      }
      trigger.setAttribute('aria-expanded','true');
      trigger.setAttribute('aria-controls',list.id);
      point(enabled(selected())?selected():boundary(1),false);
      place();
      if(layer)gestures();
    }
    function keydown(e) {
      if(e.isComposing || e.ctrlKey || e.metaKey)return;
      const key=e.key;
      if(key==='Tab'){hide(false);return}
      if(key==='Escape' && !layer)return;
      const letter=key.length===1 && !e.altKey && key!==' ';
      if (!letter && !['Enter',' ','ArrowUp','ArrowDown','ArrowRight','ArrowLeft','Home','End','PageUp','PageDown','Escape'].includes(key))return;
      e.preventDefault();e.stopPropagation();
      if(key==='Escape'){hide();return}
      const wasOpen=!!layer;
      if((key==='Enter'||key===' ') && e.repeat)return;
      if(!wasOpen)open();
      if(!layer)return;
      if(letter){find(key);return}
      search='';
      if(key==='Enter'||key===' '){if(wasOpen)commit(active);return}
      if(key==='Home'||key==='End'){point(boundary(key==='Home'?1:-1));return}
      if(e.altKey && key==='ArrowUp'){hide();return}
      if(!wasOpen && key.startsWith('Arrow'))return;
      const reverse=['ArrowUp','ArrowLeft','PageUp'].includes(key);
      const page=Math.max(1,Math.floor(list.clientHeight/40)-1);
      advance(reverse?-1:1,key.startsWith('Page')?page:1);
    }
    const lifetime=new AbortController();
    trigger.addEventListener('click',()=>layer?hide():open(),{signal:lifetime.signal});
    trigger.addEventListener('keydown',keydown,{signal:lifetime.signal});
    source.addEventListener('change',sync,{signal:lifetime.signal});
    source.form?.addEventListener('reset',()=>queueMicrotask(sync),{signal:lifetime.signal});
    const resize=new ResizeObserver(()=>{compact();place()});
    resize.observe(trigger);
    const changes=new MutationObserver(()=>{hide(false);sync()});
    changes.observe(source,{subtree:true,childList:true,attributes:true,characterData:true});
    const api={trigger,sync,open,close:hide,destroy(){
      hide(false);resize.disconnect();changes.disconnect();lifetime.abort();
      trigger.remove();source.classList.remove('gl-choice-source');source.hidden=previouslyHidden;attached.delete(source);
    }};
    attached.set(source,api);
    sync();
    return api;
  };
})();
