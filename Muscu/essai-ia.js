// Le vrai parcours de l'IA locale : télécharger, vérifier, demander, valider, arrêter, supprimer. Rien n'est simulé ici.
const att=t=>new Promise(r=>setTimeout(r,t)),q=s=>document.querySelector(s),l=[],t0=Date.now(),sec=()=>Math.round((Date.now()-t0)/1000)+' s';
const clic=async(a,v)=>{const b=q(`[data-a="${a}"]${v?`[data-v="${v}"]`:''}`);if(!b)throw Error('bouton absent : '+a);b.click();await att(300)};
const attend=async(f,s)=>{for(let i=0;i<s*4;i++){if(f())return true;await att(250)}return false};
const mod=async()=>JSON.parse(await webkit.messageHandlers.muscu.postMessage({op:'modeles'})),G=async()=>(await mod()).l.find(x=>x.id==='gemma');
try{
 const page=async()=>{window.onglet('jour');await att(400);await clic('reg');await clic('ia')};await page();
 l.push('place libre : '+Math.round((await mod()).libre/1e9)+' Go');
 if((await G()).etat==='pret')l.push('modèle déjà là au lancement : ok');
 else{await clic('modget','gemma');await clic('modgo4');let vus=new Set(),pause=0;
  for(let i=0;i<1200;i++){const x=await G();vus.add(x.etat);if(x.ouvert)window.__ouvert=1;if(x.etat==='erreur')throw Error(x.err);if(x.etat==='pret')break;
   if(!pause&&x.etat==='cours'&&x.recu>2e8){pause=1;await clic('modpau');await att(1500);const a=await G();l.push(`pause à ${Math.round(a.recu/1e6)} Mo : ${a.etat}`);await clic('modrep');await att(1500);const b=await G();l.push(`reprise à ${Math.round(b.recu/1e6)} Mo : ${b.etat}`)}
   await att(500)}
  l.push('en arrière-plan : '+(window.__ouvert?'non, secours':'oui'));l.push('états vus : '+[...vus].join(', ')+', prêt en '+sec());if((await G()).etat!=='pret')throw Error('téléchargement trop long')}
 l.push('moteur choisi : '+q('[role=radio][aria-checked=true] b')?.textContent);
 const demande=async t=>{window.onglet('coach');await att(400);const d=Date.now();let mots=0,av='';q('#q').value=t;q('#ask').requestSubmit();await att(300);
  while(q('#flux')&&Date.now()-d<240e3){const x=q('#flux').textContent;if(x!==av&&!/réfléchis/.test(x)){mots++;av=x}await att(100)}
  if(q('#flux'))throw Error('réponse trop longue');const m=[...document.querySelectorAll('.ccb')].at(-1);l.push(`Q : ${t}\nR (${Math.round((Date.now()-d)/1000)} s, ${mots} mises à jour) : ${m.innerText.replace(/\n+/g,' | ')}`);if(/règles de Biscoto/.test(m.innerText))throw Error('réponse des règles, pas du modèle')};
 await demande('Présente-toi et dis-moi sur quoi porte ma prochaine séance');
 await demande('J’en ai marre du squat, tu peux le remplacer ?');
 const der=[...document.querySelectorAll('.ccb')].at(-1),ok=der.querySelector('[data-a="iaact"]');
 if(ok){l.push('proposée par le modèle : '+der.querySelector('.prop').innerText.replace(/\n+/g,' | '));ok.click();await att(400);l.push('validée : '+([...document.querySelectorAll('.fait2')].at(-1)?.innerText||'').replace(/\n+/g,' | '))}else l.push('pas de proposition cette fois');
 await page();l.push('mesure : '+[...document.querySelectorAll('.mod')][0].innerText.match(/Mesuré[^\n]*/)?.[0]);
 window.onglet('coach');await att(400);q('#q').value='Explique-moi en détail toute la théorie de la surcharge progressive';q('#ask').requestSubmit();await att(9000);const a=Date.now();await clic('iastop');await att(500);l.push('arrêt : '+(q('#flux')?'ERREUR':'ok'));
}catch(e){l.push('ERREUR '+e.message+' | dernier souci : '+(document.body.innerText.match(/Dernier souci[^\n]*/)||[''])[0])}
return l.join('\n')
