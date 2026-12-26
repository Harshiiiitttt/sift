const $=s=>document.querySelector(s),all=s=>[...document.querySelectorAll(s)]
const root=document.documentElement
const viewport=$('#viewport-size')
let sceneHeight=0
const topOf=el=>el.getBoundingClientRect().top+scrollY
// Measuring reads the whole page first and writes afterwards, and only what has changed, so
// the browser lays the page out once instead of after every value.
const pending=[],written=new WeakMap()
function setLater(el,name,value){
 let known=written.get(el)
 if(!known)written.set(el,known={})
 value=String(value)
 if(known[name]===value)return
 known[name]=value
 pending.push(()=>el.style.setProperty(name,value))
}
// The same memory for values that follow the scroll: a repeated one never dirties the page.
function setNow(el,name,value){
 let known=written.get(el)
 if(!known)written.set(el,known={})
 if(known[name]===value)return
 known[name]=value
 el.style.setProperty(name,value)
}
function writeAll(){
 for(const write of pending)write()
 pending.length=0
}
const reduced=matchMedia('(prefers-reduced-motion: reduce)')
const compact=matchMedia('(max-width:1240px)')
const finePointer=matchMedia('(hover:hover) and (pointer:fine)')
const clamp=t=>Math.max(0,Math.min(1,t)),smooth=t=>clamp(t)**2*(3-2*clamp(t))
function animate(el,frames,duration){
 if(reduced.matches)return
 return el.animate(frames,{duration,easing:'cubic-bezier(.2,.75,.22,1)',fill:'backwards'})
}

function print(id){
 const el=document.createElement('div')
 el.className='pic'
 el.style.setProperty('--c',id%3)
 el.style.setProperty('--r',Math.floor(id/3))
 return el
}

function roll(el,value){
 const next=String(value),was=el.dataset.value
 if(was===next)return
 el.dataset.value=next
 if(was===undefined){
   el.classList.add('roll')
   el.innerHTML='<span class="sr"></span><span aria-hidden="true"></span>'
 }
 const [spoken,face]=el.children,up=+next>+was
 spoken.textContent=next
 face.style.display='inline-flex'
 while(face.children.length>next.length)face.firstChild.remove()
 while(face.children.length<next.length)face.prepend(document.createElement('i'))
 ;[...face.children].forEach((cell,i)=>{
   const digit=next[i],old=cell.lastChild?.textContent
   if(old===digit)return
   const fresh=document.createElement('b')
   fresh.textContent=digit
   if(was===undefined||reduced.matches){cell.replaceChildren(fresh);return}
   const gone=document.createElement('b')
   gone.textContent=old||'\u2007'
   cell.replaceChildren(gone,fresh)
   const timing={duration:240,easing:'cubic-bezier(.22,1,.36,1)'},away=up?-100:100
   gone.animate([{transform:'none'},{transform:'translateY('+away+'%)'}],{...timing,fill:'forwards'}).onfinish=()=>gone.remove()
   fresh.animate([{transform:'translateY('+-away+'%)'},{transform:'none'}],timing)
 })
}

/* ---------- Download ---------- */
// No public download yet, so the buttons say so. As links they keep their address and
// the icon turns into a tick once the browser has been sent off; it never claims more.
all('.get').forEach(control=>{
 const label=control.querySelector('span'),name=label.textContent
 let timer
 control.addEventListener('click',()=>{
   clearTimeout(timer)
   if(control.tagName==='A'){
     control.classList.remove('sent')
     void control.offsetWidth
     control.classList.add('sent')
     timer=setTimeout(()=>control.classList.remove('sent'),1950)
     return
   }
   label.setAttribute('role','status')
   label.textContent=control.dataset.label
   timer=setTimeout(()=>{label.textContent=name},1800)
 })
})

/* ---------- Counting presses ---------- */
// Adds one to today's count for that button. Nothing about the visitor is sent, no cookie
// is set, and a browser that asks not to be tracked is left out.
{
 const to=$('meta[name=sift-telemetry]')?.content
 const places=[['footer','footer'],['header','header']]
 if(to&&!navigator.globalPrivacyControl&&navigator.doNotTrack!=='1')all('.get').forEach(control=>{
  const placement=places.find(([tag])=>control.closest(tag))?.[1]||'hero'
  control.addEventListener('click',()=>{
    try{navigator.sendBeacon(to+'/v1/click',JSON.stringify({placement}))}catch{}
  })
 })
}

/* ---------- Theme ---------- */
const favicon=$('link[rel=icon]')
function syncTheme(){
 const light=root.classList.contains('light'),half="<path clip-path='url(#c)' d='M84 19.5H31.5a15.25 15.25 0 0 0 0 30.5H68.5a15.25 15.25 0 0 1 0 30.5H16'/>"
 favicon.href='data:image/svg+xml,'+encodeURIComponent("<svg xmlns='http://www.w3.org/2000/svg' viewBox='-16 -16 132 132'><rect x='-16' y='-16' width='132' height='132' rx='30' fill='"+(light?'#f7f8f4':'#101010')+"'/><clipPath id='c'><path d='M-20-20H120V34.5H29.55L61.05 66H-20Z'/></clipPath><g fill='none' stroke-width='24' stroke-linecap='round' stroke='"+(light?'#426b2f':'#c5f4a5')+"'>"+half+"<g transform='rotate(180 50 50)'>"+half+'</g></g></svg>')
 $('#theme use').setAttribute('href',light?'#moon':'#sun')
 $('#theme').setAttribute('aria-label','Switch to '+(light?'dark':'light')+' theme')
}
function toggleTheme(){
 const light=root.classList.toggle('light')
 try{localStorage.setItem('sift-theme',light?'light':'dark')}catch{}
 syncTheme()
}
$('#theme').onclick=()=>{
 if(!document.startViewTransition||reduced.matches)return toggleTheme()
 const rect=$('#theme').getBoundingClientRect()
 root.style.setProperty('--origin',(rect.left+rect.width/2)+'px '+(rect.top+rect.height/2)+'px')
 const change=document.startViewTransition(toggleTheme)
 // Pressing again skips the reveal that is still running, which is fine.
 change.ready.catch(()=>{})
 change.finished.catch(()=>{})
}
syncTheme()
// Follows the system until a theme has been chosen here.
matchMedia('(prefers-color-scheme:light)').addEventListener('change',e=>{
 let chosen
 try{chosen=localStorage.getItem('sift-theme')}catch{}
 if(chosen)return
 root.classList.toggle('light',e.matches)
 syncTheme()
})

