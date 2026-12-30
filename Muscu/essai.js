const att=t=>new Promise(r=>setTimeout(r,t)),clic=async(a,v)=>{const b=document.querySelector(`[data-a="${a}"]${v?`[data-v="${v}"]`:''}`);if(!b)throw Error('bouton absent : '+a);b.click();await att(250)};
const l=[];
if(document.querySelector('[data-a="oui"]')){await clic('oui');for(let i=0;i<7;i++)await clic('qnext');await att(500);await clic('pretok');l.push('programme : '+document.querySelector('h1').textContent)}
else l.push('carnet repris au lancement');
const f=await fetch('produits/courants.json');l.push('produits courants : '+(await f.json()).length);
const g=await fetch('produits/12.json');l.push('fichier produits : '+(await g.json()).length);
await document.fonts.ready;l.push('police : '+[...document.fonts].filter(x=>x.status==='loaded').length);
const s=getComputedStyle(document.body);l.push('largeur : '+innerWidth+', déborde : '+(document.documentElement.scrollWidth-innerWidth));
await clic('tab','coach');l.push('coach : '+document.querySelector('.card h2')?.textContent);await clic('tab','jour');
return l.join('\n')
