const att=t=>new Promise(r=>setTimeout(r,t)),q=s=>document.querySelector(s),clic=async(a,v)=>{if(a==='tab'){window.onglet(v);await att(300);return}const b=q(`[data-a="${a}"]${v?`[data-v="${v}"]`:''}`);if(!b)throw Error('bouton absent : '+a);b.click();await att(250)};
const l=[],t0=Date.now(),sec=()=>((Date.now()-t0)/1000).toFixed(1)+' s';
const H=webkit.messageHandlers.muscu,vrai=H.postMessage.bind(H),carnet=()=>JSON.parse(dernier).docs;let dernier=window.__carnet;
try{Object.defineProperty(H,'postMessage',{configurable:true,value:m=>{if(m.op==='garder')dernier=m.json;const d=Date.now(),p=vrai(m);if(/^(prog|chat)$/.test(m.op))p.then(r=>l.push(`[${m.op} ${m.demande.length} signes, ${Date.now()-d} ms] ${r}`),e=>l.push(`[${m.op} REFUS] ${e}`));return p}})}catch(e){l.push('espion : '+e)}
const attend=async(f,s)=>{for(let i=0;i<s*4;i++){if(f())return true;await att(250)}return false};
if(q('[data-a="oui"]')){
 await clic('oui');for(let i=0;i<10;i++){if(q('[data-a="mustout"]'))await clic('mustout');await clic('qnext')}
 if(!await attend(()=>q('[data-a="pretok"]'),120))throw Error('programme trop long');
 l.push('programme en '+sec()+' : '+q('h1').textContent+' '+(q('h1').nextElementSibling?.textContent||''));await clic('pretok');
 for(const x of ['Je peux faire du sport si je suis fatigué ?','Remplace le squat par autre chose','Combien de protéines je dois manger pour prendre du muscle ?','Mes charges sont trop lourdes au développé couché','Je veux perdre du ventre vite, je fais quoi ?']){
  await clic('tab','coach');q('#q').value=x;q('#ask').requestSubmit();await att(400);
  l.push('Q : '+x+(await attend(()=>!q('#flux'),45)?'':' (TROP LONG)'));const m=[...document.querySelectorAll('main p.co, p.co')].at(-1);l.push('R : '+m?.textContent+' | '+(m?.nextElementSibling?.textContent||''))}
}else{l.push('carnet repris au lancement');
 const f=await fetch('produits/courants.json');l.push('produits courants : '+(await f.json()).length);
 const g=await fetch('produits/12.json');l.push('fichier produits : '+(await g.json()).length);
 l.push('photo : '+(await(await fetch('photos/buddha.webp')).blob()).size);
 l.push('largeur : '+innerWidth+', déborde : '+(document.documentElement.scrollWidth-innerWidth));
 for(const v of ['sport','repas','progres','coach','jour']){await clic('tab',v);l.push('onglet '+v+', déborde : '+(document.documentElement.scrollWidth-innerWidth))}
 await clic('tab','repas');await clic('rt','menus');await clic('gouts');await clic('goutsok');
 if(!await attend(()=>q('[data-a="menuok"]'),90))throw Error('menu trop long');await clic('menuok');await clic('rt','courses');
 l.push('articles à acheter : '+document.querySelectorAll('[data-a="cocher"]').length);if(!q('[data-a="cocher"]'))throw Error('liste de courses vide');
 await vrai({op:'rappels',liste:[]});l.push('rappels vides : ok');
 await clic('rt','menus')}
return l.join('\n')
