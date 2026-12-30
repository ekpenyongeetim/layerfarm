export const esc = value => String(value ?? '').replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
export const day = (zone='Africa/Lagos', date=new Date()) => {
 const p=Object.fromEntries(new Intl.DateTimeFormat('en-CA',{timeZone:zone,year:'numeric',month:'2-digit',day:'2-digit'}).formatToParts(date).map(x=>[x.type,x.value]));
 return p.year+'-'+p.month+'-'+p.day;
};
export const diff=(a,b)=>Math.round((Date.parse(a+'T00:00:00Z')-Date.parse(b+'T00:00:00Z'))/86400000);
export const addDays=(a,n)=>new Date(Date.parse(a+'T00:00:00Z')+n*86400000).toISOString().slice(0,10);
export const fmtDate=d=>d?new Date(d.slice(0,10)+'T12:00:00Z').toLocaleDateString('en-NG',{day:'numeric',month:'short',year:'numeric',timeZone:'UTC'}):'—';
export const num=v=>Number(v)||0;
export const age=(f,d)=>f?Math.floor(diff(d,f.placement_date)/7):null;
export const eventDue=(e,d)=>diff(e.due_date,d);
export const daysLabel=(e,d)=>{let n=eventDue(e,d);return n<0?Math.abs(n)+' days overdue':n===0?'Due today':'In '+n+' day'+(n===1?'':'s');};
export const openEvent=e=>['planned','overdue'].includes(e.status);
export function due(t,d,h,f,user){
 if(!t.active||!h||t.house_id&&t.house_id!==h||t.flock_id&&t.flock_id!==f?.id||t.assigned_staff_id&&t.assigned_staff_id!==user)return false;
 if(t.starts_on&&d<t.starts_on||t.ends_on&&d>t.ends_on)return false;
 if(t.frequency==='weekly'&&new Date(d+'T00:00:00Z').getUTCDay()!==(t.weekday??1))return false;
 if(t.frequency==='once'&&d!==(t.once_on||t.created_at?.slice(0,10)))return false;
 if(t.frequency==='age_based'||t.start_week!=null||t.end_week!=null){let w=age(f,d);if(w===null||w<(t.start_week??0)||w>(t.end_week??10000))return false;}
 return true;
}
export const scopeMatch=(r,h,f)=>r.house_id===h&&(r.flock_id||null)===(f||null);
export const eggs=r=>num(r.details?.good)+num(r.details?.dirty)+num(r.details?.cracked)+num(r.details?.broken);
export const losses=r=>num(r.details?.dead)+num(r.details?.culled);
export const types={
 production:{label:'Eggs',icon:'🥚',hint:'Count eggs collected',fields:[['good','Clean, intact eggs','number'],['dirty','Dirty eggs','number'],['cracked','Cracked eggs','number'],['broken','Broken eggs','number'],['floor','Floor eggs (already counted above)','number']]},
 feed:{label:'Feed',icon:'🌾',hint:'Weigh feed given',fields:[['kg','Feed given (kg)','number','0.1'],['feed_type','Feed type','text'],['remaining_kg','Feed remaining in troughs (kg)','number','0.1']]},
 water:{label:'Water',icon:'💧',hint:'Record water and drinkers',fields:[['litres','Water used (litres)','number','0.1'],['drinkers','Drinkers','select',['Working','Leak or blockage','Not working']]]},
 health:{label:'Bird health',icon:'🐔',hint:'Count sick and lost birds',fields:[['dead','Dead birds','number'],['culled','Culled birds','number'],['sick','Sick birds observed','number']]},
 litter:{label:'Litter',icon:'🧹',hint:'Check the bedding',fields:[['condition','Litter condition','select',['Dry','Damp','Wet','Caked']],['action','Action taken','text']]},
 environment:{label:'Pen temperature',icon:'🌡️',hint:'Check heat and ventilation',fields:[['temperature','Temperature (°C)','number','0.1'],['humidity','Humidity (%)','number','0.1'],['ventilation','Ventilation','select',['Good','Needs attention','Poor']]]},
 weight:{label:'Bird weight',icon:'⚖️',hint:'Weigh sample birds',fields:[['sample_count','Birds weighed','number'],['average_grams','Average weight (g)','number','0.1']]},
 biosecurity:{label:'Clean & safe',icon:'🧼',hint:'Check hygiene',fields:[['footbath','Footbath','select',['Clean','Needs changing','Missing']],['visitors','Visitors today','number'],['pests','Pest evidence','select',['None','Seen']]]},
 incident:{label:'Report problem',icon:'🚨',hint:'Take a photo and tell us what happened',fields:[['category','What happened?','select',['Sick bird','Dead bird','Egg problem','Feed or water problem','Injury','Equipment fault','Other']]]}
};
export const taskIcon=t=>types[t.required_record]?.icon||({'Morning':'🌅','Afternoon':'☀️','Evening':'🌙'}[t.shift_label]||'✅');