/* ---------- Navigation ---------- */
const ending=$('.ending'),reel=$('.reel'),fan=$('.fan')
const header=$('header'),navigation=$('#nav'),menuButton=$('#menu'),footer=$('footer'),main=$('main')
const links=all('#nav a'),sections=links.map(link=>$(link.hash))
const brackets=all('.bracket')
let current,hovered,focused,placed,target=null,release

// Resting places are cached: x of each label, and how far it lies from the logo.
const brand=$('header .brand'),cardsOut=all('.nav-item').map(el=>({el,side:el.closest('.l')?-1:1,p:0,x:0,dx:0,dy:0}))
let headerHeight=72,navOpen=false,sheet=0,navFrame=0,sheetMove=null
function place(instant=false){
 const link=focused||hovered||current
 if(!navOpen||compact.matches||!link||(link===placed&&!instant))return
 const from=placed
 placed=link
 const {x,width}=cardsOut.find(card=>card.el===link),ends=[x,x+width-7]
 const forward=from&&x>cardsOut.find(card=>card.el===from).x
 const origins=from&&!instant&&!reduced.matches&&navigation.classList.contains('placed')
   ?brackets.map(el=>getComputedStyle(el).transform):null
 brackets.forEach((el,i)=>{
   el.getAnimations().forEach(a=>a instanceof CSSTransition||a.cancel())
   el.style.transform='translateX('+ends[i]+'px)'
   if(!origins)return
   // The leading corner arrives first and the trailing one closes around the label.
   el.animate([{transform:origins[i]},{transform:el.style.transform}],
    {duration:(i===1)===forward?230:360,easing:'cubic-bezier(.2,.75,.22,1)'})
 })
}
function select(link){
 if(link===current)return
 current?.removeAttribute('aria-current')
 current=link
 current.setAttribute('aria-current','location')
 place()
}
function letGo(){
 clearTimeout(release)
 if(!target)return
 target=null
 schedule()
}
// While a link is travelling to its section, only that link is selected.
function aim(link){
 target=link
 hovered=focused=null
 select(link)
 place()
 clearTimeout(release)
 release=setTimeout(letGo,250)
}
links.forEach((link,index)=>{
 link.style.setProperty('--order',index)
 link.onpointerenter=e=>{if(e.pointerType==='mouse'){hovered=link;place()}}
 link.onfocus=()=>{focused=link.matches(':focus-visible')?link:null;place()}
 link.onblur=()=>{focused=null;place()}
})
navigation.onpointerleave=()=>{hovered=null;place()}
// Section links scroll without writing to the address, so opening Sift again starts at the hero.
// Each one still leaves a history entry holding its own scroll position for Back and Forward.
const remember=()=>history.replaceState({...history.state,y:Math.round(scrollY)},'')
addEventListener('scrollend',remember)
addEventListener('pagehide',remember)
function recall(){
 const state=history.state
 if(state?.y!==undefined)scrollTo({top:state.y,behavior:'instant'})
 else if(state?.to&&state.to!=='#top')$(state.to).scrollIntoView({behavior:'instant'})
}
addEventListener('popstate',()=>{letGo();recall()})
function travelTo(hash){
 const link=links.find(l=>l.hash===hash)
 if(link)aim(link)
 remember()
 history.pushState({to:hash},'')
 if(hash==='#top')scrollTo({top:0})
 else $(hash).scrollIntoView()
}
document.addEventListener('click',e=>{
 const anchor=e.target.closest('a[href^="#"]')
 if(!anchor||e.defaultPrevented||e.ctrlKey||e.metaKey||e.shiftKey||e.altKey)return
 e.preventDefault()
 menu(false)
 travelTo(anchor.hash)
 const destination=$(anchor.hash)
 destination.tabIndex=-1
 destination.focus({preventScroll:true})
})
for(const type of ['wheel','touchstart'])addEventListener(type,letGo,{passive:true})
addEventListener('scrollend',letGo)

// Back to top takes the same short time from anywhere and yields to any input.
let returning=0
const stay=()=>{cancelAnimationFrame(returning);returning=0}
for(const type of ['wheel','touchstart','pointerdown','keydown'])addEventListener(type,stay,{passive:true})
$('.foot-row .up').onclick=e=>{
 e.preventDefault()
 stay()
 main.tabIndex=-1
 main.focus({preventScroll:true})
 const from=scrollY,start=performance.now()
 if(reduced.matches)return scrollTo({top:0,behavior:'instant'})
 returning=requestAnimationFrame(function step(now){
   const p=clamp((now-start)/1100)
   scrollTo({top:from*(1-(p<.5?4*p**3:1-(2-2*p)**3/2)),behavior:'instant'})
   returning=p<1?requestAnimationFrame(step):0
 })
}

