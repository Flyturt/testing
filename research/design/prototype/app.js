'use strict';
const $ = id => document.getElementById(id);
const view = $('view');
const phone = new PhoneSession();
const builtins = ['Messages','Contacts','Camera','Phone'];
const looks = [
  ['Ocean Drive','ocean','#ff77ac','#54f6ff'],
  ['Vice Nights','vice','#bc95ff','#68efff'],
  ['Sunset Boulevard','sunset','#ff9965','#ffdf94']
];
const paths = {
  Messages:'M3 4h18v13H9l-6 4z M7 9h10M7 12h6',
  Contacts:'M5 21a7 6 0 0 1 14 0 M16 7a4 4 0 1 1-8 0 4 4 0 0 1 8 0',
  Camera:'M2 7h5l2-3h6l2 3h5v13H2z M16 13a4 4 0 1 1-8 0 4 4 0 0 1 8 0',
  Phone:'M4 3h5l1 5-3 2q2 5 7 7l2-3 5 1v5C12 23 1 12 4 3Z',
  Music:'M9 17V5l11-2v12 M9 17a3 3 0 1 1-3-3h3 M20 15a3 3 0 1 1-3-3h3',
  'Home Panel':'M2 11l10-8 10 8M5 10v11h14V10M10 21v-7h4v7',
  Store:'M4 8h16l1 13H3z M8 10V7a4 4 0 0 1 8 0v3',
  Settings:'M3 6h6m4 0h8M3 18h10m4 0h4M9 4h4v4H9zM13 16h4v4h-4z',
  Apps:'M3 3h7v7H3zM14 3h7v7h-7zM3 14h7v7H3zM14 14h7v7h-7z',
  Play:'M6 3l14 9-14 9z', Pause:'M8 5v14M16 5v14',
  Previous:'M5 5v14M19 5L7 12l12 7z', Next:'M19 5v14M5 5l12 7-12 7z'
};
const apps = ['Music','Home Panel','Store','Settings','Apps'];
const colors = ['#fa367a','#00bdae','#9162ff','#6275bd','#fc805b','#158bee','#ab5cf3','#52617b','#15b86a'];
const tracks = [['After Midnight','Isla Nova',217],['Mirage','Rio Park',184],['Last Exit','Coastline',251]];
const library = {Gallery:'Organize local photos by album.',Weather:'See the forecast at a glance.',Radio:'Save your favorite stations.',Arcade:'Play short games on the go.'};
const art = i => typeof embeddedArtwork === 'undefined'
  ? '../concepts/'+looks[i][1]+'.svg' : embeddedArtwork[i];
