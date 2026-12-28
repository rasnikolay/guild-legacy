'use strict'

// Числовые гипотезы, без чтения соседних файлов. Запуск — node runes.cjs.
// Шкала этапов, роста, покупок и опыта совпадает с пробой roster.cjs на I–V.
const assert = require('node:assert/strict')
const print = (...cells) => console.log(cells.join(' | '))
const pair = ([gold, metal]) => gold + '/' + metal
const names = ['I', 'II', 'III', 'IV', 'V']
const targets = [
  '1/0/1 2/1/1 3/3/1 4/3/1',
  '5/4/1 6/5/1 7/6/1 7/7/1',
  '9/7/1 9/8/1 13/8/1 14/8/1',
  '14/8/2 16/8/2 17/10/2 19/10/2',
  '19/11/3 - - 22/11/3'
].flatMap(row => row.split(' '))
const enemies = [
  [[40,6], [48,7], [55,7], [70,13]],
  [[52,4], [62,4], [72,5], [120,6]],
  [[38,9], [46,10], [53,10], [90,11]],
  [[49,6], [58,7], [66,8], [110,7]]
]
function stage(n) {
  const ch = Math.ceil(n / 40), district = Math.ceil(n / 10)
  const pos = (n - 1) % 40 + 1, area = (district - 1) % 4
  const boss = pos % 10 === 0, seats = Math.max(1, ch - 2)
  const special = boss && ch >= 4 && (ch + area) % 3 === 1
  const [hp, hit] = special ? (area % 2 ? [90,11] : [110,6])
    : enemies[area][boss ? 3 : (pos - 1) % 10 % 3]
  let base = 7 + 3 * district
  for (let k = 4; k <= ch; k++) base += 4 + ch - k
  return {n, name: names[ch-1] + '–' + pos, ch, seats, boss, target: district + 5,
    health: Math.ceil(base * hp / 10), reply: Math.floor(base * hit / 10),
    gold: 2 + Math.floor((district - 1) / 8), premium: boss ? 3 : 1}
}
const unit = 350 // 14 единиц опыта по 25 долей
const level = c => 1 + Math.floor(c.xp / unit)
const hero = s => s.classes[s.active]
const cap = p => 3 + 2 * (p.rarity - 1) + 2 * (p.stars - 1)
const effective = (s, p) => Math.min(s.common, cap(p))
const party = (s, t) => s.people.slice(0, t.seats - 1)
const wallet = s => [s.gold, s.metal]
const ranks = s => s.attack + s.defence
// Гипотеза. Вторая ступень открывается один раз по лучшему классу, не по сумме.
const limit = s => s.classes.some(c => level(c) >= 12) ? 2 : 1
function initial(model) {
  return {model, classes: [0,1].map(() => ({xp:0, weapon:0, armor:0})), active:0,
    attack:0, defence:0, common:1, people:[], gold:0, metal:0, paid:[0,0],
    earned:0, cleared:0, repeats:0, waiting:0, time:0, shifts:0}
}
function xp(s, t) {
  const c = hero(s), gap = t.target - level(c)
  const gain = gap > 5 ? 50 : gap > 0 ? 25 : gap === 0 ? 5 : gap === -1 ? 1 : 0
  return Math.min(gain, level(c) * unit - c.xp)
}

