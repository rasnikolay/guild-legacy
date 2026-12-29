'use strict'
// Две дополнительные строки за обычную победу в известных местах.
// Альтернатива — все новые части с той же суммой вероятностей.
const G=require('./gear-path.js')
const K=require('./sets.js')
const S=require('./smithing.js')
const assert=require('node:assert/strict')
function путь(г,цель,адресно,номер,шанс=.15){
  const источники=K.таблица(г), все=K.введено(г)
  const нужно=new Set(цель===null?все:все.filter(x=>x.startsWith(цель+'.')))
  const бросок=G.поток(номер+г*100000)
  let победы=0,вещи=0
  while(нужно.size){
    const список=адресно?источники.find(x=>x.части.some(y=>нужно.has(y))).части:все
    const p=2*шанс/список.length
    for(const id of список)if(бросок()<p){вещи++;нужно.delete(id)}
    if(++победы>20000)throw Error('Слишком долгий путь')
  }
  return {победы,вещи}
}
function расчёт(г,цель,адресно,шанс=.15,серий=1024){
  const r=Array.from({length:серий},(_,i)=>путь(г,цель,адресно,i,шанс))
  const значения=r.map(x=>x.победы).sort((a,b)=>a-b)
  const квантиль=q=>значения[Math.ceil(q*серий)-1]
  const среднее=поле=>+(r.reduce((n,x)=>n+x[поле],0)/серий).toFixed(2)
  return [г,цель===null?'все':K.список[цель].имя,адресно?'у источника':'всё вместе',шанс,среднее('победы'),квантиль(.5),квантиль(.9),среднее('вещи')]
}
if(require.main===module){
  console.log('Глава | Новые части | Выбор | Параметр одной из двух строк | Среднее побед | Медиана | До 90% | Среднее вещей')
  for(const [г,цель] of [[4,0],[4,2],[4,null],[5,0],[5,3],[5,null]]){
    for(const адресно of [false,true])console.log(расчёт(г,цель,адресно).join(' | '))
  }
  for(const шанс of [.10,.20])console.log(расчёт(5,3,true,шанс).join(' | '))
  for(const база of [100,150,200]){
    const p=S.шанс(база,false)
    const n=S.сколько(p,.5)
    assert.ok(S.вероятность(p,n-1)<.5&&S.вероятность(p,n)>=.5)
    console.log('Первый экземпляр',база/100,p/100,n,S.сколько(p,.9),[5,10,20,40].map(k=>+(S.вероятность(p,k)*100).toFixed(2)))
  }
}
module.exports={расчёт,путь}
