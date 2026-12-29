'use strict'

// Эскиз. g — число завершённых глав. Вход в следующую главу его не меняет.
// Обычный <script> открывает window.Levels, CommonJS получает тот же объект.
var Levels = (() => {
  const шкала = Array.from({length:61},(_,g)=>{
    if(g<=3) return 8+4*g
    // Предложение до XXV. Каждый пятый шаг после III короче на уровень.
    if(g<=25) return 20+2*(g-3)-Math.floor((g-3)/5)
    if(g<=30) return 60+2*(g-25)
    return 70+(g-30)
  })

  function предел(g) {
    if(!Number.isInteger(g) || g<0 || g>60) throw RangeError('Нужно от 0 до 60 полностью пройденных глав')
    return шкала[g]
  }

  function глава(уровень) {
    if(!Number.isInteger(уровень) || уровень<1 || уровень>100) throw RangeError('Нужен уровень от 1 до 100')
    return шкала.findIndex(потолок=>потолок>=уровень)
  }

  return Object.freeze({предел,глава})
})()

if(typeof module!=='undefined') module.exports=Levels
