/* Общий демонстрационный состав. Передаём снимок только между двором, жилым кварталом и картой. */
(() => {
  'use strict';
  const artwork=['yard-ruin','yard-clear','yard-wood','yard-repair','yard','yard-garden','yard-marble','yard-stele'];
  const knowledge=[
   {key:'saw',seconds:30,name:'Водяная пила',res:'wood',gain:6,unit:'брёвен',cost:{wood:24,ink:6}},
   {key:'hammer',seconds:60,name:'Тяжёлый молот',res:'metal',gain:3,unit:'металла',cost:{wood:30,metal:24,ink:24}},
   {key:'flask',seconds:60,name:'Перегонный куб',res:'potion',gain:3,unit:'эликсиров',cost:{wood:30,herbs:20,ink:24}}
  ];
  const fittings={
    bran:['Стойка для доспехов','metal',40],
    oren:['Резной сундук','gold',30],
    tir:['Верстак лучника','wood',35],
    lior:['Письменный стол','ink',45],
    miron:['Пюпитр для нот','food',35],
    lev:['Шкаф для трав','herbs',40]
  };
  const members = [
    ['bran','Бран','Воин'], ['oren','Орен','Воин'], ['tir','Тир','Лучник'],
    ['lior','Лиор','Маг'], ['miron','Мирон','Бард'], ['lev','Лев','Алхимик']
  ].map(([id,name,role]) => Object.freeze({id,name,role}));
  const resources = [
    ['gold','Золото',1248600,12], ['wood','Брёвна',240,0], ['metal','Металл',80,0],
    ['stone','Камень',150,3], ['herbs','Травы',90,3], ['food','Припасы',70,0],
    ['ink','Чернила',44,0], ['potion','Эликсиры',12,0], ['egg','Яйцо',1,0]
  ].map(([id,name,amount,base]) => ({id,name,amount,base,rate:base,carry:0,bonus:0}));
  const work = {
    free:['Свободен'], wood:['Лесопилка','wood',12], forge:['Кузница','metal',6],
    alchemy:['Алхимия','potion',6], study:['Исследования','ink',6], patrol:['Дозор','food',12],
    march:['В походе'], rest:['На отдыхе']
  };
  for (const [id,label] of Object.entries({peaks:'Горы',vale:'Долина',ruins:'Руины',forest:'Лес',crater:'Кратер'}))
    work['guard:'+id]=['Гарнизон · '+label,'gold',12];
  const initial = {bran:'forge',tir:'wood',miron:'study'};
  const byId = Object.fromEntries(resources.map(r => [r.id,r]));
  const params = new URLSearchParams(location.hash.slice(1));
  const scene = params.get('scene') || '';
  const count = v => Number.isSafeInteger(v) && v >= 0;
  let extra = {}, saved;
  try {
    const s = JSON.parse(params.get('realm'));
    if (s?.v===1 && members.every(m=>Object.hasOwn(work,s.jobs?.[m.id])) &&
      resources.every(r=> {
        const a=s.stock?.[r.id];
        return Array.isArray(a) && a.length===3 && a.every(count) && a[1]<60000;
      }) && s.extra && typeof s.extra==='object' && !Array.isArray(s.extra)) saved=s;
  } catch { /* При неполной ссылке начнём с исходного примера. */ }
  const jobs = Object.fromEntries(members.map(m => [m.id,saved?.jobs[m.id] || initial[m.id] || 'free']));
  if (saved) {
    extra=saved.extra;
    for (const k of ["guild","estate","lands"]) if (extra[k] && (typeof extra[k]!=="object" || Array.isArray(extra[k]))) delete extra[k];
    for (const r of resources) [r.amount,r.carry,r.bonus]=saved.stock[r.id];
  }
  const listeners = new Set();
  const job = id => Object.hasOwn(jobs,id) ? jobs[id] : undefined;
  function rates() {
    for (const r of resources) r.rate=r.base+r.bonus;
    for (const id of Object.values(jobs)) {
      const [,item,perMinute]=work[id];
      if (item) byId[item].rate+=perMinute;
    }
  }
  // После перехода старая ставка действует только до момента окончания.
  // Все три сцены используют один расчёт, включая неполную минуту.
  const completed=new Set();
  const start=Date.now();
  let previous=count(saved?.at) ? saved.at : start;
  // Чтение часов не должно пропускать ещё не начисленную долю минуты.
  let observed=previous;
  function clock() {
    observed=Math.max(observed,Date.now());
    return observed;
  }
  function settle(now) {
    const done=[];
    const due=timestamp=>count(timestamp) && timestamp>0 && timestamp<=now;
    function apply(id,delta,at) {
      const row=byId[id];
      const total=row.carry+Math.max(0,now-at)*delta;
      if (!count(total)||!count(row.amount+Math.floor(total/60000))||!count(row.bonus+delta)) return false;
      row.bonus+=delta;
      row.amount+=Math.floor(total/60000);
      row.carry=total%60000;
      return true;
    }
    const g=extra.guild;
    if (Array.isArray(g?.research)&&g?.timers&&typeof g.timers==='object') {
      for (const task of knowledge) {
        const at=g.timers[task.key];
        if (!due(at)||g.research.includes(task.key)||!apply(task.res,task.gain,at)) continue;
        delete g.timers[task.key];
        g.research.push(task.key);
        done.push(task.key);
      }
    }
    const h=extra.estate;
    if (h) {
      if (count(h.phase)&&h.phase<artwork.length-1&&due(h.finish)) {
        h.phase++;
        h.finish=0;
        done.push('yard');
      }
      if ([0,1].includes(h.house)&&due(h.houseFinish)) {
        h.house++;
        h.houseFinish=0;
        done.push('house');
      }
      if (h.fittings && typeof h.fittings==='object') {
        for (const [id,[,item]] of Object.entries(fittings)) {
          const at=h.fittings[id];
          if (!due(at)||!apply(item,1,at)) continue;
          h.fittings[id]=-1;
          done.push(id);
        }
      }
    }
    if (done.length) {
      rates();
      for (const fn of completed) fn(done);
    }
  }
  function accrue() {
    const now=clock();
    const elapsed=Math.max(0,now-previous);
    previous=now;
    for (const r of resources) {
      // Целый остаток хранит долю единицы при смене задания и переходе.
      const total=r.rate*elapsed+r.carry;
      r.amount+=Math.floor(total/60000);
      r.carry=total%60000;
    }
    settle(now);
  }
  const notify=()=>{ for (const fn of listeners) fn(); };
  function assign(id,next) {
    const current=job(id);
    if (!current || !Object.hasOwn(work,next) || current===next || (next!=='free' && current!=='free')) return false;
    if (next.startsWith('guard:') && Object.values(jobs).includes(next)) return false;
    accrue();
    jobs[id]=next;
    rates();
    notify();
    return true;
  }
  function change(values,key,direction) {
    if (!values || typeof values!=='object' || Array.isArray(values)) return false;
    const entries=Object.entries(values);
    accrue();
    if (!entries.length || entries.some(([id,n])=>!Object.hasOwn(byId,id) ||
      !count(n) || !count(byId[id][key]+n*direction))) return false;
    for (const [id,n] of entries) byId[id][key]+=n*direction;
    rates();
    notify();
    return true;
  }
  function visit(file,scene='') {
    if (!['lands.html','guild.html','estate.html'].includes(file)) return;
    accrue();
    const stock=Object.fromEntries(resources.map(r=>[r.id,[r.amount,r.carry,r.bonus]]));
    const hash=new URLSearchParams({scene,realm:JSON.stringify({v:1,jobs,stock,extra,at:previous})});
    location.assign(file+'#'+hash);
  }
  rates();
  accrue();
  window.realm=Object.freeze({
    scene,extra,resources,members,job,assign,visit,artwork,knowledge,fittings,accrue,now:clock,
    completed(fn) { completed.add(fn); return ()=>completed.delete(fn); },
    free:()=>members.filter(m=>job(m.id)==='free'),
    reason:id=>work[job(id)]?.[0] || '',
    spend:values=>change(values,'amount',-1),
    add:values=>change(values,'amount',1),
    bonus:values=>change(values,'bonus',1),
    onChange(fn) { listeners.add(fn); return ()=>listeners.delete(fn); }
  });
  setInterval(()=>{accrue();notify()},1000);
})();
