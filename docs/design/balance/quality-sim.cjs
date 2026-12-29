'use strict'
const Q=require('./quality.js')
const G=require('./gear-path.js')
const число=16384
function проверка(маршрут,серий=число) {
  const частоты=Array(17).fill(0)
  for(let i=0;i<серий;i++){
    const вещи=Q.бросить(маршрут,G.поток(370000+i))
    частоты[вещи.length]++
  }
  return {среднее:частоты.reduce((s,x,i)=>s+i*x,0)/серий,вероятности:частоты.map(x=>x/серий)}
}
if(require.main===module) {
  console.log('Этап | Доступно | Повторов на источник | Бои сверх маршрута | Среднее | Проверка | P10/P50/P90 | Без оранжевых, %')
  for(const n of [240,269,270,280,320,360,400]) {
    for(const раз of [0,5,20]){
      const путь=Q.маршрут(n,раз)
      if(!путь.length&&раз)continue
      const точный=Q.рассчитать(путь), м=проверка(путь)
      console.log([n,Q.местаДо(n).length,раз,раз*путь.length,точный.среднее.toFixed(2),м.среднее.toFixed(2),
        точный.границы.join('/'),(точный.распределение[0]*100).toFixed(2)].join(' | '))
    }
  }
  for(const г of Q.главы.slice(1)){
    const x=Q.наРубеже(г.г*40)
    console.log(г.номер,[-10,0,10].map(д=>[x.доля+д,+(Q.ставка(x,false,д)*100).toFixed(2),Q.половина(x,д),+(Q.шанс(x,10,д)*100).toFixed(2)]))
  }
}
module.exports={проверка}
