"""Exercise an isolated copy of the offline prototype with local Chrome or Edge."""
from pathlib import Path
from tempfile import TemporaryDirectory
from shutil import copytree
from subprocess import run
from xml.etree import ElementTree
import os

ROOT = Path(__file__).resolve().parent
BROWSER = next(p for p in [
    Path(os.environ["ProgramFiles"]) / "Google/Chrome/Application/chrome.exe",
    Path(os.environ["ProgramFiles(x86)"]) / "Microsoft/Edge/Application/msedge.exe"
] if p.exists())
TESTS = """
window.onload=()=>{
  function check(ok,msg){if(!ok)throw Error(msg)}
  const click=k=>view.querySelector('[data-action="'+k+'"]').click();
  const key=k=>document.activeElement.dispatchEvent(new KeyboardEvent('keydown',{key:k,bubbles:true}));
  try{
    check([...document.images].every(i=>i.naturalWidth>0),'wallpaper');
    for(const width of [320,384,448,512]){
      $('size').value=width;$('size').onchange();
      for(const name of ['Home',...apps]){
        openPage(name,true);
        check(view.scrollWidth<=view.clientWidth+1,name+' width '+width);
        check(controls().length>0,name);
        if(name==='Home')check(view.scrollHeight<=view.clientHeight+1,'home height');
      }
    }
    openPage('Home');key('Enter');check(current().page==='Music','launch');
    key('ArrowRight');key('Enter');check(playing,'play');
    click('transport:2');check(track===1,'skip');
    click('volume:-1');check(volume===55,'volume');
    key('Escape');check(document.activeElement.dataset.action==='open:Music','focus');
    command('NextControl');check(focusId(document.activeElement)==='open:Messages','first grid cell');
    key('ArrowUp');check(focusId(document.activeElement)==='music-widget','grid to music');
    key('ArrowDown');check(focusId(document.activeElement)==='open:Messages','remember left column');
    key('ArrowDown');key('Enter');check(current().page==='Music','grid music');
    key('Escape');check(focusId(document.activeElement)==='open:Music','restore icon instead of widget');
    key('ArrowDown');key('ArrowUp');check(focusId(document.activeElement)==='open:Music','all apps return');
    command('PreviousControl');check(focusId(document.activeElement)==='open:Phone','previous control');
    key('ArrowUp');key('ArrowDown');check(focusId(document.activeElement)==='open:Phone','remember right column');
    click('open:Home Panel');click('light:0');click('level:1');click('color');
    check(!rooms[0].lights[0]&&rooms[0].level===75&&rooms[0].color===1,'room');
    click('room');check(room===1,'next room');
    back();click('open:Apps');$('query').value='none';$('query').oninput();
    check(!$('empty').hidden,'empty state');
    $('query').value='sto';$('query').oninput();key('Enter');key('Enter');
    check(current().page==='Store','search');click('open:Gallery');click('save');
    check(saved.has('Gallery'),'wishlist');back();back();
    check($('query').value==='sto','restore');
    openPage('Settings');click('theme:2');check(look===2,'theme');
    const before=reduced;click('motion');check(before!==reduced,'motion');
    openPage('Home');key(']');check(current().page==='Music','shortcut');
    $('recent').click();check(current().page==='Recent'&&controls()[0].textContent==='Music','recents');
    openPage('Apps',true);click('filter:1');
    check(view.querySelectorAll('.grid button:not([hidden])').length===1,'category');
    power();power();
    const pad={mapping:'standard',axes:[0,0],buttons:[]};
    Object.defineProperty(navigator,'getGamepads',{value:()=>[pad]});
    document.hasFocus=()=>true;
    pad.buttons[0]={pressed:true};poll(0);poll(100);
    check(current().page==='Music'&&playing,'pad select');
    pad.buttons=[];pad.axes=[1,0];poll(110);
    check(document.activeElement.dataset.action==='transport:1','stick right');
    pad.buttons[1]={pressed:true};poll(120);check(current().page==='Home','pad back');
    for(const app of builtins){
      click('open:'+app);
      check(phone.owner===app&&controls().length===1,'native '+app);
      key(']');key('r');check(phone.owner===app,'exclusive input');
      key('Escape');
      check(phone.owner==='Neon'&&current().page==='Home'&&
        document.activeElement.dataset.action==='open:'+app,'native focus');
    }
    click('open:Apps');click('filter:3');
    check(view.querySelectorAll('.grid button:not([hidden])').length===4,'GTA filter');
    click('open:Camera');const camera=phone.native.token;
    $('call').click();const call=phone.interruptions[0].token;
    $('mission').click();finish(call);finish(camera);
    check(phone.owner==='Mission','out of order exits');
    key('Escape');check(phone.owner==='Neon'&&current().page==='Home','mission exit');
    click('open:Music');click('volume:1');$('call').click();
    check(phone.owner==='Incoming call','call priority');key('Escape');
    check(current().page==='Music'&&document.activeElement.dataset.action==='volume:1','resume');
    $('renderer').click();check(phone.owner==='Original phone','fallback');
    power();power();check(phone.owner==='Original phone','offline open');
    $('renderer').click();check(phone.owner==='Neon'&&current().page==='Home','recovery');
    for(let i=0;i<100;i++){
      click('open:Messages');const token=phone.native.token;
      power();finish(token);check(phone.owner==='Closed','late exit');
      key('Enter');check(phone.owner==='Neon'&&current().page==='Home','direct open');
      click('open:Contacts');finish(token);check(phone.owner==='Contacts','stale token');
      key('Escape');
    }
    document.title='PASS';
  }catch(e){document.title='FAIL '+e.message}
};
"""
for path in (ROOT / "concepts").glob("*.svg"):
    svg = ElementTree.parse(path).getroot()
    assert svg.get("viewBox") == "0 0 384 768"
    for node in svg.iter():
        assert node.tag.split("}")[-1] not in {"script", "foreignObject", "animate", "text"}
        for attr, value in node.attrib.items():
            assert not attr.startswith("on")
            if attr.endswith("href"):
                assert value.startswith("#")

with TemporaryDirectory() as tmp:
    folder = Path(tmp)
    copytree(ROOT / "concepts", folder / "concepts")
    app = copytree(ROOT / "prototype", folder / "prototype")
    with (app / "app.js").open("a", encoding="utf-8") as file:
        file.write(TESTS)
    result = run([str(BROWSER), "--headless", "--disable-gpu", "--no-first-run",
                  "--user-data-dir=" + str(folder / "profile"), "--window-size=1200,1050",
                  "--dump-dom", (app / "index.html").as_uri()],
                 capture_output=True, timeout=40)
    html = result.stdout.decode("utf-8")
    assert "<title>PASS</title>" in html, (html[:600], result.stderr[-500:])
    print("Offline browser checks passed")
