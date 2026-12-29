'use strict'
const {describe,it}=require('node:test')
const assert=require('node:assert/strict')
const K=require('./sets.js')
const G=require('./gear-path.js')
const S=require('./smithing.js')
const F=require('./set-farm.cjs')
const эффекты=require('./set-effects.js')

describe('Доступные части комплектов',()=>{
  it('переходы между главами должны открывать только разрешённые части',()=>{
    for(const [г,шт,частей] of [[1,0,0],[2,2,2],[3,2,4],[4,3,6],[5,6,8]]){
      const каталог=K.варианты(г)
      assert.equal(каталог.length,шт)
      assert.equal(каталог.flat().length,частей*шт)
      for(const [i,семья] of K.список.entries())for(const j of семья.места.keys())
        assert.equal(K.доступ(г,i,j),i<шт && j<частей)
    }
  })
  it('у первых двух комплектов должны сохраниться все места и источники из I–III',()=>{
    for(const г of [2,3])for(const x of K.варианты(г).flat()){
      assert.equal(G.семейство(x.n,x.k),x.i)
      assert.ok(x.n<=г*40 && x.n>40)
    }
  })
  it('каждая новая часть должна иметь ровно один выделенный источник внутри своей главы',()=>{
    for(const г of [4,5]){
      const строки=K.таблица(г)
      const ids=строки.flatMap(x=>x.части)
      const каталог=K.варианты(г).flat()
      assert.equal(new Set(ids).size,г===4?10:30)
      assert.equal(new Set(строки.map(x=>x.n)).size,строки.length)
      for(const строка of строки) {
        assert.ok(строка.n>(г-1)*40 && строка.n<г*40 && строка.n%10)
        assert.equal(строка.части.length,2)
        for(const id of строка.части)assert.equal(каталог.find(x=>x.id===id).n,строка.n)
      }
    }
  })
  it('каждая восьмёрка должна иметь совместимую пару без пересечения позиций',()=>{
    for(const [i,j] of [[0,1],[2,3],[4,5]]){
      const м=K.примерка(5)
      for(const n of [i,j])м.применить(м.план({i:n}))
      const с=м.снимок()
      assert.equal(с.счёт[i],8)
      assert.equal(с.счёт[j],8)
      assert.equal(new Set(с.вещи.map(x=>x.id)).size,16)
      assert.notEqual(с.вещи[12].id,с.вещи[13].id)
    }
  })
  it('в IV главе должны помещаться две шестёрки и четвёрка из 18 доступных частей',()=>{
    const м=K.примерка(4)
    assert.deepEqual(м.снимок().счёт,[6,6,4,0,0,0])
    for(const запрос of [{i:0,j:6},{i:3},{i:5,j:1},{меч:5}])assert.equal(м.план(запрос),null)
  })
})
describe('Суммарные свойства комплектов',()=>{
  it('каждое семейство должно складывать разные эффекты всех достигнутых порогов',()=>{
    assert.deepEqual(Object.keys(эффекты).sort(),[...K.список.map(x=>x.имя),'Киль','Буревестник'].sort())
    for(const [имя,строки] of Object.entries(эффекты)){
      assert.equal(строки.length,4)
      assert.equal(new Set(строки.map(x=>x.join())).size,4)
      const итог=[0,0,0]
      assert.deepEqual(K.бонус(имя,0),итог)
      for(const [j,ряд] of строки.entries()){
        assert.equal(ряд.length,3)
        assert.ok(ряд.every(v=>Number.isSafeInteger(v)&&v>=0))
        assert.deepEqual(K.бонус(имя,2*j+1),итог)
        ряд.forEach((v,k)=>итог[k]+=v)
        assert.deepEqual(K.бонус(имя,2*j+2),итог)
      }
      assert.ok(new Set(строки.map(x=>x.filter(Boolean).length)).size>1)
    }
  })
  it('у «Прилива» должны одновременно работать четыре разных прибавки',()=>{
    assert.deepEqual([2,4,6,8].map(n=>K.бонус('Прилив',n)),[[3,0,0],[3,0,4],[8,2,4],[16,2,7]])
  })
  it('предметы и бонусы двух восьмёрок должны попадать в итог по одному разу',()=>{
    const с=K.примерка(5).снимок()
    assert.deepEqual(с.предметы,[150,130,146])
    assert.deepEqual(с.бонусы.slice(0,2),[[3,16,6],[2,7,16]])
    assert.deepEqual(с.сумма,[155,153,168])
  })
})
describe('Замена с учётом порогов',()=>{
  it('предпросмотр одной части должен соответствовать точной замене одного экземпляра',()=>{
    for(const г of [4,5]){
      const м=K.примерка(г)
      for(const {i,j,k,id} of K.варианты(г).flat()) {
        const до=м.снимок(), п=м.план({i,j})
        assert.deepEqual(м.снимок(),до)
        if(до.вещи[k].id===id){assert.equal(м.применить(п),false);continue}
        assert.equal(п.замены.length,1)
        assert.ok(м.применить(п))
        const после=м.снимок()
        assert.deepEqual(после.сумма,п.после.сумма)
        assert.equal(после.вещи[k].id,id)
        assert.ok(м.отменить())
        assert.deepEqual(м.снимок().вещи,до.вещи)
      }
    }
  })
  it('замена двух частей в IV должна снимать одновременно оба бонуса за шесть',()=>{
    const п=K.примерка(4).план({i:2})
    assert.equal(п.замены.length,2)
    assert.deepEqual(п.после.счёт,[5,5,6,0,0,0])
    assert.deepEqual(п.до.сумма,[155,142,164])
    assert.deepEqual(п.после.бонусы.slice(0,3),[[0,3,4],[0,4,3],[8,2,4]])
    assert.deepEqual(п.после.сумма,[158,139,157])
  })
  it('замена печати из другого комплекта должна менять только подходящие счётчики',()=>{
    const м=K.примерка(5)
    for(const i of [2,5,0]){
      const j=K.список[i].места.indexOf(14)
      const план=м.план({i,j})
      const старая=м.снимок().вещи[14]
      assert.ok(м.применить(план))
      const с=м.снимок()
      assert.equal(с.вещи[14].имя,K.список[i].имя)
      assert.notEqual(с.вещи[14].id,старая.id)
      assert.deepEqual(с.счёт,план.до.счёт.map((n,k)=>n+Number(i===k)-Number(старая.i===k)))
      assert.deepEqual(с.предметы,план.до.предметы)
    }
  })
  it('одинаковое кольцо из двух мест не должно давать ещё одну часть',()=>{
    const в=K.примерка(5).снимок().вещи
    в[13]={...в[12],k:13,id:'second'}
    assert.deepEqual(K.итоги(в).счёт.slice(0,2),[8,7])
  })
  it('уникальный клинок должен учитывать потерю восьмой части и разницу в заточке',()=>{
    const м=K.примерка(5)
    for(const [меч,итог] of [[5,[158,151,168]],[7,[162,155,168]]]){
      const п=м.план({меч})
      assert.equal(п.после.атака,S.сила({...S.каталог[2],заточка:меч}))
      assert.deepEqual(п.после.сумма,итог)
      assert.deepEqual(п.после.счёт.slice(0,2),[7,8])
      assert.deepEqual(п.после.бонусы[0],[0,8,6])
      assert.deepEqual(п.до.бонусы[0].map((v,k)=>v-п.после.бонусы[0][k]),[3,8,0])
      assert.deepEqual(п.после.бонусы.slice(1),п.до.бонусы.slice(1))
    }
  })
  it('при совпадающей версии план другой главы не должен менять вещи',()=>{
    for(const [а,б] of [[4,5],[5,4]]) {
      const м=K.примерка(б), до=м.снимок(), п=K.примерка(а).план({i:2})
      assert.equal(п.версия,до.версия)
      assert.equal(м.применить(п),false)
      assert.deepEqual(м.снимок(),до)
    }
  })
  it('отмена должна вернуть прежние предметы без повторного применения устаревшей заявки',()=>{
    const м=K.примерка(5), в=м.снимок().вещи, п=м.план({i:3})
    assert.ok(м.применить(п))
    assert.equal(м.применить(п),false)
    assert.ok(м.отменить())
    assert.equal(м.применить(п),false)
    assert.equal(м.отменить(),false)
    assert.deepEqual(м.снимок().вещи,в)
  })
})
describe('Места добычи',()=>{
  it('при одинаковом числе ожидаемых находок направленный поиск должен сокращать путь к новой восьмёрке',()=>{
    const всё=F.расчёт(5,3,false), выбор=F.расчёт(5,3,true)
    assert.ok(выбор[5]<всё[5] && выбор[6]<всё[6])
    for(const х of [всё,выбор])assert.ok(Math.abs(х[7]/х[4]-.30)<.015)
  })
})
