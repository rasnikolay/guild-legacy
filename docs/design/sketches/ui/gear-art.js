'use strict'

// Те же значки мест и градиенты, что в локальном экране dress.html.
// Оба эскиза подключают эту версию после открытия body.
document.body.insertAdjacentHTML('afterbegin',`<svg class="defs" aria-hidden="true" width="0" height="0"><defs>
<linearGradient id="gold" x2=".3" y2="1"><stop stop-color="#fffad4"/><stop offset=".26" stop-color="#d6a553"/><stop offset=".48" stop-color="#875432"/><stop offset=".65" stop-color="#ffe7a4"/><stop offset="1" stop-color="#a56c38"/></linearGradient>
<linearGradient id="silver" x2=".2" y2="1"><stop stop-color="#fff"/><stop offset=".5" stop-color="#91a2ae"/><stop offset="1" stop-color="#55646f"/></linearGradient>
<path id="ray" d="M0 -12L2 -2L9 0L2 2L0 12L-2 2L-9 0L-2 -2Z"/>
<path id="shield" d="M0 -24Q10 -17 22 -17L19 4Q17 18 0 27Q-17 18 -19 4L-22 -17Q-10 -17 0 -24Z"/>
<g id="blade"><path fill="url(#silver)" stroke="#fffae4" d="M-5 9L-4 -21L0 -31L4 -21L5 9Z"/><path fill="#294462" d="M0 -26L3 -20L3 7L0 6Z"/><path fill="url(#gold)" d="M-15 13L-13 6L-4 8L0 5L4 8L13 6L15 13L4 12L2 21L5 25L0 31L-5 25L-2 21L-4 12Z"/><path fill="currentColor" d="M0 7L4 10L0 15L-4 10Z"/></g>
<linearGradient id="iron" x2="1" y2=".21"><stop stop-color="#455971"/><stop offset=".18" stop-color="#e0e9f2"/><stop offset=".46" stop-color="#738a9f"/><stop offset=".58" stop-color="#364a5a"/><stop offset=".84" stop-color="#b6cfde"/><stop offset="1" stop-color="#425874"/></linearGradient>
<linearGradient id="stone" x2=".7" y2="1"><stop stop-color="#fff"/><stop offset=".3" stop-color="currentColor"/><stop offset=".9" stop-color="#163046"/></linearGradient>
<g id="satchel">
 <path d="M-17 -10V-26Q-16 -35 0 -35T17 -26V-10" fill="none" stroke="url(#gold)" stroke-width="6"/>
 <path d="M-26 -21L-34 25Q-31 34 1 36Q32 34 34 25L27 -21Z" fill="#844925" stroke="url(#gold)" stroke-width="3"/>
 <path d="M-26 -4L-29 25L-14 28L-9 4ZM26 -4L29 25L14 28L9 4Z" fill="#321b1c" stroke="#dc9855"/>
 <path d="M-31 -26V-3L-9 8H9L31 -3V-26Z" fill="#b17233" stroke="url(#gold)" stroke-width="3"/>
 <path d="M-20 -24L-7 -18L0 -23L7 -18L20 -24L12 -8L0 -1L-12 -8Z" fill="url(#gold)"/>
 <path d="M-9 -6H9V15L0 22L-9 15Z" fill="#36252a" stroke="url(#gold)" stroke-width="2"/>
 <path d="M0 -3L7 6L0 15L-7 6Z" fill="#92dfd7"/>

</g><g id="crown"><path d="M-17 10L-21 -10L-9 -3L0 -18L9 -3L21 -10L17 10Z" fill="url(#gold)" stroke="#ffdda0"/><path d="M-13 12H13M-10 6H10" stroke="url(#gold)" stroke-width="3"/><path d="M0 -9L5 -2L0 5L-5 -2Z" fill="#6c1a17"/></g>
<g id="guard"><use href="#shield" fill="url(#silver)" transform="scale(.86)"/><use href="#shield" fill="#204460" transform="scale(.68)"/><path d="M-11 -7L-4 -5L0 -12L4 -5L11 -7L7 3L0 12L-7 3Z" fill="url(#silver)"/></g>
</defs></svg>`)
function illustration(slot,family=null,quality=0){
 const o={s:slot===13?12:slot,r:quality},kind=family===null?0:family+1,hue=['#71ddec','#ff9470','#afc8ff'][kind];
 const iron=kind===1?'url(#gold)':'url(#iron)',dark=['#13394c','#5c2331','#263557','#614320'][kind];
 const blade=[
  'M-6 10L-5 -22L0 -36L5 -22L6 10Z',
  'M-6 11Q-14 -14 9 -34Q6 -12 8 8Z',
  'M-6 12L-9 -18L-4 -28L0 -36L4 -28L9 -18L6 12Z',
  'M-6 11L-6 -19L-13 -23L-6 -30L0 -34L6 -30L13 -23L6 -19L6 11Z'
 ][kind];
 let art='';
 if(o.s===0)art='<g transform="rotate(39)"><path d="'+blade+'" fill="'+iron+'" stroke="#fff1cd"/><path d="M-3 10L0 -24L3 10Z" fill="'+dark+'"/><path d="M-1 6L0 -21L1 6Z" fill="'+hue+'"/><path d="M-4 9H4L3 25L6 30L0 35L-6 30L-3 25Z" fill="url(#gold)" stroke="#ffdfa1"/><path d="M-3 16L4 13M-3 21L4 18M-3 26L4 23" stroke="'+dark+'" stroke-width="2"/><path d="M-3 5L-14 3L-21 -4L-18 9L-4 13H4L18 9L21 -4L14 3L3 5Z" fill="url(#gold)" stroke="#ffd99e"/><path d="M0 -1L8 9L0 18L-8 9Z" fill="'+hue+'" stroke="'+dark+'" stroke-width="2"/></g>';
 if(o.s===1)art='<path d="M-30 -18L-14 -29Q0 -20 14 -29L30 -18L21 5L17 24L0 32L-17 24L-21 5Z" fill="'+dark+'" stroke="url(#gold)" stroke-width="2"/><path d="M-30 -20L-12 -29L-8 -21L-28 -10L-34 -11ZM30 -20L12 -29L8 -21L28 -10L34 -11Z" fill="'+iron+'" stroke="#fff1bc"/><path d="M-23 -12L-8 -20L0 -14L8 -20L23 -12L18 1L0 14L-18 1Z" fill="url(#stone)" stroke="url(#gold)" stroke-width="2" color="'+hue+'"/><path d="M-17 5L0 15L17 5V12L0 23L-17 12ZM-16 17L0 25L16 17V23L0 31L-16 23Z" fill="'+iron+'"/><path d="M-14 -12L0 -7L14 -12L0 7Z" fill="'+dark+'"/><path d="M0 -16L5 -7L0 4L-5 -7Z" fill="#ffe5ab"/>';
 if(o.s===2)art='<g transform="rotate(25)"><path d="M-20 1L-14 -6V-21L-9 -27L-5 -24L-4 -32L3 -32L5 -27L12 -30L15 -24L21 -24L22 -8L13 7L16 24L-18 31L-15 10L-26 -2L-25 -14L-19 -15L-15 -9Z" fill="'+iron+'" stroke="#ffe199"/><path d="M-6 -22V-11M4 -25V-13M13 -23V-11M-15 -16L19 -15M-15 -8L19 -7" fill="none" stroke="'+dark+'" stroke-width="2"/><path d="M-16 -5L-1 -11L17 -6L11 7L-11 10Z" fill="'+dark+'" stroke="url(#gold)" stroke-width="2"/><path d="M-13 8L14 3L20 26L-18 33Z" fill="url(#stone)" color="'+hue+'" stroke="#ffdfa0"/><path d="M-14 12L14 7M-16 27L18 20" fill="none" stroke="url(#gold)" stroke-width="4"/><path d="M0 -8L7 -1L0 6L-7 -1Z" fill="'+hue+'"/></g>';
 if(o.s===3)art='<g transform="rotate(-16)"><path d="M-23 -29L11 -26L8 -6L13 11L26 19L25 26L-16 26L-23 21L-19 2Z" fill="'+dark+'" stroke="#f1ca86" stroke-width="2"/><path d="M-27 -30L15 -31L10 -19L-24 -16ZM-21 -9L10 -15L11 -8L-19 -1Z" fill="'+iron+'" stroke="#ffe9a7"/><path d="M-13 -15L4 -17L1 5L14 14L-7 11Z" fill="url(#stone)" color="'+hue+'"/><path d="M-25 16L-14 20L7 17L18 11L31 21L27 27L-7 26L-21 30Z" fill="'+iron+'" stroke="#ffe8b7"/><path d="M-20 2L-6 7L-13 18L-21 13Z" fill="url(#gold)"/></g>';

 const gold='url(#gold)',silver='url(#silver)',ink='#111922',edge='#ffe6af';
 const shape=(d,fill=gold,stroke='none',weight=1)=>'<path d="'+d+'" fill="'+fill+'" stroke="'+stroke+'" stroke-width="'+weight+'" stroke-linejoin="round"/>';
 const line=(d,c=gold,w=2)=>shape(d,'none',c,w);
 const orb=(x,y,r,f,s='none',w=1)=>'<circle cx="'+x+'" cy="'+y+'" r="'+r+'" fill="'+f+'" stroke="'+s+'" stroke-width="'+w+'"/>';
 const jewel=(x,y,z=1)=>'<g transform="translate('+x+' '+y+') scale('+z+')">'+shape('M-9 -1L0 -12L9 -1L0 12Z',hue,gold,2)+shape('M-7 -1L0 -10L0 -2Z','#fffbe7')+shape('M0 10L0 -2H8Z',dark)+'</g>';
 const halo='<g color="'+hue+'">'+orb(0,0,26,dark,gold,2)+orb(0,0,21,'url(#stone)',hue)+'</g>';
 if(o.s===4)art=shape('M-25 16L-25 -7Q-20 -32 3 -30Q25 -26 26 -6L22 24L3 32L-9 13Z',iron,edge)+shape('M-26 -5L-9 -11L11 -6L25 -13L24 0L10 6L-23 4Z',ink,gold,2)+shape('M-14 3L-2 10L21 2L19 23L3 31L-8 22Z',dark,gold)+line('M-4 12L-1 23M4 13L6 25M11 11L13 21',silver,2)+shape('M-4 -28L2 -35L11 -27L8 -10L3 0L0 -12Z',gold)+line('M-4 -4L13 -1L19 -5',hue,2)+jewel(3,-18,.54);
 if(o.s===5)art='<g transform="rotate(-16)">'+shape('M-32 -11Q-19 -28 0 -25Q34 -24 32 -9V13Q4 35 -32 13Z',dark,edge)+shape('M-30 -9Q0 -30 30 -9Q0 5 -30 -9Z',ink,gold,3)+line('M-31 -5Q0 10 31 -5M-31 10Q0 31 31 10',gold,3)+shape('M-14 -7H13L15 10L0 24L-14 13Z',iron,gold,2)+jewel(0,7,.96)+orb(22,4,2,edge)+orb(-22,4,2,edge)+'</g>';
 if(o.s===6)art=shape('M-13 -29L-26 -19L-16 -7Q-17 16 -34 26L-6 23L11 32L20 26L32 29Q23 3 19 -15L8 -30Z',dark,gold,2)+shape('M-8 -25L-5 -2L-18 17L-6 15L5 23L10 -8L24 20L19 -10L7 -25Z',hue)+shape('M-22 -19L-12 -33L10 -32L20 -19Q7 1 -22 -19Z',iron,edge)+shape('M-16 -25Q-5 -12 13 -25Q-3 -31 -16 -25Z',ink)+jewel(0,-13,.7)+line('M-30 21L-10 19L10 29L20 22L29 25',gold,2);
 if(o.s===7)art=line('M-26 -29Q-17 2 0 3Q19 2 26 -29',gold,4)+line('M-18 -29Q-8 -2 0 -1Q13 -6 20 -29',silver,1.5)+orb(0,-1,6,dark,edge,2)+shape('M0 -4L20 11L0 34L-19 12Z',iron,gold,2)+jewel(0,13,1.45)+orb(-20,-14,4,hue,gold,2)+orb(21,-14,4,hue,gold,2);
 if(o.s===8)art=shape('M0 -33L28 -20L23 10Q16 27 0 34Q-20 23 -24 10L-29 -20Z',iron,edge)+shape('M0 -27L22 -17L18 9L0 27L-18 9L-22 -17Z',dark,gold,3)+shape('M-18 -12L-4 -7L0 -23L5 -7L18 -12L4 5L0 23L-6 5Z',gold)+jewel(0,-2,.94);
 if(o.s===9)art='<g transform="rotate(33)">'+shape('M-22 -23L0 -32L21 -23L13 24L0 33L-13 25Z',dark,gold,2)+shape('M-19 -15L0 -22L19 -15L16 -7L0 -14L-16 -7ZM-14 13L0 8L15 14L12 24L0 29L-13 24Z',iron,edge)+shape('M-6 -19L0 -27L6 -19L4 17L0 22L-4 17Z',gold)+jewel(0,0)+'</g>';
 if(o.s===10)art=shape('M-32 19L-24 -15Q-10 -29 17 -18L31 -9L32 7L17 4L11 20L-6 31Z',dark,gold,2)+shape('M-33 10L-30 -12Q-21 -31 4 -26L32 -11L21 -3L1 -8L-11 13Z',iron,edge)+shape('M-27 4L-20 -14L-5 -19L10 -17L-5 -9L-14 6Z',dark)+line('M-31 13L-7 21L15 7M-22 21L-5 28L9 22',gold,3)+jewel(-13,-7,.88);
 if(o.s===11)art=shape('M-3 -10L-32 -23L-26 -5L-15 4L-27 4L-14 16L-4 9L0 33L6 10L15 15L29 4L15 4L27 -6L33 -24L5 -11L0 -29Z',gold,edge)+shape('M-28 -17L-5 -5L-10 1L-20 -4ZM29 -18L8 -6L11 0L22 -4Z',dark)+orb(0,0,14,iron,edge)+jewel(0,0);
 if(o.s===12)art='<g transform="rotate(-27)">'+orb(0,7,21,'none',gold,8)+orb(0,7,17,'none',edge,1)+shape('M-23 -7L-17 -23L0 -33L16 -23L21 -6L11 0L0 -6L-14 1Z',iron,edge)+jewel(0,-16,1.44)+orb(-15,-11,3,hue,gold)+orb(15,-11,3,hue,gold)+'</g>';
 if(o.s===14)art=shape('M-17 10L-22 33L-12 28L-4 35L1 11L12 33L18 23L29 27L17 0Z',dark,gold,2)+'<g transform="translate(0 -7) scale(.93)">'+halo+shape('M0 -19L6 -8L17 -6L10 4L13 15L0 10L-12 15L-9 3L-18 -5L-5 -8Z',dark,gold,2)+jewel(0,0,.7)+'</g>';
 if(o.s===15)art=shape('M-24 -14L0 -34L22 -14L19 24L0 33L-22 25Z',iron,gold,2)+shape('M-14 -13L0 -25L13 -11V18L0 26L-14 18Z',dark,edge)+shape('M-26 -16L-20 16L-7 23L-19 22L-28 15ZM26 -17L25 16L18 22L7 22L19 15Z',gold)+jewel(0,-1,1.44)+line('M-21 -6L-12 -10M-22 11L-12 16M14 -10L21 -7M13 16L20 11',gold,4);
 const glint=o.r>1?'<use href="#ray" transform="translate(-21 -22) scale(.6)" fill="#fff7c0"/>' :'';
 return '<svg class="icon" viewBox="-38 -38 76 76" aria-hidden="true">'+art+glint+'</svg>';
}
