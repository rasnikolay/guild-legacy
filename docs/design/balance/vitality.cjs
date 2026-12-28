'use strict'
// Независимые пробы. Для запуска нужен только Node.js.
const assert = require('node:assert/strict')
const print = (...cells) => console.log(cells.join(' | '))

// Срезы пути с обучением из runes.cjs ДО заказов и повторов перед рубежом.
// Название, казна, уровень класса, оружие, броня, вклад каждого спутника, здоровье цели, ответ.
const points = [
  ['IV–10',54,53,13,14, 8,[4],  550,30],
  ['IV–20',64,56,14,14, 8,[5],  636,31],
  ['IV–30',44,53,15,16, 8,[5],  504,61],
  ['IV–40',62,65,17,17,10,[5],  531,64],
  ['V–10', 54,64,18,19,10,[5,5],469,87],
  ['V–20', 54,59,19,19,11,[6,6],840,42],
  ['V–30',106,69,20,19,11,[6,6],803,43],
  ['V–40',158,79,21,19,11,[6,6],836,53]
].map(([name,gold,metal,level,weapon,armor,others,enemy,hit]) =>
  ({name,gold,metal,level,weapon,armor,others,enemy,hit}))

const sum = list => list.reduce((a,b)=>a+b,0)
// Добавка руны в сотых долях. Удар округляем один раз по всему живому составу.
const rate = x => Math.min(200, Math.max(100, 4*x))
function setup(p, choice, strike){
  const price = choice==='нет' ? [0,0] : [32,7]
  assert(p.gold>=price[0] && p.metal>=price[1])
  const weapon = 7+p.level+2*p.weapon
  const armor = 7+p.level+2*p.armor
  const power = [100*weapon+(choice==='А'?rate(weapon):0),...p.others.map(x=>100*x)]
  const vitality = [100*armor+(choice==='З'?rate(armor):0),...p.others.map(x=>100*x)]
  const hp = vitality.map(x=>Math.floor(x*(strike?6:9)/100))
  const damage = xs => Math.ceil(sum(xs)*(strike?5:4)/400)
  const total = Math.floor(sum(vitality)*(strike?6:9)/100)
  assert.equal(sum(hp),total)
  return {hp,power,damage,total,first:damage(power),wallet:[p.gold-price[0],p.metal-price[1]]}
}
function play(p,choice,strike,mode){
  const {hp,power,damage,total,first,wallet} = setup(p,choice,strike)
  const order=hp.map((_,i)=>i)
  if(mode==='спутники')order.push(order.shift())
  let remaining=p.enemy
  const fallen=[],hits=[]
  for(let second=1;second<=10 && sum(hp)>0;second++){
    const attack=mode==='общий'?first:damage(power.filter((_,i)=>hp[i]>0))
    remaining=Math.max(0,remaining-attack)
    hits.push(attack)
    if(!remaining)break
    // Остаток удара переходит дальше, чтобы в обеих моделях терялось поровну здоровья.
    let debt=p.hit
    for(const i of order){
      if(!hp[i])continue
      const amount=Math.min(hp[i],debt)
      hp[i]-=amount
      debt-=amount
      if(!hp[i] && mode!=='общий')fallen.push(i+'@'+second)
      if(!debt)break
    }
    assert.equal(sum(hp),Math.max(0,total-second*p.hit))
  }
  return {choice,strike,mode,wallet,total,first,win:!remaining,seconds:hits.length,remaining,left:sum(hp),fallen,hits}
}

const modes=['общий','основатель','спутники']
const choices=['нет','А','З']
function candidates(p,mode){
  return choices.filter(r=>[true,false].some(t=>play(p,r,t,mode).win)).join('') || '—'
}
function target(p,x,y){
  return {...p,enemy:Math.round(p.enemy*x/100),hit:Math.round(p.hit*y/100)}
}
const grid=points.flatMap(p=>[95,100,105].flatMap(x=>[95,100,105].map(y=>target(p,x,y))))

print('1. До одной покупки с исходной казной, без повторов. Все результаты условны.')
print('Здоровье или первая цель','Без покупок','Обе руны по отдельности','Только А','Только З','Нет победы')
for(const mode of modes){
  const winners=grid.map(p=>candidates(p,mode))
  const counts=['нетАЗ','АЗ','А','З','—'].map(k=>winners.filter(w=>w===k).length)
  assert.equal(sum(counts),72)
  print(mode,...counts)
}