// Сотые доли до округления удара и запаса. Руны не масштабируют спутников,
// другие руны или талант. Защита в этой пробе повышает запас здоровья.
const perRank = (s, own) => s.model === 'фикс' ? 100 : Math.min(200, Math.max(100, 4 * own))
function stats(s, t) {
  const c = hero(s), personal = 7 + level(c)
  const weapon = personal + 2 * c.weapon, armor = personal + 2 * c.armor
  const da = s.attack * perRank(s, weapon), dd = s.defence * perRank(s, armor)
  const companions = party(s,t).reduce((sum,p) => sum + 3 + effective(s,p), 0)
  return {weapon, armor, da, dd, companions,
    power: (weapon + companions) * 100 + da, life: (armor + companions) * 100 + dd}
}
function fight(s, t, strike) {
  const {power, life} = stats(s,t)
  const damage = Math.ceil(power * (strike ? 5 : 4) / 400)
  const health = Math.floor(life * (strike ? 6 : 9) / 100)
  const need = Math.ceil(t.health / damage)
  const hits = Math.min(10, need, Math.ceil(health / t.reply)), win = need === hits
  return {win, strike, damage, health, hits, need, attack:s.attack,
    enemy: Math.max(0, t.health - hits * damage),
    left: Math.max(0, health - (hits - Number(win)) * t.reply)}
}
function choose(s, t) {
  const a = fight(s,t,true), d = fight(s,t,false)
  return a.win && (!d.win || a.hits < d.hits) ? a : d
}
function redistribute(s, attack) {
  if (!Number.isInteger(attack) || attack < 0 || attack > ranks(s)) return false
  s.defence = ranks(s) - attack
  s.attack = attack
  return true
}
// Отдельная гипотеза со свободным выбором между боями. При равенстве не меняем.
function best(s, t, flexible) {
  let result = choose(s,t)
  if (flexible === 'любой' || (flexible === 'проигрыш' && !result.win)) for (let a = 0; a <= ranks(s); a++) {
    const trial = {...s}
    redistribute(trial, a)
    const b = choose(trial,t)
    if (b.win && (!result.win || b.hits < result.hits)) result = b
  }
  return result
}
function play(s, t, flexible = false, prior = s) {
  assert(t.n <= s.cleared + 1)
  const first = t.n === s.cleared + 1, b = best(s,t,flexible)
  // Первый выбор при покупке не считаем переносом оплаченной ступени.
  if (b.attack < prior.attack || ranks(s) - b.attack < prior.defence) s.shifts++
  if (b.attack !== s.attack) redistribute(s,b.attack)
  s.time += b.hits / (first ? 1 : 2)
  if (!first) s.waiting += b.hits / 2
  if (!b.win) return b
  hero(s).xp += xp(s,t)
  const reward = t.gold + (first ? t.premium : 0)
  s.gold += reward
  s.earned += reward
  s.metal++
  if (first) s.cleared++
  else s.repeats++
  return b
}

const items = ['оружие','броня','обучение','атака','защита','ждать']
function price(s, item) {
  if (item === 'ждать') return [0,0]
  if (item === 'атака' || item === 'защита')
    return ranks(s) >= limit(s) ? null : ranks(s) ? [44,14] : [32,7]
  if (item === 'обучение') {
    if (!s.people.some(p => cap(p) > s.common)) return null
    return [32 + (s.common - 1) * 12, 7 * s.common]
  }
  const rank = item === 'оружие' ? hero(s).weapon : hero(s).armor
  return [18 + rank, 5 + Math.floor(rank / 6)]
}
function buy(s, item) {
  const cost = price(s,item)
  if (!cost || cost[0] > s.gold || cost[1] > s.metal) return false
  s.gold -= cost[0]
  s.metal -= cost[1]
  for (const i of [0,1]) s.paid[i] += cost[i]
  switch (item) {
    case 'оружие': hero(s).weapon++; break
    case 'броня': hero(s).armor++; break
    case 'обучение': s.common++; break
    case 'атака': s.attack++; break
    case 'защита': s.defence++; break
    case 'ждать': break
    default: throw Error('Неизвестный выбор')
  }
  return true
}
function reconcile(s) {
  assert.equal(s.gold, s.earned - s.paid[0])
  assert.equal(s.metal, s.cleared + s.repeats - s.paid[1])
  assert(s.gold >= 0 && s.metal >= 0 && ranks(s) <= limit(s))
}

