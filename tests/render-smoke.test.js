// Minimal DOM contract test for initial client rendering with the local backend fixture.
// This is not a real-browser interaction or layout test.
import test from 'node:test';
import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import vm from 'node:vm';
for(const role of ['owner','supervisor','attendant'])test('render '+role+' app against fixture',async()=>{
 const elements=new Map();
 class El{constructor(){this.hidden=false;this.innerHTML='';this.textContent='';this.classList={toggle(){}};this.listeners={};this.open=false;}addEventListener(k,f){this.listeners[k]=f;}contains(){return false;}querySelector(s){return element(s);} }
 const element=k=>{if(!elements.has(k))elements.set(k,new El());return elements.get(k);};
 globalThis.window=globalThis;globalThis.document={querySelector:element,body:element('body'),addEventListener(){},hidden:false};
 globalThis.location={origin:'http://localhost',pathname:'/index.html',search:'?role='+role,href:'http://localhost/index.html?role='+role};
 globalThis.sessionStorage={getItem(){return null},setItem(){},removeItem(){}};
 Object.defineProperty(globalThis,'navigator',{value:{onLine:true},configurable:true});
 globalThis.addEventListener=()=>{};globalThis.setInterval=()=>0;globalThis.LAYERFARM_SUPABASE={url:'http://localhost',publishableKey:'mock'};
 vm.runInThisContext(await readFile(new URL('./mock-supabase.js',import.meta.url),'utf8'));
 await import('../js/cloud-app.js?'+role);
 for(let i=0;i<100&&element('#farmName').textContent!=='Golden Yolk';i++)await new Promise(r=>setTimeout(r,10));
 assert.equal(element('#farmName').textContent,'Golden Yolk');
 if(role==='attendant'){assert.match(element('#view').innerHTML,/Report problem/);assert.doesNotMatch(element('#mobileNav').innerHTML,/Stock & sales|Manage/);}else{assert.match(element('#view').innerHTML,/Eggs recorded/);assert.match(element('#desktopNav').innerHTML,/Reports/);}
 assert.equal(element('#app').hidden,false);
});