// Общий запас должен совпасть с расчётом числа ударов без пошагового боя.
for(const p of grid)for(const r of choices)for(const t of [true,false]){
  const b=play(p,r,t,'общий')
  const need=Math.ceil(p.enemy/b.first)
  const n=Math.min(10,need,Math.ceil(b.total/p.hit))
  assert.deepEqual([b.seconds,b.win,b.remaining,b.left],[
    n,n===need,Math.max(0,p.enemy-n*b.first),Math.max(0,b.total-(n-Number(n===need))*p.hit)])
}

// Возвращаемся к семи выбранным случаям runes.cjs. Здесь намеренно только 32/7.
const tight=grid.filter(p=>p.name.startsWith('V–')).map(p=>({...p,gold:32,metal:7}))
const special=tight.filter(p=>{
  // Во всей V оружие стоит 37/8, обучение от 44/14, броня доступна за 28/6 или 29/6.
  assert.equal(p.weapon,19)
  assert([10,11].includes(p.armor))
  const armor={...p,armor:p.armor+1}
  return ['А','З','АЗ'].includes(candidates(p,'общий')) && ![true,false].some(t=>play(armor,'нет',t,'общий').win)
})
assert.equal(special.length,7)
assert(special.every(p=>candidates(p,'общий')==='А'))
const saved=modes.map(m=>special.filter(p=>candidates(p,m)!=='—').length)
assert.deepEqual(saved,[7,0,0])
print('Семь случаев при 32/7, победы в том же порядке',...saved)

const cases=[
  [points[0],true,['З','—','—']],
  [{...target(points[4],95,100),gold:32,metal:7},false,['А','—','—']],
  [points[6],true,['нетАЗ','—','—']],
  [target(points[6],100,95),true,['нетАЗ','А','З']]
]
print('Этап и цель','Выбор','Казна после','Удар / здоровье','Общий','Основатель первым','Спутники первыми')
function result(b){
  return b.win ? b.seconds+' с, осталось '+b.left : 'врагу осталось '+b.remaining
}
for(const [p,t,expected] of cases){
  assert.deepEqual(modes.map(m=>candidates(p,m)),expected)
  for(const r of choices){
    const outcomes=modes.map(m=>play(p,r,t,m))
    const b=outcomes[0]
    for(const a of outcomes){
      assert.deepEqual([a.first,a.total,a.wallet],[b.first,b.total,b.wallet])
      assert.equal(a.win,expected[modes.indexOf(a.mode)].includes(r))
    }
    print(p.name+' '+p.enemy+'/'+p.hit,r,b.wallet.join('/'),b.first+'/'+b.total,...outcomes.map(result))
  }
}

// При падении основателя девятый удар наносит один спутник.
const first=play(points[0],'З',true,'основатель')
assert.equal(first.fallen[0],'0@8')
assert.equal(first.hits[8],5)
const edge=target(points[6],100,95)
assert.deepEqual(play(edge,'А',true,'основатель').hits,[...Array(8).fill(99),15])
assert.deepEqual(play(edge,'З',true,'спутники').hits,[97,89,...Array(8).fill(82)])

print('2. Время от начала пути в секундах. Состав и бои прежнего пути неизменны.')
// Пары из runes.cjs на концах IV и V — накопленные секунды и число переносов.
const paths=[
  ['Обучение',[1044.5,0],[1246.5,0]],
  ['+1, победа или скорость',[1044.5,2],[1322.5,5]],
  ['4%, без переноса',[1077,0],[1311,0]],
  ['4%, угроза',[1051.5,2],[1276,4]],
  ['4%, победа или скорость',[1036,4],[1251,11]]
]
const times=([time,n])=>[0,3,5].map(cost=>time+n*cost)
const advantage=(a,b)=>times(b).map((v,i)=>v-times(a)[i])
print('Вариант','Переносы IV/V','IV за 0, 3, 5 с','V за 0, 3, 5 с')
for(const [name,iv,v] of paths)print(name,iv[1]+'/'+v[1],times(iv).join(' / '),times(v).join(' / '))
const [training,,,danger,speed]=paths
assert.deepEqual(advantage(speed[1],training[1]),[8.5,-3.5,-11.5])
assert.deepEqual(advantage(speed[2],danger[2]),[25,4,-10])
print('Порог выгоды частой смены в V относительно смены при угрозе, с',
  ((danger[2][0]-speed[2][0])/(speed[2][1]-danger[2][1])).toFixed(2))