// Маршрут с обучением из roster.cjs. В опытных сериях вместо обучения
// на IV–10 и V–10 покупаем руны той же цены. Платим перед победой.
function order(s, t, plan) {
  if (!t.boss) return []
  const target = targets[t.n / 10 - 1], list = []
  if (target !== '-') {
    const before = [hero(s).weapon,hero(s).armor,s.common]
    target.split('/').forEach((value,i) => {
      if (plan && i === 2) return
      for (let k = before[i]; k < Number(value); k++) list.push(items[i])
    })
  }
  const j = [130,170].indexOf(t.n)
  if (j >= 0 && plan[j]) list.push(plan[j] === 'А' ? 'атака' : 'защита')
  return list
}
function route(model, plan = '', flexible = false) {
  const s = initial(model), checkpoints = [], chapters = []
  for (let n = 1; n <= 200; n++) {
    const t = stage(n)
    if (s.people.length < t.seats - 1) s.people.push({rarity:s.people.length+1, stars:1})
    if (t.boss) checkpoints.push({t, before:structuredClone(s)})
    const list = order(s,t,plan)
    for (;;) {
      const trial = structuredClone(s)
      const paid = list.every(item => buy(trial,item))
      if (paid && best(trial,t,flexible).win) break
      const prev = stage(n-1)
      assert(n > 1 && (xp(s,prev) || !paid) && s.repeats < 10000, 'Тупик перед ' + t.name)
      assert(play(s,prev,flexible).win, 'Повтор проигран перед ' + t.name)
    }
    const prior = {attack:s.attack, defence:s.defence}
    assert(list.every(item => buy(s,item)))
    assert(play(s,t,flexible,prior).win)
    reconcile(s)
    if (n % 40 === 0) chapters.push(structuredClone(s))
  }
  return {s, checkpoints, chapters}
}

// Отдельно один шаг от одного и того же кошелька. Покупаем сразу при наличии
// средств, затем ждём только опыт, если его не хватает. Просмотр не тратит время.
function trial({t,before}, item, model) {
  const s = structuredClone(before), prev = stage(t.n-1)
  s.model = model
  const cost = price(s,item)
  if (!cost) return null
  while (!buy(s,item)) assert(play(s,prev).win)
  const funding = s.repeats - before.repeats
  const strike = fight(s,t,true)
  while (!choose(s,t).win && xp(s,prev)) assert(play(s,prev).win)
  reconcile(s)
  const result = choose(s,t)
  return {item, cost, funding, strike,
    repeats:result.win ? s.repeats-before.repeats : Infinity,
    wait:result.win ? s.time-before.time : Infinity, result}
}

// В каждом из 20 исходных состояний меняем здоровье и ответ цели независимо.
// Для малой казны задаём отдельную синтетическую сумму до первой покупки.
function sweep(checkpoints, model, tight) {
  let total=0, unique=0, helps=0, original=0
  const exits=[]
  for (const {before,t} of checkpoints) {
    const start = structuredClone(before)
    start.model = model
    if (tight) { start.gold=32; start.metal=7 }
    const variants=items.map(item => {
      const s=structuredClone(start)
      return buy(s,item) ? s : null
    })
    for (const x of [95,100,105]) for (const y of [95,100,105]) {
      const altered={...t,health:Math.round(t.health*x/100),reply:Math.round(t.reply*y/100)}
      const [w,b,c,a,d,base]=variants.map(s=>s && choose(s,altered).win)
      total++
      if (!base && (a || d)) helps++
      if (w || b || c || base || !(a || d)) continue
      unique++
      if (x===100 && y===100) original++
      const s=structuredClone(start), priceNow=price(s,'оружие')
      const prev=stage(t.n-1)
      while (!buy(s,'оружие')) assert(play(s,prev).win)
      const n=s.repeats-start.repeats
      assert(choose(s,altered).win && n <= 2 && ranks(s) === 0)
      assert.deepEqual(wallet(s),[start.gold + prev.gold*n - priceNow[0],start.metal+n-priceNow[1]])
      exits.push([t.name,x,y,pair(priceNow),n,s.time-start.time])
    }
  }
  print(model,tight ? 'казна 32/7' : 'казна маршрута',total,helps,unique,original)
  for (const [name,x,y,price,n,sec] of exits)
    print('  '+name,x+'% здоровья',y+'% ответа','оружие '+price,n+' повтора',sec+' с')
  return {total,unique,helps,original}
}