const svg = key => '<svg aria-hidden="true" viewBox="0 0 24 24"><path d="'+paths[key]+'"/></svg>';
const icon = key => '<span class="icon" style="--tone:'+colors[[...apps,...builtins].indexOf(key)]+'">'+svg(key)+'</span>';
const button = (action,html,cls='row',attrs='') => '<button class="'+cls+'" data-action="'+action+'" '+attrs+'>'+html+'</button>';
const toggle = (action,label,on) => button(action,'<strong>'+label+'</strong><span class="switch"></span>','row','aria-pressed="'+on+'"');
const grid = keys => '<div class="grid">'+keys.map(k=>button('open:'+k,icon(k)+k,'')).join('')+'</div>';
const time = t => Math.floor(t/60)+':'+String(t%60).padStart(2,'0');
let look=0, track=0, playing=false, elapsed=42, volume=60, room=0, reduced=matchMedia('(prefers-reduced-motion: reduce)').matches;
const rooms = [{name:'Living room',lights:[true,false],level:70,color:0},{name:'Bedroom',lights:[false,true],level:35,color:2}];
const saved = new Set();
let recent = [];
const historyStack = [{page:'Home'}];
const current = () => historyStack.at(-1);
function theme(i){
  look=i;
  const style=document.documentElement.style;
  style.setProperty('--wall','url("'+art(i)+'")');
  style.setProperty('--accent',looks[i][2]);
  style.setProperty('--focus',looks[i][3]);
  [...$('looks').children].forEach((el,n)=>el.setAttribute('aria-pressed',n===i));
}
$('looks').innerHTML=looks.map(([name],i)=>button('theme:'+i,'<img alt="" src="'+art(i)+'">'+name,'')).join('');
$('size').onchange=()=> $('phone').style.width=$('size').value==='fit'?'':'min(94vw,'+$('size').value+'px)';
theme(0);
function musicCard(){
  return button('open:Music','<img class="art" alt="" src="'+art(track)+'"><strong>'+tracks[track][0]+'<em>'+tracks[track][1]+'</em></strong>'+svg(playing?'Pause':'Play'),'card');
}
function adjust(key,label,value){
  return '<label>'+label+'<b>'+value+'%</b></label><progress max="100" value="'+value+'"></progress><div class="transport">'+
    [-1,1].map(n=>button(key+':'+n,n<0?'−':'+','','aria-label="'+label+(n<0?' down':' up')+'"')).join('')+'</div>';
}
function content(page){
  const [title,artist,duration]=tracks[track], r=rooms[room];
  switch(page){
    case 'Home': return '<div class="clock"><b>8:09</b><span>Wednesday, December 16</span></div>'+musicCard()+grid([...builtins,...apps.slice(0,4)])+button('open:Apps','All apps ↑','cta');
    case 'Recent': return recent.length?grid(recent):'<p>No recent apps</p>'+button('open:Apps','All apps','cta');
    case 'Apps': return '<input id="query" aria-label="Search apps" placeholder="Search apps" maxlength="24"><div class="filters">'+
      ['All','Media','Utilities','GTA'].map((name,i)=>button('filter:'+i,name,'','aria-pressed="'+((current().filter||0)===i)+'"')).join('')+
      '</div>'+grid([...apps.slice(0,4),...builtins])+'<p id="empty" hidden>No matching apps</p>';
    case 'Music': return '<img class="art cover" alt="" src="'+art(track)+'"><h3>'+title+'<em>'+artist+'</em></h3><progress id="timeline" max="'+duration+'" value="'+elapsed+'"></progress><label><span id="elapsed">'+time(elapsed)+'</span>'+time(duration)+'</label><div class="transport">'+
      ['Previous',playing?'Pause':'Play','Next'].map((k,i)=>button('transport:'+i,svg(k),'','aria-label="'+k+'"')).join('')+'</div>'+adjust('volume','Volume',volume);
    case 'Home Panel': return button('room','<strong>'+r.name+'<em>Room '+(room+1)+' of 2 • 21.5 °C</em></strong> ›','hero')+
      ['Floor lamp','Reading light'].map((s,i)=>toggle('light:'+i,s,r.lights[i])).join('')+
      button('color','<span class="swatch" style="background:'+looks[r.color][2]+'"></span>Light color · '+looks[r.color][0])+
      adjust('level','Brightness',r.level);
    case 'Store': return '<small>FEATURED</small>'+button('open:Home Panel','<strong>Your home<br>in Vice City<em>Open Home Panel →</em></strong>','hero')+
      '<h3>Discover</h3>'+Object.keys(library).map((k,i)=>button('open:'+k,'<img class="art" alt="" src="'+art(i%3)+'"><strong>'+k+'<em>'+['Photography','Utilities','Audio','Games'][i]+'</em></strong>'+(saved.has(k)?'Saved':'›'))).join('');
    case 'Settings': return '<h3>Appearance</h3>'+looks.map(([name],i)=>button('theme:'+i,'<img class="art" alt="" src="'+art(i)+'"><strong>'+name+'</strong>'+(look===i?'✓':''),'row','aria-pressed="'+(look===i)+'"')).join('')+toggle('motion','Reduce motion',reduced)+'<h3>Preview</h3><p>Sample data only. Changes last until you reload.</p>';
    default: return '<img class="art cover" alt="Concept artwork" src="'+art(Object.keys(library).indexOf(page)%3)+'"><p>'+library[page]+'</p>'+button('save',saved.has(page)?'Remove from wishlist':'Save to wishlist','cta')+'<em>Concept only • Installation unavailable</em>';
  }
}
function controls(){return [...view.querySelectorAll('button:not([hidden]),input')];}
function focusId(el){return el.classList.contains('card')?'music-widget':el.dataset.action||el.id;}
function focusControl(el){
  if(!el)return;
  el.focus({preventScroll:true});
  if(el.offsetTop || el.getBoundingClientRect().height){
    const box=el.getBoundingClientRect(), parent=view.getBoundingClientRect();
    if(box.bottom>parent.bottom-5)view.scrollTop+=box.bottom-parent.bottom+6;
    if(box.top<parent.top+5)view.scrollTop+=box.top-parent.top-6;
  }
}
view.onfocusin=e=>{
  view.querySelector('.focused')?.classList.remove('focused');
  e.target.classList.add('focused');
  if(phone.owner!=='Neon')return;
  current().focus=focusId(e.target);
};
function handoff(){
  const owner=phone.owner;
  const descriptions={
    Messages:'The game displays conversations and handles replies.',
    Contacts:'The game owns the contact list and call actions.',
    Phone:'The game handles dialing and call history.',
    Camera:'The game owns the viewfinder and shutter controls.',
    'Incoming call':'The current screen is suspended while the game handles the call.',
    Mission:'Mission controls have priority over launcher input.',
    'Original phone':'The renderer is unavailable. The original phone remains in control.'
  };
  view.className='';
  if(!phone.visible)view.innerHTML=button('power','Open phone','cta');
  else {
    const active=phone.interruptions.at(-1)||phone.native;
    const label=owner==='Incoming call'?'End call':owner==='Mission'?'Finish mission':'Back';
    view.innerHTML='<small>GTA • SIMULATED HANDOFF</small><h2>'+owner+'</h2>'+
      (builtins.includes(owner)?icon(owner):'')+'<div class="card">'+descriptions[owner]+'</div>'+
      (active?button('finish:'+active.token,label,'cta'):button('power','Close phone','cta'));
  }
  focusControl(controls()[0]);
}
function power(){
  if(phone.visible)phone.close();else phone.open();
  historyStack.splice(0,historyStack.length,{page:'Home'});
  render();
}
function finish(token){
  if(phone.finish(token))render(true);
}
function interrupt(name){
  if(phone.interrupt(name))render();
}
$('power').onclick=power;
$('call').onclick=()=>interrupt('Incoming call');
$('mission').onclick=()=>interrupt('Mission');
$('renderer').onclick=()=>{
  phone.online=!phone.online;
  historyStack.splice(0,historyStack.length,{page:'Home'});
  render();
};
function render(change=false,focus=true){
  $('status').textContent='Demo • '+phone.owner;
  $('power').textContent=phone.visible?'Close phone':'Open phone';
  $('renderer').textContent=phone.online?'Stop renderer':'Start renderer';
  for(const id of ['call','mission']){
    const el=$(id);
    el.disabled=!phone.visible||phone.interruptions.some(event=>event.name===el.textContent);
  }
  $('phone').classList.toggle('external',phone.owner!=='Neon');
  $('phone').classList.toggle('closed',!phone.visible);
  if(phone.owner!=='Neon')return handoff();
  const state=current(), page=state.page;
  document.body.classList.toggle('reduce',reduced);
  view.className=page==='Home'?'launch':'';
  view.innerHTML=(page==='Home'?'':'<h2>'+(page==='Store'?'iFruit Store':page)+'</h2>')+content(page);
  if(change){view.scrollTop=0;void view.offsetWidth;view.classList.add('enter');}
  if(page==='Apps'){
    const q=$('query');
    q.oninput=()=>{
      state.query=q.value;
      for(const b of view.querySelectorAll('.grid button')){
        const category=builtins.includes(b.textContent)?3:b.textContent==='Music'?1:2;
        b.hidden=!!(state.filter && state.filter!==category)||!b.textContent.toLowerCase().includes(q.value.toLowerCase().trim());
      }
      $('empty').hidden=!!view.querySelector('.grid button:not([hidden])');
    };
    q.value=state.query||''; q.oninput();
  }
  if(focus)focusControl(controls().find(el=>focusId(el)===state.focus)||controls()[0]);
}
function openPage(page,replace=false){
  if(phone.owner!=='Neon')return;
  if(apps.slice(0,4).includes(page)||builtins.includes(page))recent=[page,...recent.filter(k=>k!==page)];
  if(builtins.includes(page)){
    historyStack.splice(1);
    current().focus='open:'+page;
    phone.launch(page);
    return render();
  }
  if(page==='Home'||replace)historyStack.splice(1);
  if(current().page!==page)historyStack.push({page});
  render(true);
}
function back(){
  if(!phone.visible)return;
  const active=phone.interruptions.at(-1)||phone.native;
  if(active)return finish(active.token);
  if(historyStack.length===1)return power();
  historyStack.pop();render(true);
}
$('back').onclick=back;
$('home').onclick=()=>openPage('Home');
$('recent').onclick=()=>openPage('Recent',true);
function changeTrack(delta){track=(track+delta+tracks.length)%tracks.length;elapsed=0;}
document.addEventListener('click',e=>{
  const b=e.target.closest('[data-action]'); if(!b)return;
  const [key,arg]=b.dataset.action.split(':'), n=Number(arg), r=rooms[room];
  if(key==='power')return power();
  if(key==='finish')return finish(n);
  if(phone.owner!=='Neon'&&key!=='theme')return;
  if(view.contains(b))current().focus=focusId(b);
  const clamp=x=>Math.min(100,Math.max(0,x));
  switch(key){
    case 'open':return openPage(arg);
    case 'theme':theme(n);break;
    case 'filter':current().filter=n;break;
    case 'motion':reduced=!reduced;break;
    case 'transport':if(n===1)playing=!playing;else changeTrack(n-1);break;
    case 'volume':volume=clamp(volume+n*5);break;
    case 'room':room=1-room;break;
    case 'light':r.lights[n]=!r.lights[n];break;
    case 'color':r.color=(r.color+1)%3;break;
    case 'level':r.level=clamp(r.level+n*5);break;
    case 'save':if(saved.has(current().page))saved.delete(current().page);else saved.add(current().page);break;
  }
  render(false,view.contains(b));
});
setInterval(()=>{
  if(!playing||document.hidden||phone.owner!=='Neon')return;
  if(++elapsed>=tracks[track][2]){
    changeTrack(1);
    if(['Home','Music'].includes(current().page))render();
  }
  if($('elapsed')){$('elapsed').textContent=time(elapsed);$('timeline').value=elapsed;}
},1000);
function command(key){
  const list=controls(), el=document.activeElement;
  if(key==='Escape')return back();
  if(phone.owner!=='Neon'){
    if(key==='Enter')list[0]?.click();
    return;
  }
  if(key==='['||key===']'){
    const pages=['Home',...apps], pos=Math.max(0,pages.indexOf(current().page));
    return openPage(pages[(pos+(key==='['?-1:1)+pages.length)%pages.length],true);
  }
  if(!list.includes(el))return focusControl(list[0]);
  if(key==='PreviousControl'||key==='NextControl'){
    const step=key==='PreviousControl'?-1:1;
    return focusControl(list[list.indexOf(el)+step]);
  }
  if(key==='Enter')return el.tagName==='INPUT'?focusControl(view.querySelector('.grid button:not([hidden])')):el.click();
  if(!['ArrowUp','ArrowDown','ArrowLeft','ArrowRight'].includes(key))return;
  const vertical=key==='ArrowUp'||key==='ArrowDown';
  const forward=key==='ArrowDown'||key==='ArrowRight';
  const a=el.getBoundingClientRect();
  const x=(a.left+a.right)/2, y=(a.top+a.bottom)/2;
  const wide=a.width>view.clientWidth*.68;
  const anchor=wide?(current().column??x):x;
  let best, next;
  for(const candidate of list){
    const b=candidate.getBoundingClientRect();
    if(!b.width||!b.height)continue;
    const dx=(b.left+b.right)/2-x, dy=(b.top+b.bottom)/2-y;
    if((forward?1:-1)*(vertical?dy:dx)<.5)continue;
    if(!vertical&&Math.min(a.bottom,b.bottom)-Math.max(a.top,b.top)<.5)continue;
    const gap=vertical?(forward?b.top-a.bottom:a.top-b.bottom)
                      :(forward?b.left-a.right:a.left-b.right);
    const side=vertical?Math.max(0,b.left-anchor,anchor-b.right):Math.abs(dy);
    const score=[Math.max(0,gap),side,Math.hypot(dx,dy)];
    if(!best||score[0]<best[0]||(score[0]===best[0]&&
       (side<best[1]||(side===best[1]&&score[2]<best[2])))){
      best=score;next=candidate;
    }
  }
  if(vertical&&next)current().column=anchor;
  focusControl(next);
}
document.onkeydown=e=>{
  if(e.target.closest('aside,footer')&&['Enter',' '].includes(e.key))return;
  if(e.target.tagName==='SELECT'&&e.key.startsWith('Arrow'))return;
  if(e.target.tagName==='INPUT'&&!['ArrowDown','ArrowUp','Enter','Escape'].includes(e.key))return;
  if(e.key.toLowerCase()==='r'&&!e.ctrlKey&&!e.metaKey&&!e.altKey&&!e.repeat)return openPage('Recent',true);
  if(['ArrowLeft','ArrowRight','ArrowUp','ArrowDown','Enter','Escape','[',']'].includes(e.key)){
    e.preventDefault();if(!e.repeat||e.key.startsWith('Arrow'))command(e.key);
  }
};
let held='', repeatAt=0;
function poll(t){
  let pad;
  try {
    pad=Array.from(navigator.getGamepads?.()||[]).find(p=>p?.mapping==='standard');
  } catch(error) {
    if(error.name==='SecurityError')return;
    throw error;
  }
  const press=i=>pad?.buttons[i]?.pressed;
  const [x,y]=pad?.axes||[0,0];
  const key=press(1)?'Escape':press(0)?'Enter':press(3)?'Recent':press(4)?'[':press(5)?']':
    press(12)||y<-.55?'ArrowUp':press(13)||y>.55?'ArrowDown':
    press(14)||x<-.55?'ArrowLeft':press(15)||x>.55?'ArrowRight':'';
  if(key&&document.hasFocus()&&(key!==held||(key.startsWith('Arrow')&&t>repeatAt))){
    if(key==='Recent')openPage('Recent',true);else command(key);
    repeatAt=t+(key===held?145:400);
  }
  held=key;
  requestAnimationFrame(poll);
}
render();
if (typeof embeddedArtwork === 'undefined') requestAnimationFrame(poll);
