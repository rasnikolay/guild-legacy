const {describe,it}=require('node:test');
const assert=require('node:assert/strict');
const fs=require('node:fs');
const path=require('node:path');
const vm=require('node:vm');

const html=fs.readFileSync(path.join(__dirname,'..','ridge.html'),'utf8');
function part(first,next){
  const start=html.indexOf(first), end=html.indexOf(next,start);
  assert.ok(start>=0&&end>start);
  return html.slice(start,end);
}

// Выполняем код самого макета с управляемыми часами и без отрисовки.
function shift(){
  let now=60000;
  const play={},document={hidden:false};
  const context={Date:{now:()=>now},document,$:()=>play,updateClock(){},render(){},notice(){}};
  const run=vm.runInNewContext([
    part('const fresh=','const canLink='),
    part('function sync(){',"$('build').onclick"),
    part("$('play').onclick","for(let [id,m]"),
    ';({state,sync,hide(){hiddenAt=Date.now()}})'
  ].join('\n'),context,{filename:'ridge.html'});
  return {
    state:run.state,
    at(t){now=t;run.sync()},
    toggle(){play.onclick()},
    hide(){document.hidden=true;run.hide()},
    show(){document.hidden=false;run.sync()}
  };
}

describe('Автоматическое начисление в макете',()=>{
  it('не должно начислять повторно минуту после перевода часов назад',()=>{
    const w=shift();
    w.at(120000);
    assert.equal(w.state.minutes,1);
    const paid=w.state.coin;
    w.at(60000);
    w.at(120000);
    assert.equal(w.state.coin,paid);
    assert.equal(w.state.minutes,1);
    w.at(180000);
    assert.equal(w.state.minutes,2);
  });
  it('должно хранить долю минуты без начисления за паузу',()=>{
    const w=shift();
    w.at(90000);
    w.toggle();
    w.at(150000);
    w.at(90000);
    w.toggle();
    w.at(179999);
    assert.equal(w.state.minutes,0);
    w.at(180000);
    assert.equal(w.state.minutes,1);
  });
  it('должно ограничивать выработку за время отсутствия',()=>{
    const w=shift();
    const before=w.state.coin;
    w.hide();
    w.at(60000*13);
    assert.equal(w.state.coin,before);
    w.show();
    assert.equal(w.state.coin-before,10*12);
    assert.equal(w.state.minutes,12);
  });
});