// The menu deals its labels like prints from behind the logo and gathers them back.
// Every label carries one number, p: 0 behind the logo, 1 in its place. A change of mind
// starts from wherever each p is, so nothing ever jumps back before it turns around.
const DEAL={travel:640,release:48,pull:420,gather:36,tilt:4,arc:6,small:.91,over:3.5}
const throwOut=t=>1-(1-t**1.15)**4
function layoutNav(){
 setLater(navigation,'--logo',brand.offsetWidth+'px')
 setLater(navigation,'--tools',$('.tools').offsetWidth+'px')
 writeAll()
 const middle=navigation.offsetWidth/2
 cardsOut.forEach(card=>{
   const half=card.el.parentElement,inside=compact.matches?0:half.offsetLeft
   card.x=inside+card.el.offsetLeft
   card.width=card.el.offsetWidth
   card.dx=middle-(card.x+card.width/2)
   card.dy=compact.matches?-(card.el.offsetTop+card.el.offsetHeight/2+headerHeight/2):0
   card.reach=Math.max(60,Math.hypot(card.dx,card.dy))
 })
 drawNav()
}
function drawNav(){
 cardsOut.forEach(({el,side,p,dx,dy})=>{
   const away=1-p
   el.style.opacity=clamp(p/.3)
   el.style.transform=p===1?'none':'translate3d('+dx*away+'px,'+(dy*away-(compact.matches?0:Math.sin(Math.PI*clamp(p))*DEAL.arc))+'px,0) rotate('+side*DEAL.tilt*away+'deg) scale('+(DEAL.small+(1-DEAL.small)*Math.min(p,1))+')'
 })
 navigation.style.setProperty('--q',sheet)
}
function runNav(now){
 let moving=false
 for(const card of cardsOut){
   if(!card.move)continue
   const {from,to,start,time}=card.move,u=clamp((now-start)/time)
   if(to){
     const past=u>.42?Math.sin(Math.PI*(u-.42)/.58)*DEAL.over/card.reach:0
     card.p=from+(1-from)*throwOut(u)+past*(1-from)
   }else card.p=from*(1-u*u)
   if(u<1)moving=true
   else{card.p=to;card.move=null}
 }
 if(sheetMove){
   const u=clamp((now-sheetMove.start)/sheetMove.time)
   sheet=sheetMove.from+(sheetMove.to-sheetMove.from)*(1-(1-u)**4)
   if(u<1)moving=true
   else sheetMove=null
 }
 drawNav()
 navigation.classList.toggle('placed',navOpen&&cardsOut.every(card=>card.p>.985))
 navFrame=moving?requestAnimationFrame(runNav):0
 if(!moving&&!navOpen)navigation.classList.remove('live')
}
const pieces=all('header .seg').flatMap(seg=>[...seg.children])
function pinchLogo(){
 if(reduced.matches)return
 // The halves slide 3px apart along the cut, press together, then sit back in line.
 pieces.forEach((part,i)=>{
   if(part.getAnimations().length)return
   const [x,y]=[-7,-7]
   part.animate([{transform:'none'},{transform:'translate('+x+'px,'+y+'px)',offset:.36},{transform:'translate('+-x*.4+'px,'+-y*.4+'px)',offset:.68},{transform:'none'}],{duration:420,easing:'cubic-bezier(.65,0,.35,1)'})
 })
}
brand.onpointerenter=e=>{if(e.pointerType==='mouse')pinchLogo()}
brand.onfocus=()=>{if(brand.matches(':focus-visible'))pinchLogo()}
function menu(open,restoreFocus=false){
 if(open===navOpen)return
 navOpen=open
 if(!open&&(restoreFocus||navigation.contains(document.activeElement)))menuButton.focus({preventScroll:true})
 navigation.inert=!open
 header.classList.toggle('opened',open)
 menuButton.setAttribute('aria-expanded',String(open))
 menuButton.setAttribute('aria-label',open?'Close menu':'Open menu')
 hovered=focused=null
 if(open){layoutNav();place(true);navigation.classList.add('live')}
 const now=performance.now()
 cardsOut.forEach(card=>{
   const step=rank(card)
   card.move={from:card.p,to:+open,start:now+(open?DEAL.release*step+40:DEAL.gather*(depth()-step)),
    time:reduced.matches?0:open?DEAL.travel:DEAL.pull*Math.max(.4,card.p)}
   if(reduced.matches)card.move.start=now
 })
 sheetMove={from:sheet,to:+open,start:now+(open||reduced.matches?0:110),time:reduced.matches?0:open?460:340}
 if(open)pinchLogo()
 navFrame||=requestAnimationFrame(runNav)
}
// The label furthest from the logo leaves first and comes home last.
const depth=()=>compact.matches?cardsOut.length-1:3
const rank=card=>{
 const i=cardsOut.indexOf(card)
 return compact.matches?cardsOut.length-1-i:card.side<0?i:cardsOut.length-1-i
}
navigation.inert=true
menuButton.onclick=()=>menu(!navOpen)
document.addEventListener('pointerdown',e=>{
 if(navOpen&&!header.contains(e.target))menu(false)
})
document.addEventListener('focusin',e=>{
 if(navOpen&&!header.contains(e.target))menu(false)
 // Footer controls arrive last, so keyboard focus goes straight to the finished composition.
 if(!reduced.matches&&footer.contains(e.target)&&e.target.matches(':focus-visible')&&scrollY<limit-2)
   scrollTo(0,root.scrollHeight)
})
document.addEventListener('keydown',e=>{
 if(e.key!=='Escape')return
 if(navOpen)menu(false,true)
})
compact.onchange=()=>{hovered=focused=null;remeasure()}