function checkLimit(model, control) {
  const s=structuredClone(control.checkpoints[0].before)
  s.model=model
  const prev=stage(9)
  for (let k=0;k<500;k++) assert(play(s,prev).win)
  assert.equal(level(hero(s)),8)
  assert(buy(s,'атака'))
  const atCap=stats(s,prev), cash=wallet(s)
  for (let i=0;i<10000;i++) {
    assert(play(s,prev).win)
    assert(!buy(s,'защита'))
  }
  assert.deepEqual(stats(s,prev),atCap)
  assert.deepEqual(wallet(s),[cash[0]+20000,cash[1]+10000])
  s.active=1
  for (let k=0;k<500;k++) assert(play(s,prev).win)
  assert.equal(level(hero(s)),8)
  assert(!buy(s,'атака')) // Два класса уровня 8 не открывают ступень для уровня 12.
  reconcile(s)
  print(model,'I–9','10 000 повторов сверх предела','добыча 20000/10000','рост от рун 0')
}
function checkClass(model, control) {
  const {before,t}=control.checkpoints[18] // V–30
  const s=structuredClone(before)
  s.model=model
  assert(buy(s,'атака') && buy(s,'защита'))
  const strong=stats(s,t), saved=structuredClone(s)
  assert.equal(strong.companions,12)
  assert.deepEqual([strong.da,strong.dd],model==='фикс' ? [100,100] : [200,196])
  const solo=stats({...s,people:[]},t)
  assert.deepEqual([solo.da,solo.dd],[strong.da,strong.dd])
  for (let k=0;k<100;k++) {
    s.active=1
    const weak=stats(s,t)
    assert.deepEqual([weak.weapon,weak.armor,weak.da,weak.dd],[8,8,100,100])
    assert.equal(limit(s),2)
    assert.equal(price(s,'атака'),null)
    assert.equal(price(s,'защита'),null)
    assert(!choose(s,t).win)
    assert(!buy(s,'атака') && !buy(s,'защита'))
    assert(redistribute(s,0) && redistribute(s,2) && redistribute(s,1))
    assert(!redistribute(s,3) && !redistribute(s,-1))
    s.active=0
    assert.deepEqual(stats(s,t),strong)
  }
  assert.deepEqual(s,saved)
  const capped=structuredClone(s)
  assert(buy(capped,'обучение') === false) // Осталось лишь 30 золота.
  for (let n=0;n<10;n++) assert(play(capped,stage(t.n-1)).win)
  assert(buy(capped,'обучение'))
  assert.deepEqual(capped.people.map(p=>effective(capped,p)),[3,4])
  assert.equal(stats(capped,t).companions,13)
  reconcile(capped)
  s.active=1
  const alone=stage(9)
  assert.equal(stats(s,alone).companions,0)
  assert(play(s,alone).win)
  assert.equal(hero(s).xp,25)
  s.active=0
  assert.deepEqual(hero(s),hero(saved))
  assert.equal(s.common,saved.common)
  reconcile(s)
  print(model,'V–30','100 возвратов','сильный класс',strong.da/100,strong.dd/100,'слабый',1,1)
}
function checkCosts(control) {
  const {before,t}=control.checkpoints[12]
  for (const [gold,metal] of [[31,7],[32,6]]) {
    const s={...structuredClone(before),gold,metal}, copy=structuredClone(s)
    assert(!buy(s,'атака'))
    assert.deepEqual(s,copy)
  }
  const s=structuredClone(before)
  assert.equal(pair(wallet(s)),'54/53')
  assert(!play(s,t).win)
  assert.deepEqual(wallet(s),wallet(before))
  assert.equal(hero(s).xp,hero(before).xp)
  assert.equal(s.time-before.time,10)
  assert(buy(s,'защита'))
  assert.deepEqual(wallet(s),[22,46])
  assert(!buy(s,'атака'))
  assert.deepEqual(wallet(s),[22,46])
  reconcile(s)
}
function compare(control) {
  print('Один выбор от общей казны. В ячейках число повторов и секунды повторов, без боя на рубеже.')
  print('Рубеж','Казна','Оружие','Броня','Общий','Без покупки','+1 А','+1 З','4% А','4% З')
  const rows=[]
  for (const point of control.checkpoints) {
    const trials=items.map(item=>trial(point,item,'доля'))
    const [w,b,c,a,d,wait]=trials
    const fixed=['атака','защита'].map(item=>trial(point,item,'фикс'))
    print(point.t.name,pair(wallet(point.before)),...[w,b,c,wait,...fixed,a,d].map(
      r=>r ? r.repeats+' / '+r.wait : '—'))
    rows.push({w,b,c,a,d,wait,fixed})
  }
  const iv=rows[12]
  print('IV–10 с талантом «Удар»','Цена','Урон','Запас','Удары / нужно','Враг','Отряд','Повторы','Ожидание','Бой после повторов')
  for (const r of [iv.w,iv.b,iv.c,iv.a,iv.d,iv.wait]) {
    const f=r.strike
    assert.equal(r.funding,0)
    print(r.item,pair(r.cost),f.damage,f.health,f.hits+' / '+f.need,f.enemy,f.left,r.repeats,r.wait,r.result.hits)
  }
  assert.deepEqual([iv.a.strike.enemy,iv.d.strike.left,iv.b.strike.left,iv.c.strike.left],[6,8,12,6])
  assert.deepEqual([iv.wait.repeats,iv.wait.wait,iv.wait.result.hits],[2,5,9])
  assert.deepEqual([rows[0].a.funding,rows[0].a.repeats,rows[0].a.wait],[3,5,14])
  assert.deepEqual([rows[11].fixed[0].repeats,rows[11].a.repeats],[12,0])
}

