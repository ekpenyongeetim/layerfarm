// Best-effort JPEG EXIF extraction. EXIF is editable and is not identity or location proof.
export async function inspectPhoto(file){
 const result={exif:null,sha256:null};
 const buffer=await file.arrayBuffer(), v=new DataView(buffer);
 if(globalThis.crypto?.subtle){try{result.sha256=Array.from(new Uint8Array(await crypto.subtle.digest('SHA-256',buffer)),x=>x.toString(16).padStart(2,'0')).join('');}catch{}}
 if(v.byteLength<4||v.getUint16(0)!==0xffd8)return result;
 try{
 let pos=2;
 while(pos+4<v.byteLength){
  const marker=v.getUint16(pos);if(marker===0xffda||marker===0xffd9)break;if((marker&0xff00)!==0xff00)break;
  const length=v.getUint16(pos+2);if(length<2||pos+2+length>v.byteLength)break;
  if(marker===0xffe1&&length>=8&&v.getUint32(pos+4)===0x45786966&&v.getUint16(pos+8)===0){
   const base=pos+10, little=v.getUint16(base)===0x4949;
   if(!little&&v.getUint16(base)!==0x4d4d)break;
   const u16=offset=>v.getUint16(base+offset,little),u32=offset=>v.getUint32(base+offset,little);
   if(u16(2)!==42)break;
   function ifd(off){const count=u16(off);if(count>2000)throw Error('Invalid EXIF');let out={};for(let i=0;i<count;i++){const p=off+2+i*12,tag=u16(p),type=u16(p+2),n=u32(p+4),size=({1:1,2:1,3:2,4:4,5:8,7:1}[type]||0)*n;if(!size||size>65536)continue;const offset=size<=4?p+8:u32(p+8);if(offset<0||base+offset+size>pos+2+length)continue;
   if(type===2)out[tag]=new TextDecoder().decode(new Uint8Array(buffer,base+offset,n)).replace(/\0.*$/,'').trim();
   if(type===3)out[tag]=u16(offset);
   if(type===4)out[tag]=u32(offset);
   if(type===5){out[tag]=Array.from({length:n},(_,i)=>u32(offset+i*8)/u32(offset+i*8+4));}}
   return out;}
   const main=ifd(u32(4)),exif=main[0x8769]?ifd(main[0x8769]):{},gps=main[0x8825]?ifd(main[0x8825]):{};
   const degrees=a=>Array.isArray(a)&&a.length===3?a[0]+a[1]/60+a[2]/3600:NaN;
   let lat=degrees(gps[2]),lon=degrees(gps[4]);if(gps[1]==='S')lat=-lat;if(gps[3]==='W')lon=-lon;
   result.exif={original_datetime:exif[0x9003]||main[0x0132]||null,offset:exif[0x9011]||null,make:main[0x010f]||null,model:main[0x0110]||null,gps:Number.isFinite(lat)&&Number.isFinite(lon)&&Math.abs(lat)<=90&&Math.abs(lon)<=180?{latitude:lat,longitude:lon}:null};break;
  }
  pos+=length+2;
 }
 }catch{/* Malformed or absent EXIF is not fatal. */}
 return result;
}