/* ---------- App showcase ---------- */
const app=$('.app'),appStage=$('.app-stage'),appList=$('#app-list')
const tabs=all('[data-tab]'),screens=all('.screen'),proofs=all('.proofs')
let tab=-1,appPinned=false,appTop=0,appStep=1,picked=null,pickTimer
appList.setAttribute('role','tablist')
const mark=$('.tab-mark')
let markMotion,tabRects=[]
function placeMark(animated=false){
 if(!tabRects[tab])return
 const {at,size,bottom}=tabRects[tab]
 const pose=(start,length)=>compactApp?'translate('+start+'px,'+bottom+'px) scaleX('+length/size+')':'translateY('+start+'px) scaleY('+length/size+')'
 const now=animated&&!reduced.matches?new DOMMatrix(getComputedStyle(mark).transform):null
 markMotion?.cancel()
 mark.style.transform=pose(at,size)
 if(!now)return
 // The leading end sets off first; the trailing end closes up into the chosen row.
 const from=compactApp?now.e:now.f,length=size*(compactApp?now.a:now.d)
 const start=Math.min(from,at),end=Math.max(from+length,at+size)
 markMotion=mark.animate([
   {transform:pose(from,length),easing:'cubic-bezier(.65,0,.35,1)'},
   {transform:pose(start,(end-start)*.92),offset:.4,easing:'cubic-bezier(.22,1,.36,1)'},
   {transform:pose(at,size)}
 ],{duration:460})
}
let compactApp=false
// Screens before the current one rest above the frame and later ones below it, so
// CSS transitions give each change its direction and can turn around midway.
function showTab(index){
 if(index===tab)return
 tab=index
 placeMark(true)
 tabs.forEach((el,i)=>{
   el.setAttribute('aria-selected',String(i===index))
   el.tabIndex=i===index?0:-1
   screens[i].classList.toggle('on',i===index)
   screens[i].classList.toggle('past',i<index)
   proofs[i].classList.toggle('on',i===index)
 })
}
function measureApp(){
 appPinned=getComputedStyle(appStage).position==='sticky'
 compactApp=getComputedStyle(appList).display==='grid'
 const facing=compactApp?'horizontal':'vertical'
 if(appList.getAttribute('aria-orientation')!==facing)pending.push(()=>appList.setAttribute('aria-orientation',facing))
 appTop=topOf(app)-headerHeight
 appStep=(app.offsetHeight-appStage.offsetHeight)/tabs.length||1
 tabRects=tabs.map(el=>compactApp
   ?{at:el.offsetLeft,size:el.offsetWidth,bottom:el.offsetTop+el.offsetHeight-2}
   :{at:el.offsetTop+1,size:el.offsetHeight-1})
 setLater(appList,'--th',tabs[0].offsetHeight-1+'px')
 setLater(appList,'--tw',tabs[0].offsetWidth+'px')
}
const tabAt=y=>Math.max(0,Math.min(tabs.length-1,Math.floor((y-appTop)/appStep)))
function followApp(y){
 if(!appPinned||picked!==null)return
 showTab(tabAt(y))
}
function unpick(){
 clearTimeout(pickTimer)
 if(picked===null)return
 picked=null
 schedule()
}
// Choosing a feature also moves the page to that part of the sequence. While the
// stage is pinned nothing else on screen changes, so the page can go there at once.
function pick(index,focus=false){
 showTab(index)
 if(focus)tabs[index].focus({preventScroll:true})
 if(!appPinned)return
 const y=scrollY,pinned=y>=appTop&&y<=appTop+appStep*tabs.length
 if(pinned&&tabAt(y)===index)return
 picked=index
 clearTimeout(pickTimer)
 pickTimer=setTimeout(unpick,pinned?120:1200)
 scrollTo({top:appTop+appStep*(index+.5),behavior:pinned?'instant':'auto'})
}
for(const type of ['wheel','touchstart'])addEventListener(type,unpick,{passive:true})
tabs.forEach((el,i)=>{
 el.setAttribute('role','tab')
 el.setAttribute('aria-controls','screen-'+i)
 screens[i].setAttribute('role','tabpanel')
 screens[i].setAttribute('aria-labelledby','tab-'+i)
 el.onclick=()=>pick(i)
 el.onkeydown=e=>{
   const next={ArrowDown:i+1,ArrowRight:i+1,ArrowUp:i-1,ArrowLeft:i-1,Home:0,End:tabs.length-1}[e.key]
   if(next===undefined)return
   e.preventDefault()
   pick((next+tabs.length)%tabs.length,true)
 }
})
// Previews play their short sequence once the section is in view.
if('IntersectionObserver' in window){
 const seen=new IntersectionObserver(entries=>{
   if(!entries.some(e=>e.isIntersecting))return
   seen.disconnect()
   app.classList.add('seen')
 },{threshold:.35})
 seen.observe($('.device'))
}else app.classList.add('seen')

/* ---------- Screenshot graveyard ---------- */
const field=$('.field'),scraps=$('#scraps')
let sorted=false,sortedAt=0,arrivedAt=0
// Once everything is in its group a scrap can be picked up; it always goes home.
all('.scrap').forEach((el,i,list)=>{
 let from=null
 el.onpointerdown=e=>{
   if(e.pointerType!=='mouse'||e.button!==0||!sorted||reduced.matches)return
   e.preventDefault()
   from={x:e.clientX,y:e.clientY}
   el.setPointerCapture(e.pointerId)
   el.classList.remove('home')
   el.classList.add('lifted')
 }
 el.onpointermove=e=>{
   if(!from)return
   el.style.setProperty('--hx',e.clientX-from.x+'px')
   el.style.setProperty('--hy',e.clientY-from.y+'px')
 }
 el.onpointerup=el.onpointercancel=()=>{
   if(!from)return
   from=null
   el.classList.add('home')
   el.classList.remove('lifted')
   el.style.removeProperty('--hx')
   el.style.removeProperty('--hy')
 }
})

// A stack opens a little under the pointer and closes behind it.
let fanned=''
function fanStack(kind){
 if(kind===fanned)return
 fanned=kind
 all('.scrap').forEach(el=>el.classList.toggle('fanned',el.dataset.kind===kind))
}
field.addEventListener('pointermove',e=>{
 if(e.pointerType==='mouse'&&!reduced.matches)fanStack(sorted?e.target.closest('.scrap')?.dataset.kind||'':'')
},{passive:true})
field.addEventListener('pointerleave',()=>fanStack(''))

