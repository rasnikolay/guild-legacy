'use strict'
const $ = s=>document.querySelector(s)
const G = GearPath
let n=120, серия=3, выбор=1, приоритет='части', фарм=0
let состояние
const ряды = [[4,10,1,6,9,2,5,3],[7,11,0,8,12,13,14,15]]
const кнопки = []
const замок = '<svg class="lock" aria-hidden="true" viewBox="0 0 24 24" stroke="currentColor" stroke-width="1.6" fill="#0c1b22"><rect x="4" y="10" width="16" height="12" rx="2"/><path fill="none" d="M7 10V7a5 5 0 0 1 10 0v3M12 15v3"/></svg>'
const метки = [
  '<path fill="currentColor" d="M27 5c2 14-13 12-10 26-5-3-7-8-7-8C0 42 17 51 27 51c18 0 28-17 14-33 0 0 0 10-6 10 3-12-8-23-8-23M26 27c2 6 10 9 7 15-3 7-14 3-12-5l2 3z" fill-rule="evenodd"/>',
  '<path fill="currentColor" d="m3 44 14-25 4 5L31 8l23 36H42L31 20l-5 10 8 14H23l-6-12-6 12z"/>'
]
const отбор = ['по боссу','к защите']
const смысл = ['Усиливает урон по боссу.', 'Снижает урон, который получает герой.']
function значок(i) {
  const x = состояние.надето[i], закр=i>=состояние.открыто
  const огни = x ? '<span class="pips" aria-hidden="true">'+'<i></i>'.repeat(1+x.q)+'</span>' : ''
  return '<span class="glyph">'+illustration(i,x?.набор??null,x?.q??0)+(закр?замок:огни)+'</span>'
}
function выбрать(i) {
  выбор=i
  кнопки.forEach((b,k)=>b.setAttribute('aria-pressed',String(k===выбор)))
  const x=состояние.надето[i]
  const допуск=состояние.границы[i]
  const часть=x?.набор!=null?' · '+G.имена[x.набор]:''
  const название=x ? G.места[i]+' · '+G.качество[x.q].toLowerCase()+' качество' : G.места[i]
  const откроется=G.схема.find(([, ,м])=>м>i)[0]
  const источник=x ? (x.n===0?'Стартовая вещь':(x.сильная?'Рубеж ':'Вылазка · ')+G.этап(x.n))+часть :
    допуск===null ? 'Откроется после '+G.этап(откроется) : 'Свободно'
  $('#detail').className='pick '+(x?'q'+x.q:'empty')
  $('#detail').innerHTML=значок(i)+'<div class="word"><div id="slot-name">'+название+'</div><p id="slot-info">'+источник+
    (допуск===null || x?.q===допуск?'':' · До '+['обычного','добротного','редкого','эпического'][допуск])+'</p></div>'
  $('#limits').querySelectorAll('i').forEach((el,k)=>el.classList.toggle('marked',i===k))
}
function комплект(индекс,прежде) {
  const число=состояние.части[индекс], предел=n<=40?0:n<=80?2:4
  const бонус=Math.floor(число/2), было=Math.floor((прежде?.части[индекс]??число)/2)
  const d=бонус-было
  const эффект=бонус?'+'+бонус+' '+отбор[индекс]:предел?'За 2 части':'С главы II'
  const сравнение=d?(индекс?'Защита':'По боссу')+' '+было+' → '+бонус+' ('+(d>0?'+':'−')+Math.abs(d)+')':эффект
  const блок=$(индекс?'#rock':'#flame')
  блок.dataset.hint=смысл[индекс]+' Каждые две разные надетые части дают +1 '+отбор[индекс]+'.'+
    (предел?'':' Первые части доступны в главе II.')
  const ячейки=Array.from({length:8},(_,k)=>'<i class="'+(k<число?'live':k<предел?'':'beyond')+'"></i>').join('')
  блок.innerHTML='<svg class="seal" aria-hidden="true" viewBox="0 0 56 56">'+метки[индекс]+'</svg>'+
    '<div class="part-body"><div class="row"><b class="part-name">'+G.имена[индекс]+'</b><span class="buff '+(d>0?'gain':d<0?'loss':'')+'">'+сравнение+
    '</span><strong class="count">'+число+' / 8</strong></div><div class="gems" aria-hidden="true">'+ячейки+
    '</div><span class="sr">В главе доступно частей — '+предел+'</span></div>'
}
function показать() {
  const прежде=состояние
  const путь=G.примерка({серия,приоритет})
  путь.пройти(n)
  for(let i=1;i<=фарм;i++) путь.вылазка(i)
  const с=состояние=путь.снимок()
  $('#time').value=n
  $('#time').setAttribute('aria-valuetext',G.этап(n))
  $('#mark').textContent=G.этап(n)
  $('#prev').disabled=n===0
  $('#next').disabled=n===120
  $('#farm').disabled=n===0 || фарм>=100
  $('#farm-count').textContent=фарм?'Ещё '+фарм:''
  $('#worn').innerHTML=с.занято+'<small> / 16</small>'
  $('#bag').innerHTML='В сумке <b>'+с.сумка.length+'</b>'
  $('#epics').textContent='Надето · '+с.эпических
  $('#cap').textContent=с.доступно?'Эпическое качество доступно для '+с.доступно+' из 16 мест':'Первые эпические вещи — в главе III'
  $('#limits').innerHTML=с.границы.map((q,i)=>'<i class="'+(с.надето[i]?.q===3?'found':q===3?'possible':'')+'"></i>').join('')
  комплект(0,прежде)
  комплект(1,прежде)
  document.querySelectorAll('[data-stage]').forEach(b=>b.setAttribute('aria-pressed',String(Number(b.dataset.stage)===Math.max(1,Math.ceil(n/40))*40)))
  document.querySelectorAll('[data-mode]').forEach(b=>b.setAttribute('aria-pressed',String(b.dataset.mode===приоритет)))
  кнопки.forEach((b,i)=>{
    const x=с.надето[i]
    b.className='slot '+(x?'q'+x.q:'empty')
    b.innerHTML=значок(i)+'<span>'+G.места[i]+'</span>'
    b.setAttribute('aria-label',G.места[i]+(x?' · '+G.качество[x.q]:i>=с.открыто?' · Закрыто':' · Свободно'))
  })
  выбрать(выбор)
  $('#status').textContent=G.этап(n)+'. Надето '+с.занято+'. Части '+с.части.join(' и ')+'. Эпических вещей '+с.эпических
}
function этап(номер) {
  if (номер===n) return
  n=номер
  фарм=0
  выбор=n===0?0:G.открыто(n)-1
  показать()
}
ряды.forEach((ряд,сторона)=>ряд.forEach((i,j)=>{
  const b=document.createElement('button')
  b.dataset.slot=i
  кнопки[i]=b
  b.onclick=()=>выбрать(i)
  b.onkeydown=e=>{
    const куда={ArrowUp:ряд[Math.max(0,j-1)],ArrowDown:ряд[Math.min(7,j+1)],ArrowLeft:ряды[0][j],ArrowRight:ряды[1][j]}[e.key]
    if (куда===undefined) return
    e.preventDefault()
    кнопки[куда].focus()
    выбрать(куда)
  }
  $(сторона?'#right':'#left').append(b)
}))
document.querySelectorAll('[data-stage]').forEach(b=>b.onclick=()=>этап(Number(b.dataset.stage)))
document.querySelectorAll('[data-mode]').forEach(b=>b.onclick=()=>{приоритет=b.dataset.mode;показать()})
$('#roll').onclick=()=>{серия++; показать()}
$('#prev').onclick=()=>этап(Math.max(0,n-5))
$('#next').onclick=()=>этап(Math.min(120,n+5))
$('#time').oninput=e=>этап(Number(e.target.value))
$('#farm').onclick=()=>{if(n>0&&фарм<100)фарм+=5; показать()}
$('#reset').onclick=()=>{приоритет='части';серия=3;фарм=0;n=120;выбор=1;состояние=null;показать()}
показать()
