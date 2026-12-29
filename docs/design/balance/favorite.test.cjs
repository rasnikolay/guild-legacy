'use strict'

const {describe,it}=require('node:test')
const assert=require('node:assert/strict')
const fs=require('node:fs')
const vm=require('node:vm')
const Favorite=require('./favorite.js')
const К=require('./sets.js')
const М=require('./dust.js')
const эффекты=require('./set-effects.js')

describe('Отметка комплекта',()=>{
  it('должна хранить одно имя до явной замены или снятия',()=>{
    assert.equal(Favorite.текущий(),'')
    for(const имя of Object.keys(эффекты)){
      Favorite.выбрать(имя)
      assert.equal(Favorite.текущий(),имя)
    }
    Favorite.выбрать('')
    assert.equal(Favorite.текущий(),'')
  })
  it('не должна заменять избранное неизвестным комплектом',()=>{
    Favorite.выбрать('Киль')
    for(const имя of ['неизвестный','constructor','__proto__',null,undefined]){
      Favorite.выбрать(имя)
      assert.equal(Favorite.текущий(),'Киль')
      assert.deepEqual(Favorite.источники(имя),[])
    }
    Favorite.выбрать('')
  })
})

describe('Части комплекта на карте',()=>{
  it('должны совпадать с восемью экземплярами каждой из шести коллекций',()=>{
    for(const части of К.варианты(5)){
      const ряд=Favorite.источники(части[0].имя)
      assert.deepEqual(ряд,части.map(x=>({n:x.n,слот:x.k,имя:К.места[x.k]})))
      assert.equal(new Set(ряд.map(x=>x.слот)).size,8)
    }
  })
  it('должны указывать на открытие качества конкретной вещи для двух поздних комплектов',()=>{
    for(const имя of ['Киль','Буревестник']){
      const части=М.набор(360).filter(x=>x.набор===имя).sort((a,b)=>a.источник-b.источник)
      const ряд=Favorite.источники(имя)
      assert.deepEqual(ряд,части.map(x=>({n:x.источник,слот:x.слот,имя:x.имя})))
      assert.equal(ряд.length,8)
    }
    assert.deepEqual(Favorite.источники('Киль').slice(0,2),[
      {n:270,слот:5,имя:'Пояс боцмана'},{n:280,слот:1,имя:'Кираса капитана'}
    ])
  })
  it('не должны пропадать при сортировке в другом окне или совпадении этапов',()=>{
    const ряд=Favorite.источники('Прилив')
    ряд.splice(0,2)
    assert.deepEqual(Favorite.источники('Прилив').filter(x=>x.n===144).map(x=>x.слот),[5,14])
  })
})

// Обычные скрипты эскиза исполняются без CommonJS. Сессии разных документов
// можно разделить, не касаясь браузера и реальных данных.
const код=['gear-path','smithing','set-effects','sets','quality','dust','favorite']
  .map(имя=>new vm.Script(fs.readFileSync(require.resolve('./'+имя+'.js'),'utf8'),{filename:имя+'.js'}))
const папка='file:///sketch/'
function страница(путь,хранилище=new Map(),state=null){
  const события=[]
  const location={href:new URL(путь,папка).href,assign(v){this.next=v},replace(v){this.next=v}}
  const history={state,length:2,back(){this.назад=true},replaceState(v,_,url){
    this.state=v
    if(url) location.href=url
  }}
  const окно=vm.createContext({
    URL,URLSearchParams,location,history,CustomEvent,
    sessionStorage:{getItem:k=>хранилище.get(k)??null,setItem:(k,v)=>хранилище.set(k,v)},
    dispatchEvent:e=>события.push([e.type,e.detail]),addEventListener(){}
  })
  окно.window=окно
  for(const файл of код) файл.runInContext(окно)
  return {F:окно.Favorite,события,location,history}
}

describe('Передача выбора между эскизами',()=>{
  it('должна отправлять одно событие на каждое изменение, без автосмены при просмотре',()=>{
    const {F,события}=страница('sets.html')
    F.выбрать('Киль')
    F.выбрать('Киль')
    F.источники('Прилив')
    F.выбрать('Пламя')
    F.выбрать('')
    assert.deepEqual(события,['Киль','Пламя',''].map(x=>['favoritechange',x]))
  })
  it('должна сохранить остальные параметры и точный hash при установке и снятии',()=>{
    const {F}=страница('equipment.html')
    for(const имя of ['Киль','']){
      F.выбрать(имя)
      const url=new URL(F.ссылка('regions.html?test=1&favorite=Утёс#VII-30'),папка)
      assert.deepEqual(url.searchParams.getAll('favorite'),[имя])
      assert.equal(url.searchParams.get('test'),'1')
      assert.equal(url.hash,'#VII-30')
    }
  })
  it('должна передавать активный источник и не переводить на чужой этап',()=>{
    const {F,location}=страница('equipment.html?favorite=Киль')
    F.наКарту(293)
    assert.equal(location.next,undefined)
    F.наКарту(280)
    const url=new URL(location.next)
    assert.equal(url.hash,'#VII-40')
    assert.equal(url.searchParams.get('favorite'),'Киль')
    assert.equal(url.searchParams.get('from'),'equipment')
  })
  it('должна снять звезду при возврате назад в общей сессии даже со старым параметром',()=>{
    const сессия=new Map()
    const вход=страница('https://example.test/sets.html?favorite=Пламя#type1',сессия,{other:15})
    вход.F.наКарту(50)
    const карта=страница(вход.location.next,сессия)
    assert.equal(карта.F.откуда(),'sets')
    карта.F.выбрать('')
    карта.F.вернуться()
    assert.equal(карта.history.назад,true)
    const снова=страница(вход.location.href,сессия,вход.history.state)
    assert.equal(снова.F.текущий(),'')
    assert.equal(снова.history.state.other,15)
    assert.equal(new URL(снова.location.href).hash,'#type1')
  })
  it('должна восстановить примерку и передать явное снятие при раздельных хранилищах файлов',()=>{
    const отдельно=new Map()
    const вход=страница('sets.html#looks1',отдельно,{sets:{глава:5},setCard:{имя:'Прилив'}})
    вход.F.выбрать('Прилив')
    вход.F.наКарту(144)
    const карта=страница(вход.location.next)
    assert.equal(карта.F.текущий(),'Прилив')
    assert.equal(new URL(карта.location.href).hash,'#IV-24')
    карта.F.выбрать('')
    карта.F.вернуться()
    const снова=страница(карта.location.next,отдельно)
    assert.equal(снова.F.текущий(),'')
    assert.equal(снова.history.state.sets.глава,5)
    assert.equal(снова.history.state.setCard.имя,'Прилив')
    assert.equal(new URL(снова.location.href).hash,'#looks1')
  })
  it('должна учитывать прямую ссылку с пустым выбором независимо от старой отметки вкладки',()=>{
    const сессия=new Map()
    страница('equipment.html?favorite=Киль',сессия)
    assert.equal(страница('sets.html',сессия).F.текущий(),'Киль')
    assert.equal(страница('sets.html?favorite=',сессия).F.текущий(),'')
    assert.equal(страница('equipment.html',сессия).F.текущий(),'')
  })
})