/* ---------- A week ---------- */
const habit=$('#habit'),dayButtons=all('.day'),paces=all('[data-goal]'),daySheet=$('.day-sheet')
const week=[['Monday',[8,5,0]],['Tuesday',[1,4,8]],['Wednesday',[3,2,1]],['Thursday',[7,0,4]],['Friday',[6,3,5]],['Saturday',[2,1,6]],['Sunday',[4,8,3]]]
const FULL=[1,1,1,1,.55,0,0]
let goal=20,openDay=-1,chosen=false,habitFrom=0,habitTo=1,filled=[],habitProgress=-1
const dayPrints=all('.day-prints .pic')
const note=$('#day-note'),noteText=note.querySelector('span')
function fullDay(){
 const liked=Math.round(goal*.1),later=Math.round(goal*.2)
 return goal+' photos: '+(goal-liked-later)+' kept, '+liked+(liked===1?' favourite, ':' favourites, ')+later+' to review'
}
function describe(){
 const target=Math.round(goal*FULL[openDay])
 const text=!target?goal+' photos to go':FULL[openDay]<1?target+' of '+goal+' photos so far':note.dataset.full
 if(noteText.textContent!==text)noteText.textContent=text
}
function showDay(index){
 if(index===openDay)return
 const first=openDay<0
 openDay=index
 dayButtons.forEach((el,i)=>el.setAttribute('aria-pressed',String(i===index)))
 $('#day-name').textContent=week[index][0]
 describe()
 const swap=()=>{
   dayPrints.forEach((el,i)=>{const id=week[openDay][1][i];el.style.setProperty('--c',id%3);el.style.setProperty('--r',Math.floor(id/3))})
   daySheet.classList.remove('shut')
 }
 clearTimeout(daySheet.timer)
 if(first||reduced.matches)return swap()
 // The prints close into one pile, change, and fan out again.
 daySheet.classList.add('shut')
 daySheet.timer=setTimeout(swap,190)
}
dayButtons.forEach((el,i)=>el.onclick=()=>{chosen=true;showDay(i)})
function setGoal(value,focus=false){
 goal=value
 note.dataset.full=fullDay()
 paces.forEach(el=>{
   const on=+el.dataset.goal===value
   el.setAttribute('aria-checked',String(on))
   el.tabIndex=on?0:-1
   if(on&&focus)el.focus({preventScroll:true})
 })
 roll($('#goal'),value)
 roll($('#week'),value*7)
 if(openDay>=0)describe()
}
paces.forEach((el,i)=>{
 el.onclick=()=>setGoal(+el.dataset.goal)
 el.onkeydown=e=>{
   const step={ArrowRight:1,ArrowUp:1,ArrowLeft:-1,ArrowDown:-1}[e.key]
   if(!step)return
   e.preventDefault()
   setGoal(+paces[(i+step+paces.length)%paces.length].dataset.goal,true)
 }
})
// Stacks every group under its name. Real sizes are measured, so the stacks keep their
// overlap and the whole collection fits whatever the screen.
function arrange(){
 const W=field.clientWidth,H=field.clientHeight,small=innerWidth<=820
 const floating=getComputedStyle($('.scraps-stage')).position==='sticky',said=$('.scraps-end')
 const side=small?14:(W-Math.min(W-40,$('#clean').offsetWidth))/2,across=small?2:4,down=small?2:1
 const top=floating?said.offsetTop+said.offsetHeight+(small?24:Math.max(20,H*.035)):10,bottom=H-(small?12:Math.max(18,H*.035))
 const gutter=small?14:Math.max(28,W*.03),cellW=(W-2*side-gutter*(across-1))/across,cellH=(bottom-top-(down-1)*12)/down
 all('.kind').forEach((name,g)=>{
   const cx=side+cellW/2+(g%across)*(cellW+gutter),y0=top+Math.floor(g/across)*(cellH+12)
   const cards=all('.scrap[data-kind="'+name.dataset.kind+'"]'),nameH=name.offsetHeight
   const room=cellH-nameH-(small?8:H*.03)
   // Back to front the stack steps down and swings from side to side; each card leaves about
   // two thirds of the one behind it in view, and the last one is the largest.
   const main=Math.min(cellW*(small?.62:.6),24*parseFloat(getComputedStyle(cards[0].firstElementChild).fontSize))
   const pile=cards.map((el,i)=>{const k=main*(i===cards.length-1?1.04:.92)/el.offsetWidth;return {el,k,h:el.offsetHeight*k}})
   const last=pile.length-1,tall=pile.reduce((sum,s,i)=>sum+(i===last?s.h:s.h*.66),0),fit=Math.min(1,room/(tall*1.03))
   const put=(el,x,y)=>{setLater(el,'--jx',x-W/2+'px');setLater(el,'--jy',y-H/2+'px')}
   put(name,cx,y0+nameH/2)
   let y=y0+cellH-room
   pile.forEach((s,i)=>{
     const h=s.h*fit
     put(s.el,cx+(i===last?0:i%2?1:-1)*main*fit*.15,y+h/2)
     setLater(s.el,'--jf',s.k*fit)
     setLater(s.el,'z-index',i)
     setLater(s.el,'--ox',(i%2?1:-1)*(i===last?.2:1)*Math.min(26,cellW*.07)+'px')
     setLater(s.el,'--oy',(i-last*.6)*7+'px')
     y+=h*.66
   })
 })
}
function measureScenes(){
 arrange()
 const top=topOf(scraps),span=scraps.offsetHeight-sceneHeight
 sortedAt=getComputedStyle($('.scraps-stage')).position==='sticky'?top+span*.76:-1
 const start=topOf(habit),pinned=getComputedStyle($('.habit-stage')).position==='sticky'
 habitFrom=start-sceneHeight*(pinned?.3:.6)
 habitTo=pinned?start+habit.offsetHeight-sceneHeight*1.12:habitFrom+Math.min(habit.offsetHeight,sceneHeight)*1.05
}
let arrived=false
function followScenes(y){
 const settled=sortedAt<0||y>=sortedAt
 if(settled!==sorted){
   sorted=settled
   scraps.classList.toggle('sorted',sorted)
   if(!sorted)fanStack('')
 }
 const atEnd=reduced.matches||y>=arrivedAt
 if(atEnd!==arrived){
   arrived=atEnd
   footer.classList.toggle('arrived',arrived)
 }
 const p=reduced.matches?1:clamp((y-habitFrom)/(habitTo-habitFrom))
 if(p===habitProgress)return
 habitProgress=p
 let last=0
 dayButtons.forEach((el,i)=>{
   const d=Math.round(Math.min(FULL[i],smooth((p-.05-i*.19)/.145))*200)/200
   if(d&&d>=FULL[i])last=i
   if(d===filled[i])return
   filled[i]=d
   el.style.setProperty('--d',d)
   el.classList.toggle('filling',d>0&&d<FULL[i])
   el.classList.toggle('done',d===1)
 })
 // Scrolling opens the day being filled, until a visitor picks one. Leaving resets that.
 if(p===0)chosen=false
 if(!chosen)showDay(p>=1?3:Math.min(last,4))
}
setGoal(20)

