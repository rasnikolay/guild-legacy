'use strict'

// Единственная отметка в рамках вкладки. Этапы своих вещей берём из тех же
// двух моделей, что примерка и повышение качества.
var Favorite = (() => {
  const браузер=typeof window!=='undefined'
  const К=браузер?коллекции(GearPath,Smithing,SetEffects):require('./sets.js')
  const М=браузер?мастерская(Quality,Smithing,GearPath,К):require('./dust.js')
  const каталог=new Map()
  function добавить(набор,n,слот,имя) {
    if(!каталог.has(набор)) каталог.set(набор,[])
    каталог.get(набор).push(Object.freeze({n,слот,имя}))
  }
  for(const x of К.варианты(5).flat()) добавить(x.имя,x.n,x.k,К.места[x.k])
  for(const x of М.набор(360)) добавить(x.набор,x.источник,x.слот,x.имя)
  for(const ряд of каталог.values()) ряд.sort((a,b)=>a.n-b.n)

  const источники=имя=>каталог.get(имя)?.slice()??[]
  const текущий=()=>звезда
  const адрес=браузер?new URL(window.location.href):null
  const ключ='guild-legacy:favorite:'+ (адрес?new URL('.',адрес).pathname:'')
  const страница=адрес?.pathname.split('/').pop().split('.')[0]
  const сравнения=['sets','equipment']
  const откуда=()=>{
    const из=адрес?.searchParams.get('from')
    return сравнения.includes(из)?из:''
  }
  let звезда=''
  function прочитать(k) {
    try {return window.sessionStorage.getItem(k)} catch {return null}
  }
  function записать(k,v) {
    try {window.sessionStorage.setItem(k,v)} catch { /* Работает и с одной ссылкой. */ }
  }
  function ссылка(путь) {
    const [до,...хвост]=путь.split('#')
    const раздел=до.indexOf('?')
    const параметры=new URLSearchParams(раздел<0?'':до.slice(раздел+1))
    параметры.set('favorite',звезда)
    return (раздел<0?до:до.slice(0,раздел))+'?'+параметры+(хвост.length?'#'+хвост.join('#'):'')
  }
  function сохранить() {
    записать(ключ,звезда)
    const url=new URL(window.location.href)
    if(url.searchParams.has('favorite')) url.searchParams.set('favorite',звезда)
    const h=window.history
    try {h.replaceState({...h.state,favorite:звезда},'',url.href)}
    catch {h.replaceState({...h.state,favorite:звезда},'')}
  }
  function выбрать(имя) {
    // Установка идемпотентна. Снимаем только по явной команде выбрать('').
    if(имя===звезда || (имя!==''&&!каталог.has(имя))) return звезда
    звезда=имя
    if(браузер){
      сохранить()
      window.dispatchEvent(new CustomEvent('favoritechange',{detail:звезда}))
    }
    return звезда
  }

  // В file:// хранилища двух документов могут быть раздельными. Снимок
  // примерки остаётся в исходном документе, в ссылку попадает только выбор.
  const обратный=имя=>ключ+':return:'+имя
  function наКарту(n) {
    if(!браузер||!источники(звезда).some(x=>x.n===n)) return
    const url=new URL(ссылка('regions.html'),адрес)
    if(сравнения.includes(страница)){
      const {sets,equipment,setCard}=window.history.state??{}
      const исходный=new URL(window.location.href)
      записать(обратный(страница),JSON.stringify({sets,equipment,setCard,hash:исходный.hash}))
      url.searchParams.set('from',страница)
      // Положение взято из открытой примерки, независимо от запрошенной части.
      url.searchParams.set('n',страница==='equipment'?360:sets?.глава===4?159:199)
    }
    url.hash=Smithing.метка(n).replace('–','-')
    window.location.assign(url.href)
  }
  function вернуться() {
    if(!браузер) return
    const из=откуда()
    if(!из) return
    if(window.history.length>1 && прочитать(обратный(из))){
      window.history.back()
      return
    }
    // Если файл карты не видит сессию примерки, передаём и снятие звезды
    // явно. На исходной странице снимок читается до создания интерфейса.
    window.location.replace(ссылка(из+'.html?return=1'))
  }
  if(браузер){
    const h=window.history
    if(сравнения.includes(страница)&&адрес.searchParams.get('return')==='1'){
      const запас=прочитать(обратный(страница))
      адрес.searchParams.delete('return')
      let запись
      try {запись=JSON.parse(запас)} catch { /* Нет пригодной записи возврата. */ }
      const состояние={...h.state}
      if(запись?.setCard){
        состояние[страница]=запись[страница]
        состояние.setCard=запись.setCard
        адрес.hash=запись.hash
      }
      try {h.replaceState(состояние,'',адрес.href)} catch {h.replaceState(состояние,'')}
    }
    // Новая прямая ссылка имеет приоритет, в том числе ?favorite=.
    // При возврате назад прежний параметр уже обработан на первом входе.
    const вход=адрес.searchParams.get('favorite')
    const сессия=прочитать(ключ)??h.state?.favorite
    const имя=h.state?.favorite===undefined && (вход===''||каталог.has(вход))?вход:сессия
    звезда=каталог.has(имя)?имя:''
    сохранить()
    window.addEventListener('pageshow',e=>{
      if(e.persisted) выбрать(прочитать(ключ))
    })
  }
  return Object.freeze({текущий,выбрать,источники,ссылка,откуда,вернуться,наКарту})
})()

if(typeof module!=='undefined') module.exports=Favorite
