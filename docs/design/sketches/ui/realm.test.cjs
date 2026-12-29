// Проверка связанного эскиза. Запуск из корня проекта через node --test docs/design/sketches/ui/realm.test.cjs
const {describe,it}=require('node:test');
const assert=require('node:assert/strict');
const fs=require('node:fs');
const path=require('node:path');
const vm=require('node:vm');
const source=new vm.Script(fs.readFileSync(path.join(__dirname,'realm.js'),'utf8'),{filename:'realm.js'});
function world(){
  let now=1000000, current, tick, url;
  function open(hash=''){
    const context={
      window:{}, location:{hash,assign(next){url=next}},
      Date:{now:()=>now}, URLSearchParams, setInterval(fn){tick=fn}
    };
    source.runInNewContext(context);
    current=context.window.realm;
  }
  open();
  return {
    get realm(){return current},
    stock(id){return current.resources.find(r=>r.id===id)},
    after(ms){now+=ms;tick()},
    get now(){return now},
    move(page,scene,delay=0){
      url='';
      current.visit(page+'.html',scene);
      assert.ok(url.startsWith(page+'.html#'));
      now+=delay;
      open(url.substring(url.indexOf('#')));
    }
  };
}

describe('Переход между двором, домом и землями',()=>{
  it('должен переносить доли минуты через несколько сцен',()=>{
    const w=world(),start=w.stock('wood').amount;
    w.after(4999);
    assert.equal(w.stock('wood').amount,start);
    w.move('estate','rooms',1);
    assert.equal(w.stock('wood').amount,start+1);
    w.move('guild','inn');
    assert.equal(w.stock('wood').carry,0);
  });
  it('должен применять прибавку за исследование ровно со срока окончания',()=>{
    const w=world(),start=w.stock('wood').amount;
    w.realm.extra.guild={timers:{saw:w.now+30000},research:[]};
    w.move('lands','map');
    w.after(29999);
    assert.equal(w.stock('wood').rate,12);
    w.after(1);
    assert.equal(w.stock('wood').rate,18);
    w.after(30000);
    w.move('guild','gate');
    assert.equal(w.stock('wood').amount-start,15);
    assert.equal(w.realm.extra.guild.research.length,1);
    assert.equal(w.stock('wood').rate,18);
  });
  it('должен учитывать параллельное завершение двух работ при смене места',()=>{
    const w=world();
    w.realm.extra.guild={timers:{hammer:w.now+60000,flask:w.now+60000},research:['saw']};
    const potion=w.stock('potion').amount;
    w.move('estate','lane',80000);
    assert.equal(w.stock('potion').amount-potion,1);
    assert.equal(w.stock('metal').rate,9);
    w.move('guild','yard');
    assert.equal(w.realm.extra.guild.research.length,3);
  });
  it('должен восстановить вид двора, этаж и комнату после возвращения',()=>{
    const w=world(),start=w.stock('gold').amount;
    w.realm.extra.estate={phase:5,finish:w.now+55000,house:1,houseFinish:w.now+45000,
      fittings:{oren:w.now+30000},beds:['oren']};
    w.move('lands','map');
    w.after(90000);
    w.move('guild','gate');
    w.move('estate','rooms');
    const h=w.realm.extra.estate;
    assert.equal(w.realm.artwork[h.phase],'yard-marble');
    assert.equal(h.house,2);
    assert.equal(h.beds[0],'oren');
    assert.equal(h.fittings.oren,-1);
    assert.equal(w.stock('gold').amount-start,19);
    w.after(60000);
    assert.equal(w.stock('gold').rate,13);
    assert.equal(h.phase,6);
  });
  it('должен учитывать время в пути и смену ставки даже после суток',()=>{
    const w=world(),start=w.stock('wood').amount;
    w.realm.extra.guild={timers:{saw:w.now+30000},research:[]};
    w.move('lands','map',86460000);
    assert.equal(w.stock('wood').amount-start,15+24*60*18);
  });
  it('не должен оплачивать уже прошедшее время повторно при откате часов в пути',()=>{
    const w=world(),start=w.stock('wood').amount;
    w.after(10000);
    w.move('estate','rooms',-5000);
    w.after(5000);
    assert.equal(w.stock('wood').amount-start,2);
  });
  it('не должен дублировать одиночный караул в той же земле',()=>{
    const w=world();
    assert.ok(w.realm.assign('oren','guard:forest'));
    assert.equal(w.realm.assign('lev','guard:forest'),false);
    assert.equal(w.realm.job('lev'),'free');
    assert.equal(w.stock('gold').rate,24);
  });
  it('не должен занимать одного спутника в гарнизоне и походе одновременно',()=>{
    const w=world();
    assert.ok(w.realm.assign('oren','guard:forest'));
    assert.equal(w.realm.assign('oren','march'),false);
    assert.equal(w.realm.job('oren'),'guard:forest');
  });
  it('должен снимать только надбавку при отзыве последнего защитника',()=>{
    const w=world();
    w.realm.extra.lands={passed:[40,40,40,10,0]};
    w.realm.assign('oren','guard:forest');
    assert.equal(w.stock('gold').rate,24);
    w.move('guild','gate');
    w.realm.assign('oren','free');
    w.realm.assign('oren','march');
    w.move('lands','map');
    assert.equal(w.stock('gold').rate,12);
    assert.equal(w.realm.extra.lands.passed[3],10);
    assert.equal(w.realm.job('oren'),'march');
  });
  it('не должен списывать часть цены при нехватке другого материала',()=>{
    const w=world(),gold=w.stock('gold').amount;
    assert.equal(w.realm.spend({gold:5,wood:w.stock('wood').amount+1}),false);
    assert.equal(w.stock('gold').amount,gold);
  });
});

function command(page,fn,context){
  const html=fs.readFileSync(path.join(__dirname,'..',page+'.html'),'utf8');
  const start=html.indexOf('function '+fn+'(){');
  const end=html.indexOf('\n}',start);
  assert.ok(start>=0&&end>start);
  vm.runInNewContext(html.slice(start,end+2)+'\n'+fn+'()',context,{filename:page+'.html'});
}

describe('Срок новой работы после перевода часов назад',()=>{
  it('не должен засчитывать прошлое время при запуске исследования',()=>{
    const w=world();
    w.after(-90000);
    const {realm}=w;
    const state=realm.extra.guild={timers:{},research:[]};
    command('guild','learn',{realm,Date:{now:()=>w.now},knowledge:realm.knowledge,chosen:0,
      timers:state.timers,processing:false,blocked:()=>false,byId:()=>({focus(){}}),report(){},sync:realm.accrue});
    assert.equal(state.timers.saw,1030000);
    w.move('estate','rooms');
    w.after(119999);
    assert.equal(w.realm.extra.guild.research.length,0);
    w.after(1);
    assert.equal(w.realm.extra.guild.research.length,1);
  });
  it('должен отсчитывать новый проект от последнего учтённого времени',()=>{
    const w=world();
    w.after(-90000);
    const {realm}=w;
    const state=realm.extra.estate={phase:0,finish:0};
    command('estate','pay',{realm,Date:{now:()=>w.now},modal:{type:'project',key:'yard',cost:{wood:1}},
      plan:()=>({time:30}),end:()=>state.finish,member:()=>false,setEnd:(_,at)=>{state.finish=at},
      panel:{close(){}},opener:'',render:realm.accrue});
    assert.equal(state.finish,1030000);
    w.after(119999);
    assert.equal(state.phase,0);
    w.after(1);
    assert.equal(state.phase,1);
  });
});