/* ---------- Scroll ---------- */
const native=root.classList.contains('native')
// Browsers without scroll timelines scrub the same keyframes. Ranges match style.css.
// Each entry turns a cached { top, height } into the scroll positions where it starts and ends.
const opening=(from,to)=>(_,vh)=>[from*vh,to*vh]
const cover=(from,to)=>(box,vh)=>{
 const start=box.top-vh,span=vh+box.height
 return [start+span*from,start+span*to]
}
const scene=(box,vh)=>[box.top-vh*.25,box.top+box.height-vh]
const contain=(from,to)=>(box,vh)=>{
 const span=box.height-vh-(box.spill||0)
 return [box.top+span*from,box.top+span*to]
}
// The three photographs that leave the film; loadFilm() places them for the screen in use.
const leaves=[5,8,7].map(id=>{
 const el=print(id)
 el.classList.add('gone')
 $('.film').children[0].append(el)
 return el
})
const tracks=[
 ['.sheet-lines,.hero-type,.prints .pic,.how-rise',null,opening(0,1.08)],
 ['.story,.card,.swing,.stamp,.edge,.say,.say h3','.ways',scene],
 ...all('.scrap').map(el=>[el,'#scraps',contain(el.dataset.o/100,el.dataset.o/100+.18)]),
 ...all('.scrap').map(el=>[el.firstElementChild,'#scraps',contain(el.dataset.a/100,el.dataset.a/100+.11)]),
 ['.kind','#scraps',contain(.62,.7)],
 ['.scraps-copy','#scraps',(box,vh)=>[box.top-vh,box.top-vh+$('.scraps-stage').offsetHeight]],
 ['.scraps-head','#scraps',contain(.26,.34)],
 ['.scraps-end span:first-child b','#scraps',contain(.76,.85)],
 ['.scraps-end span+span b','#scraps',contain(.81,.9)],
 ['.spread','#pair',cover(.12,.46)],
 ['.shot-drift','#privacy',cover(0,.6)],
 ['.reel-in','footer',(box,vh)=>[box.top-vh,box.top]],
 ['.film','footer',(box,vh)=>[box.top-vh,box.top+(box.height-vh-box.spill)*.38]],
 ['.reel,.gone,.finale h2,.fan .pic,#footer-download,.foot-nav,.foot-row','footer',contain(0,1)],
 ...all('.mini .pic').map(el=>[el,el.parentElement,cover(.1,.55)])
].map(([els,track,range])=>({els:typeof els==='string'?all(els):[els],track:typeof track==='string'?$(track):track,range}))
tracks.film=tracks.find(t=>t.els[0].matches('.film'))
const endTracks=tracks.filter(t=>t.track===footer&&(!native||t===tracks.film))
let limit=1,tops=[],frame=0
const travel=$('.travel'),ticks=$('.ticks')
// Seven spare ticks stand in for the ones closest to the marker and grow with proximity.
const nearby=Array.from({length:7},()=>ticks.appendChild(document.createElement('b')))
nearby[3].className='near'
let rulerWidth=0
function bendRuler(y){
 const x=clamp(y/limit)*rulerWidth,first=Math.round(x/12)-3
 nearby.forEach((el,i)=>{
   const at=(first+i)*12,near=Math.max(0,1-Math.abs(at-x)/42)**2
   setNow(el,'opacity',at<0||at>rulerWidth?0:(.25+.75*near).toFixed(2))
   setNow(el,'transform','translateX('+at+'px) scaleY('+(1+near).toFixed(2)+')')
 })
}
// The three closing prints come out of the film's visible left edge, its middle and its right
// edge. Which frames those are depends on the screen, so the strip is loaded to match, with a
// different photograph waiting underneath each one that leaves.
const reelFrames=all('.film>.pic'),middle=13,filler=[1,6,3,0,2,4]
let reach=0
function loadFilm(){
 const step=reelFrames[1].offsetLeft-reelFrames[0].offsetLeft||1
 const next=Math.max(1,Math.min(6,Math.floor((innerWidth/2-reelFrames[0].offsetWidth*.42)/step)))
 if(next!==reach){
   reach=next
   const set=(el,id)=>{setLater(el,'--c',id%3);setLater(el,'--r',Math.floor(id/3))}
   reelFrames.forEach((el,i)=>{
     set(el,filler[i%6])
   })
   pending.push(()=>leaves.forEach((el,i)=>reelFrames[middle+(i-1)*reach].append(el)))
 }
 all('.fan .pic').forEach((el,i)=>setLater(el,'--x0',[-1,1,0][i]*reach*step+'px'))
}
function placePrints(){
 loadFilm()
 const stageTop=el=>{let y=0;for(;el&&el!==ending;el=el.offsetParent)y+=el.offsetTop;return y}
 const frame=reelFrames[0]
 setLater(fan,'--dy',reel.offsetHeight/2-(stageTop(fan)+fan.offsetHeight/2)+'px')
 setLater(fan,'--fs',frame.offsetWidth/fan.offsetWidth)
}
let settling=false,slim=false,showStrays=false
const strays=all('.strays .pic')
const rulerMarks=sections.map(()=>ticks.appendChild(document.createElement('i')))
// A toolbar only changes how far the page can scroll. Every scene, the footer
// included, is measured against the smallest viewport and never notices.
let pageHeight=0,windowHeight=0
function measureEnd(height){
 windowHeight=height
 limit=Math.max(1,pageHeight-height)
 if(rulerWidth)tops.forEach((top,i)=>setLater(rulerMarks[i],'left',clamp((top-headerHeight)/limit)*100+'%'))
}
function measure(){
 sceneHeight=viewport.getBoundingClientRect().height||innerHeight
 headerHeight=header.offsetHeight
 showStrays=!!strays[0].offsetWidth
 placePrints()
 rulerWidth=ticks.offsetWidth
 pageHeight=root.scrollHeight
 tops=sections.map(topOf)
 const boxOf=el=>{
   const {top,height}=el.getBoundingClientRect()
   return {top:top+scrollY,height}
 }
 // What the closing composition needs beyond the visible stage; it scrolls on after the scene.
 const endBox={...boxOf(footer),spill:Math.max(0,ending.offsetHeight-(sceneHeight-headerHeight))}
 setLater(footer,'--spill',endBox.spill+'px')
 arrivedAt=endBox.top+(endBox.height-sceneHeight-endBox.spill)*.84
 for(const t of endTracks)[t.start,t.end]=t.range(endBox,sceneHeight)
 measureEnd(innerHeight)
 if(!native){
   const boxes=new Map()
   for(const t of tracks){
     if(t.track!==footer){
       if(t.track&&!boxes.has(t.track))boxes.set(t.track,boxOf(t.track))
       ;[t.start,t.end]=t.range(boxes.get(t.track),sceneHeight)
     }
     // The comparison temporarily suspends its own animation while open.
     t.active=t.els.filter(el=>el.getClientRects().length&&(el.matches('.spread')||getComputedStyle(el).animationName!=='none'))
     t.p=undefined
   }
 }
 measureApp()
 measureScenes()
 writeAll()
 placeMark()
 if(navOpen){layoutNav();place(true)}
}
function update(y){
 followApp(y)
 if(rulerWidth){
   if(!native||reduced.matches)travel.style.setProperty('--progress',clamp(y/limit))
   bendRuler(y)
 }
 const lift=y>sceneHeight*.6
 if(lift!==slim){
   slim=lift
   header.classList.toggle('slim',slim)
 }
 if(!target){
   const line=y+headerHeight+Math.min(180,sceneHeight*.24)
   select(links[Math.max(0,tops.findLastIndex(top=>top<=line))])
 }
 followScenes(y)
 if(native||reduced.matches)return
 for(const t of tracks){
   if(!t.active.length||t.end<=t.start)continue
   const p=clamp((y-t.start)/(t.end-t.start))
   if(p===t.p)continue
   t.p=p
   t.active.forEach(el=>el.style.setProperty('--p',p))
 }
}
// Scroll input, layout invalidations and the two velocity effects share one frame.
// Always sample the actual position. Only the decorative tilt and film have inertia.
const film=$('.film')
let dirty=false,measuring=false,previousY=scrollY,previousTime=0,slip=0,lean=0
function tick(now){
 frame=0
 const y=scrollY,elapsed=Math.max(1,Math.min(50,now-previousTime||16))
 const speed=Math.max(-1,Math.min(1,(y-previousY)/elapsed/4))
 previousTime=now
 previousY=y
 if(measuring){measuring=false;measure()}
 else if(windowHeight!==innerHeight){measureEnd(innerHeight);writeAll()}
 if(dirty){dirty=false;update(y)}
 const {start,end}=tracks.film
 const inFilm=!reduced.matches&&y>start&&y<end
 const inHero=showStrays&&!reduced.matches&&y<sceneHeight*1.4
 if(inFilm||slip){
   // Give up the extra travel before the three prints leave their frames.
   slip=inFilm?slip+(-speed*90-slip)*(1-Math.exp(-elapsed/130)):0
   if(!speed&&Math.abs(slip)<.3)slip=0
   film.style.translate=slip?slip*clamp((end-y)/(sceneHeight*.3))+'px 0':''
 }
 if(inHero||lean){
   lean=inHero?lean+(speed*2-lean)*(1-Math.exp(-elapsed/80)):0
   if(!speed&&Math.abs(lean)<.02)lean=0
   strays.forEach((el,i)=>{el.style.rotate=lean?(i?-1:1)*lean+'deg':''})
 }
 if(slip||lean)frame||=requestAnimationFrame(tick)
}
function schedule(){
 dirty=true
 frame||=requestAnimationFrame(tick)
}
addEventListener('scroll',()=>{
 if(target){clearTimeout(release);release=setTimeout(letGo,180)}
 if(!cueGone)hideCue()
 schedule()
},{passive:true})
function remeasure(){
 if(settling)return
 measuring=true
 schedule()
}
addEventListener('resize',()=>{if(windowHeight!==innerHeight)schedule()})
addEventListener('load',()=>{
 if(arrival!=='navigate')land()
 // Until now an opened section link lands at once; from here on, links glide.
 requestAnimationFrame(()=>root.classList.add('ready'))
})
// A toolbar or a pinch zoom can fire dozens of visualViewport resize events
// without changing either layout box. Rotation, fonts and real resizes do change them.
const sizes=new WeakMap()
const observer=new ResizeObserver(entries=>{
 for(const {target,contentRect:{width,height}} of entries){
   const last=sizes.get(target)
   sizes.set(target,{width,height})
   if(last&&(width!==last.width||height!==last.height))remeasure()
 }
})
observer.observe(viewport)
observer.observe(main)
document.fonts.ready.then(remeasure)
document.fonts.addEventListener('loadingdone',remeasure)
reduced.addEventListener('change',remeasure)
showTab(0)
measure()
update(scrollY)
// Coming back from another site returns to the same place, and a reload to a section
// only if the opened address named one.
const arrival=performance.getEntriesByType('navigation')[0]?.type
const land=()=>{
 if(arrival==='back_forward')recall()
 else if(arrival==='reload'&&location.hash)$(location.hash)?.scrollIntoView({behavior:'instant'})
}
land()

