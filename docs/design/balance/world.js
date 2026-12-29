'use strict'

// Номер главы начинается с единицы. Внутренние номера этапов 1…400.
// Единственная граница продвижения — число побед на последовательных этапах.
const World = ((R,S)=>{
  const ориентиры=[
    ['peaks',241,359,'Горы'],['vale',526,713,'Долина'],
    ['ruins',869,733,'Руины'],['forest',467,517,'Лес'],
    ['crater',845,411],['fjord',1139,578],['port',1468,616],
    ['salt',1483,251],['pass',1131,174],['stars',610,118]
  ]
  const главы=ориентиры.map(([key,x,y,имя],i)=>Object.freeze({
    key,г:i+1,рим:S.метка(i*40+1).split('–')[0],имя:имя??R.список[i-4].имя,
    x:x/1672,y:y/941,мест:Math.max(1,Math.min(7,i-1))
  }))
  const глава=n=>Number.isInteger(n)&&n>=1&&n<=400?главы[Math.ceil(n/40)-1]:null
  function адрес(hash){
    const [,рим,этап]=String(hash).match(/^#?([IVX]+)[–-]([1-9]|[1-3]\d|40)$/)??[]
    const земля=главы.find(x=>x.рим===рим)
    return земля?(земля.г-1)*40+Number(этап):null
  }
  function путь(пройдено){
    if(!Number.isInteger(пройдено)||пройдено<0||пройдено>400)throw RangeError('Нужно от 0 до 400 последовательных побед')
    const цель=()=>глава(Math.min(400,пройдено+1))
    const видно=г=>Number.isInteger(г)&&г>=1&&г<=(пройдено>=200?10:5)
    const вход=г=>видно(г)&&пройдено>=(г-1)*40
    const счёт=г=>вход(г)?Math.min(40,пройдено-(г-1)*40):0
    const доступен=n=>!!глава(n)&&вход(глава(n).г)&&n<=пройдено+1
    function победа(n){
      if(!доступен(n)||n!==пройдено+1)return null
      пройдено=n
      return {этап:n,финал:n%40===0,разведка:n===200,следующий:n<400?n+1:null}
    }
    function причина(г) {
      if(вход(г))return ''
      if(!видно(г))return 'Разведка после V–40'
      return 'Сначала пройдите '+S.метка(40*(г-1))
    }
    return Object.freeze({число:()=>пройдено,цель,видно,вход,счёт,доступен,победа,причина})
  }

  // Центр в долях рисунка сохраняется при смене формы окна.
  const зажать=(v,a,b)=>Math.max(a,Math.min(v,b))
  const общий=Object.freeze({x:.5,y:.455,z:1})
  const начало=Object.freeze({x:.31,y:.584,z:1.55})
  const порог=2.28
  function кадр(w,h,вид){
    const z=зажать(вид.z,1,3.55)
    const ширина=Math.max(w,Math.min(w*1.10,h*1672/941))*z
    const высота=Math.max(h,Math.min(h*1.145,w*941/1672))*z
    const x=зажать(вид.x,w/(2*ширина),1-w/(2*ширина))
    const y=зажать(вид.y,h/(2*высота),1-h/(2*высота))
    return {x,y,z,ширина,высота,лево:w/2-x*ширина,верх:h/2-y*высота}
  }
  function увеличить(w,h,вид,коэф,px,py){
    const к=кадр(w,h,вид), z=зажать(к.z*коэф,1,порог)
    const x=к.x+(px-w/2)*(1-к.z/z)/к.ширина
    const y=к.y+(py-h/2)*(1-к.z/z)/к.высота
    const край=кадр(w,h,{x,y,z})
    return z===1?общий:{x:край.x,y:край.y,z}
  }
  function ближайшая(кадр,px,py){
    const x=(px-кадр.лево)/кадр.ширина, y=(py-кадр.верх)/кадр.высота
    const расстояние=г=>Math.hypot((г.x-x)*1672,(г.y-y)*941)
    const цель=главы.reduce((а,б)=>расстояние(а)<расстояние(б)?а:б)
    return расстояние(цель)<155?цель:null
  }
  return Object.freeze({главы:Object.freeze(главы),глава,адрес,путь,кадр,увеличить,ближайшая,общий,начало,порог})
})(...(typeof module!=='undefined'?[require('./regions.js'),require('./smithing.js')]:[Regions,Smithing]))
if(typeof module!=='undefined')module.exports=World