const control=route('фикс')
assert.deepEqual(control.chapters.map(s=>[s.people.length,s.repeats,s.time]),[
  [0,16,269.5],[0,29,524.5],[0,46,787],[1,72,1044.5],[2,77,1246.5]])
assert.deepEqual(wallet(control.s),[51,56])
assert.deepEqual(control.s.paid,[956,221])
assert.equal(control.checkpoints.length,20)
print('Условная проба I–V. Пары ресурсов — золото и металл. Время в секундах.')
print('Модель','Покупки','Перенос','Расход','III','IV','V','Повторы','Из них секунд','Перераспределения','Казна')
function summary({s,chapters}, label, plan, mode) {
  assert.equal(s.cleared,200)
  assert.deepEqual(s.paid,control.s.paid)
  assert.deepEqual([hero(s).weapon,hero(s).armor],[22,11])
  assert.equal(s.common + ranks(s),3)
  print(label,plan,mode,pair(s.paid),...chapters.slice(2).map(c=>c.time),
    s.repeats,s.waiting,s.shifts,pair(wallet(s)))
}
summary(control,'без рун','обучение','нет')
for (const model of ['фикс','доля']) {
  for (const plan of ['АА','АЗ','ЗА','ЗЗ']) summary(route(model,plan),model,plan,'нет')
  for (const mode of ['проигрыш','любой']) summary(route(model,'АЗ',mode),model,'свободно',mode)
}
compare(control)
checkCosts(control)
for (const model of ['фикс','доля']) {
  checkClass(model,control)
  checkLimit(model,control)
}
print('Проверка одной покупки','Казна','Проб','Руна помогла','Только руна сразу','Из них без изменения цели')
for (const model of ['фикс','доля']) {
  const basic=sweep(control.checkpoints,model,false)
  const tight=sweep(control.checkpoints,model,true)
  assert.equal(basic.unique,0)
  assert.equal(tight.original,0)
  assert.equal(tight.unique,model==='доля' ? 7 : 0)
}
print('Проверки пройдены.')