/* ---------- Comparison and app screens ---------- */
$('#pair').onclick=()=>{if(finePointer.matches)$('#compare').click()}
$('#compare').onclick=()=>{
 const open=$('#pair').classList.toggle('open')
 $('#compare').setAttribute('aria-pressed',String(open))
 $('#compare span').textContent=open?'Stack shots':'Compare shots'
}

/* ---------- Footer photographs ---------- */
const finale=$('.finale')
let fanBox
finale.onpointerenter=()=>{fanBox=finale.getBoundingClientRect()}
finale.onpointermove=e=>{
 if(e.pointerType!=='mouse'||reduced.matches||!fanBox)return
 fan.style.setProperty('--px',((e.clientX-fanBox.left)/fanBox.width*2-1).toFixed(3))
 fan.style.setProperty('--py',((e.clientY-fanBox.top)/fanBox.height*2-1).toFixed(3))
}
finale.onpointerleave=()=>{
 fan.style.setProperty('--px',0)
 fan.style.setProperty('--py',0)
}

/* ---------- Section headings ---------- */
if('IntersectionObserver' in window){
 const arrive=new IntersectionObserver(entries=>entries.forEach(entry=>{
   if(!entry.isIntersecting)return
   arrive.unobserve(entry.target)
   entry.target.classList.add('shown')
 }),{threshold:.4})
 for(const heading of all('#how-title,#scraps-title,#clean-title,#habit-title,#privacy-title,#faq-title')){
   heading.replaceChildren(...heading.textContent.split(' ').flatMap((text,n)=>{
     const word=document.createElement('span'),inner=document.createElement('span')
     word.className='w'
     word.style.setProperty('--n',n)
     inner.textContent=text
     word.append(inner)
     return n?[' ',word]:[word]
   }))
   heading.classList.add('masked')
   arrive.observe(heading)
 }
}

/* ---------- Pointer cue ---------- */
const cue=$('#cue'),cueLabel=$('#cue span')
let cueX=0,cueY=0,seenX=0,seenY=0,cueFrame=0,cueGone=true
function hideCue(){
 cueGone=true
 cancelAnimationFrame(cueFrame)
 cueFrame=0
 cue.classList.remove('on')
}
let cueTime=0
function followCue(now){
 const part=1-Math.exp(-Math.min(50,now-cueTime||16)/30)
 cueTime=now
 seenX+=(cueX-seenX)*part
 seenY+=(cueY-seenY)*part
 cue.style.visibility='visible'
 cue.style.transform='translate3d('+seenX+'px,'+seenY+'px,0)'
 cueFrame=!cueGone&&Math.hypot(cueX-seenX,cueY-seenY)>.4?requestAnimationFrame(followCue):0
}
// Corners appear over photographs that react; a word joins them only where it can be acted on.
document.addEventListener('pointermove',e=>{
 if(e.pointerType!=='mouse'||!finePointer.matches||reduced.matches)return
 const over=e.target.closest?.('[data-cue]'),photo=e.target.closest?.('.prints .pic,.fan .pic')
 const named=over&&(over!==field||sorted&&e.target.closest('.scrap'))&&(over.id!=='pair'||e.target.closest('figure'))
 if(!named&&!photo)return hideCue()
 cueX=e.clientX;cueY=e.clientY
 if(cueGone){seenX=cueX;seenY=cueY}
 cueGone=false
 if(named)cueLabel.textContent=over.dataset.cue
 cue.classList.toggle('named',!!named)
 cue.classList.toggle('pressed',e.buttons===1)
 cue.classList.add('on')
 cueFrame||=requestAnimationFrame(followCue)
},{passive:true})
document.addEventListener('pointerdown',()=>cue.classList.add('pressed'))
for(const type of ['pointerup','pointercancel'])document.addEventListener(type,()=>cue.classList.remove('pressed'))
root.addEventListener('pointerleave',hideCue)

/* ---------- Hero photographs ---------- */
const prints=all('.prints .pic')
// They arrive as one tight pile and part once. The scroll-linked transform is left alone.
if(!reduced.matches&&scrollY<innerHeight*.5&&!location.hash){
 const pile=[['30% 1%','8deg',60],['-30% 1%','-8deg',0],['0 5%','-3deg',130]]
 prints.forEach((el,i)=>el.animate(
   [{translate:pile[i][0],rotate:pile[i][1]},{translate:'0 0',rotate:'0deg'}],
   {duration:720,delay:pile[i][2]+(root.classList.contains('full-entry')?1040:0),easing:'cubic-bezier(.34,1.2,.64,1)',fill:'backwards'}))
}
prints.forEach(el=>{
 el.onpointerenter=e=>{
   if(e.pointerType!=='mouse'||reduced.matches)return
   const box=el.getBoundingClientRect()
   el.style.setProperty('--lean',e.clientX<box.left+box.width/2?-1:1)
   el.style.setProperty('--lift-up',1)
 }
 el.onpointerleave=()=>{
   el.style.setProperty('--lean',0)
   el.style.setProperty('--lift-up',0)
 }
})


// Five quick taps on the logo shuffle the photographs in view and put every one back.
let taps=[],shuffling=false
function shuffle(){
 const seen=[...prints,...strays,...all('.fan .pic')].filter(el=>{
   const r=el.getBoundingClientRect()
   return r.width&&r.bottom>0&&r.top<innerHeight
 }).slice(0,5)
 shuffling=true
 pinchLogo()
 const centres=seen.map(el=>{const r=el.getBoundingClientRect();return [r.left+r.width/2,r.top+r.height/2]})
 const runs=seen.map((el,i)=>{
   const to=centres[(i+1)%seen.length],dx=(to[0]-centres[i][0])*.8,dy=(to[1]-centres[i][1])*.8,s=i%2?-1:1
   return el.animate([
     {translate:'0 0',rotate:'0deg'},
     {translate:dx*.5+'px '+(dy*.5-54)+'px',rotate:7*s+'deg',offset:.25},
     {translate:dx+'px '+dy+'px',rotate:-4*s+'deg',offset:.48},
     {translate:dx*.45+'px '+(dy*.45+40)+'px',rotate:5*s+'deg',offset:.74},
     {translate:'0 0',rotate:'0deg'}
   ],{duration:1100,delay:i*30,easing:'cubic-bezier(.65,0,.35,1)'}).finished
 })
 setTimeout(pinchLogo,760)
 Promise.allSettled(runs).then(()=>{shuffling=false})
}
brand.addEventListener('click',e=>{
 if(reduced.matches||shuffling)return
 taps=taps.filter(t=>e.timeStamp-t<3000)
 taps.push(e.timeStamp)
 if(taps.length>1){e.preventDefault();menu(false)}
 if(taps.length<5)return
 taps=[]
 shuffle()
})

// Reversing a disclosure starts from its current interpolated height.
all('details').forEach(item=>{
 let animation
 item.querySelector('summary').onclick=e=>{
   if(reduced.matches)return
   e.preventDefault()
   const opening=!item.open||item.dataset.state==='closing'
   const answer=item.querySelector('p'),from=item.getBoundingClientRect().height
   const lift=item.open?getComputedStyle(answer):null
   const pose=lift?{transform:lift.transform,opacity:lift.opacity}:{transform:'translateY(6px)',opacity:0}
   animation?.cancel()
   item.open=true
   if(opening)delete item.dataset.state
   else item.dataset.state='closing'
   const to=opening?item.offsetHeight:item.querySelector('summary').offsetHeight+1
   settling=true
   if(opening)animate(answer,[pose,{transform:'none',opacity:1}],320)
   animation=item.animate([{height:from+'px'},{height:to+'px'}],{duration:opening?340:270,easing:'cubic-bezier(.22,1,.36,1)'})
   animation.onfinish=()=>{
     item.open=opening
     delete item.dataset.state
     animation=null
     // Boundaries move once, when the row has settled.
     settling=all('details').some(el=>el.getAnimations().length)
     remeasure()
   }
 }
})
